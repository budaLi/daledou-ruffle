//! 应用编排层：初始化依赖，登记/注销账号，执行任务，统一负责终端输出
//!
//! [`App`] 是命令行到核心逻辑的桥梁——加载配置、创建 HTTP 客户端、
//! 按并发数调度多账号任务执行，最后输出成功/失败统计；
//! 所有用户可见输出（账号提示、目录结构、配置 diff 报告、任务统计）集中在本层

use std::fs;
use std::path::Path;
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use jiff::ZonedDateTime;
use reqwest::Client;
use serde_json::Value;
use tokio::sync::Semaphore;
use tokio::sync::mpsc::{Sender, channel};

use crate::core::accounts::{Account, AccountStore};
use crate::core::client::{self, DaLeDouClient};
use crate::core::config::{AccountConfig, GlobalConfig, UpdatableConfig, get_leaf_value};
use crate::core::log::{
    LOG_CHANNEL_CAPACITY, LogMessage, Logger, append_message, cleanup_old_logs,
    remove_account_logs,
};
use crate::core::paths::Paths;
use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::{self, Task};

/// 任务执行期间捕获到的一条日志
#[derive(Debug, Clone)]
pub struct LogLine {
    pub qq: String,
    pub time: String,
    pub task_name: String,
    pub result: String,
}

/// 任务执行报告（供 API / QQ 群机器人回复摘要）
#[derive(Debug, Clone)]
pub struct TaskReport {
    pub total: usize,
    pub failures: Vec<(String, String)>,
    /// 执行期间产生的日志行（已按顺序）
    pub lines: Vec<LogLine>,
    pub elapsed: Duration,
}

/// 报告最多保留的日志行数，避免「代玩」刷满内存
const REPORT_MAX_LINES: usize = 2000;

impl TaskReport {
    /// 成功账号数
    pub fn succeeded(&self) -> usize {
        self.total.saturating_sub(self.failures.len())
    }

    /// 生成给群聊/接口调用的文本摘要
    pub fn summary_text(&self, max_lines: usize, max_chars: usize) -> String {
        let mut out = String::new();
        if self.failures.is_empty() {
            out.push_str(&format!(
                "执行完成：{}/{} 个账号成功，耗时 {:.1} 秒",
                self.succeeded(),
                self.total,
                self.elapsed.as_secs_f64()
            ));
        } else {
            out.push_str(&format!(
                "执行完成：{}/{} 成功，{} 失败，耗时 {:.1} 秒",
                self.succeeded(),
                self.total,
                self.failures.len(),
                self.elapsed.as_secs_f64()
            ));
            for (qq, msg) in &self.failures {
                out.push_str(&format!("\n失败 {qq}：{msg}"));
            }
        }
        let lines = &self.lines;
        let start = lines.len().saturating_sub(max_lines);
        if !lines.is_empty() {
            out.push_str("\n—— 日志 ——");
            for line in &lines[start..] {
                out.push_str(&format!(
                    "\n{} | {} | {}：{}",
                    line.time, line.qq, line.task_name, line.result
                ));
            }
            if start > 0 {
                out.push_str(&format!("\n…前 {start} 条已省略"));
            }
        }
        truncate_text(&out, max_chars)
    }
}

/// 按字符数截断文本并追加省略号
fn truncate_text(s: &str, max_chars: usize) -> String {
    if s.chars().count() <= max_chars {
        return s.to_string();
    }
    let mut out: String = s.chars().take(max_chars.saturating_sub(1)).collect();
    out.push('…');
    out
}

/// 应用程序：初始化依赖，编排所有用户命令
pub struct App {
    paths: Paths,
    http_client: Client,
    accounts: AccountStore,
}

impl App {
    /// 初始化应用程序（路径 → HTTP 客户端 → 账号存储）
    pub fn init() -> Result<Self> {
        let paths = Paths::new()?;
        // 每次启动统一收紧权限，覆盖老用户升级前创建的宽松权限文件
        paths.tighten_permissions()?;
        let http_client = client::default_http_client()?;
        let accounts = AccountStore::new(paths.cookies_file());
        Ok(App {
            paths,
            http_client,
            accounts,
        })
    }

    // ── 账号管理 ──

    /// 登记新账号：解析 Cookie → 验证 → 保存 → 创建默认配置
    pub async fn register(&self, raw_cookie: &str) -> Result<()> {
        let account = Account::from_cookie(raw_cookie)?;

        let client = DaLeDouClient::new(&self.http_client, &account.record.cookie);
        client
            .verify_cookie()
            .await
            .with_context(|| format!("验证 {} Cookie 失败", account.qq))?;

        self.accounts.save(&account)?;

        println!("\n{} 登记成功！", account.qq);

        let config_path = self.paths.account_config_file(&account.qq);
        AccountConfig::create_default(&config_path)?;

        Ok(())
    }

    /// 注销账号：删除 Cookie → 配置 → 日志
    pub fn unregister(&self, qq: &str) -> Result<()> {
        if self.accounts.remove(qq)? {
            println!("\n{qq} 注销成功！");
        } else {
            println!("\n未找到 QQ {qq} 的账号，无需移除");
        }
        let path = self.paths.account_config_file(qq);
        if path.exists() {
            fs::remove_file(&path)
                .with_context(|| format!("删除账号配置失败：{}", path.display()))?;
        }
        remove_account_logs(self.paths.logs_dir(), qq);
        Ok(())
    }

    // ── 信息查询 ──

    /// 打印标准目录结构
    pub fn print_std_dirs(&self) {
        println!("\n标准目录：");
        println!("  {}/", self.paths.data_dir().display());
        println!("    ├── config/               — 账号配置");
        println!("    ├── cookies.json          — 账号 Cookie");
        println!("    ├── global_config.json    — 全局配置");
        println!("    └── logs/                 — 运行日志");
    }

    /// 更新所有配置文件（补充新增字段、删除废弃字段），返回变更描述列表
    pub fn update_config(&self) -> Result<Vec<String>> {
        let mut changes = update_and_report::<GlobalConfig>(self.paths.global_config_file())?;
        for qq in &self.accounts.list_qqs()? {
            let path = self.paths.account_config_file(qq);
            changes.extend(update_and_report::<AccountConfig>(&path)?);
        }
        Ok(changes)
    }

    // ── 任务执行 ──

    /// 执行单个任务
    pub async fn run_task(&self, task: Task, qq: Option<String>) -> Result<()> {
        self.execute(Some(task), qq).await
    }

    /// 执行全部任务
    pub async fn run_all_task(&self, qq: Option<String>) -> Result<()> {
        self.execute(None, qq).await
    }

    /// 用已有依赖构造 App（供 API 服务/机器人复用）
    pub(crate) fn from_parts(paths: Paths, http_client: Client, accounts: AccountStore) -> Self {
        App {
            paths,
            http_client,
            accounts,
        }
    }

    /// 数据目录（供 API 服务复用）
    pub(crate) fn paths(&self) -> &Paths {
        &self.paths
    }

    /// HTTP 客户端（供 API 服务复用）
    pub(crate) fn http_client(&self) -> &Client {
        &self.http_client
    }

    /// 账号存储（供 API 服务复用）
    pub(crate) fn accounts(&self) -> &AccountStore {
        &self.accounts
    }

    /// 执行任务（`task` 为 `None` 表示执行全部）
    async fn execute(&self, task: Option<Task>, qq: Option<String>) -> Result<()> {
        self.execute_report(task, qq, true).await.map(|_| ())
    }

    /// 执行任务并返回日志报告
    ///
    /// `console` 为 true 时同步输出到终端（命令行模式）；为 false 时仅落盘
    /// 并由返回值携带摘要（API / 群机器人模式）
    pub(crate) async fn execute_report(
        &self,
        task: Option<Task>,
        qq: Option<String>,
        console: bool,
    ) -> Result<TaskReport> {
        let global_config = Arc::new(GlobalConfig::load(self.paths.global_config_file())?);
        let accounts = self.resolve_accounts(qq.as_deref())?;

        let semaphore = Arc::new(Semaphore::new(global_config.运行时.并发数 as usize));
        let started = Instant::now();

        // 日志通道：各账号任务发送日志，单一收集任务统一落盘并记录报告
        let (log_tx, log_rx) = channel::<LogMessage>(LOG_CHANNEL_CAPACITY);
        let log_paths = self.paths.clone();
        let collector = tokio::spawn(async move {
            collect_logs(log_rx, log_paths, console).await
        });

        let total = accounts.len();
        // accounts 下面会被 move 走，先记下账号列表（供静默任务兜底使用）
        let account_qqs: Vec<String> = accounts.iter().map(|acc| acc.qq.clone()).collect();
        let handles: Vec<_> = accounts
            .into_iter()
            .map(|acc| {
                let qq = acc.qq.clone();
                let handle = tokio::spawn(run_account(
                    acc,
                    task.clone(),
                    self.http_client.clone(),
                    self.paths.clone(),
                    global_config.clone(),
                    semaphore.clone(),
                    log_tx.clone(),
                ));
                (qq, handle)
            })
            .collect();

        // 等待所有任务完成，收集错误最后统一输出
        let mut failures: Vec<(String, String)> = Vec::new();
        for (qq, handle) in handles {
            match handle.await {
                Ok(Err(e)) => failures.push((qq, format!("{e:#}"))),
                Err(e) => failures.push((qq, format!("任务 panic：{e:#}"))),
                _ => {}
            }
        }

        // 所有账号任务已结束，关闭日志通道并等待日志全部落盘
        drop(log_tx);
        let mut lines = collector.await.unwrap_or_default();

        // 静默任务兜底：单任务执行若一条日志都没有（且无失败），
        // 为每个账号补一条如实说明，避免回复只剩一句「成功」却不知道干了什么
        if lines.is_empty()
            && failures.is_empty()
            && let Some(t) = &task
        {
            let now = ZonedDateTime::now().strftime("%H:%M:%S").to_string();
            for qq in &account_qqs {
                lines.push(LogLine {
                    qq: qq.clone(),
                    time: now.clone(),
                    task_name: t.name().to_string(),
                    result: "执行完成，无操作日志（今日可能已完成或无可领取内容）".to_string(),
                });
            }
        }

        let elapsed = started.elapsed();
        if console {
            report_results(total, &failures, elapsed);
        }

        cleanup_old_logs(self.paths.logs_dir(), global_config.运行时.日志保留天数);

        Ok(TaskReport {
            total,
            failures,
            lines,
            elapsed,
        })
    }

    /// 启动本地 HTTP API 服务（查询 + 任务执行，见 docs/API.md）
    pub async fn serve_api(&self, listen: &str, token: Option<String>, rate_limit: u32, cache_ttl: u64) -> Result<()> {
        let app = App::from_parts(
            self.paths.clone(),
            self.http_client.clone(),
            AccountStore::new(self.paths.cookies_file()),
        );
        let config = crate::api::ServerConfig {
            listen: listen.to_string(),
            token,
            rate_limit,
            cache_ttl,
            app,
        };
        crate::api::run_server(config).await
    }

    /// 解析执行对象：指定 QQ 时查询单个账号，否则加载全部
    fn resolve_accounts(&self, qq: Option<&str>) -> Result<Vec<Account>> {
        match qq {
            Some(q) => Ok(vec![self.accounts.find(q)?]),
            None => self.accounts.load_all(),
        }
    }

    /// 执行单个任务并检查是否失效或维护
    async fn run_one(d: &DaLeDou, task: &Task) -> Result<()> {
        tasks::run_task(d, task).await;
        if d.is_invalid() {
            d.log("Cookie", "请重新执行命令确认Cookie是否失效");
            anyhow::bail!("请重新执行命令确认Cookie是否失效");
        }
        if d.is_maintenance() {
            d.log("dld", "大乐斗维护中");
            anyhow::bail!("大乐斗维护中");
        }
        Ok(())
    }
}

/// 执行单个账号的任务（`task` 为 `None` 表示执行全部），并发由信号量控制
async fn run_account(
    acc: Account,
    task: Option<Task>,
    http_client: Client,
    paths: Paths,
    global_config: Arc<GlobalConfig>,
    semaphore: Arc<Semaphore>,
    log_tx: Sender<LogMessage>,
) -> Result<()> {
    let _permit = semaphore.acquire_owned().await;

    let config_path = paths.account_config_file(&acc.qq);
    let config = AccountConfig::load(&config_path)?;

    let logger = Logger::new(paths.logs_dir(), &acc.qq, log_tx)?;
    let client = DaLeDouClient::new(&http_client, &acc.record.cookie);
    let d = DaLeDou::new(&acc.qq, client, logger, global_config, config);

    match &task {
        Some(t) => App::run_one(&d, t).await?,
        None => {
            for task in Task::all() {
                App::run_one(&d, task).await?;
            }
        }
    }
    Ok(())
}

/// 消费日志通道：落盘、可选输出到终端，并收集日志行用于报告
async fn collect_logs(
    mut rx: tokio::sync::mpsc::Receiver<LogMessage>,
    paths: Paths,
    console: bool,
) -> Vec<LogLine> {
    let mut lines = Vec::new();
    while let Some(msg) = rx.recv().await {
        let time = msg.now.strftime("%H:%M:%S").to_string();
        if console {
            println!(
                "{} | {} | {}：{}",
                msg.now.strftime("%Y-%m-%d %H:%M:%S"),
                msg.qq,
                msg.task_name,
                msg.result
            );
        }
        append_message(paths.logs_dir(), &msg);
        if lines.len() < REPORT_MAX_LINES {
            lines.push(LogLine {
                qq: msg.qq,
                time,
                task_name: msg.task_name,
                result: msg.result,
            });
        }
    }
    lines
}

/// 打印任务执行统计（成功/失败数与耗时）
fn report_results(total: usize, failures: &[(String, String)], elapsed: Duration) {
    let succeeded = total - failures.len();
    if failures.is_empty() {
        println!("\n{succeeded}/{total} 个账号全部执行成功，耗时 {elapsed:.0?}");
    } else {
        eprintln!(
            "\n{succeeded}/{total} 成功，{} 失败，耗时 {elapsed:.0?}：",
            failures.len(),
        );
        for (qq, msg) in failures {
            eprintln!("  {qq}: {msg}");
        }
    }
}

/// 更新单个配置文件并打印 diff 报告，返回变更描述列表
fn update_and_report<T: UpdatableConfig>(path: &Path) -> Result<Vec<String>> {
    let default_value = serde_json::to_value(T::default())?;
    let diff = T::update(path)?;
    let has_changes = !diff.added.is_empty() || !diff.removed.is_empty();
    let mut changes = Vec::new();

    if !diff.added.is_empty() {
        println!("\n新增：");
        for p in &diff.added {
            if let Some(v) = get_leaf_value(&default_value, p) {
                let detail = format!("{}，默认 {}", value_kind(v), format_default(v));
                println!("  {p}: {detail}");
                changes.push(format!("新增 {p}（{detail}）"));
            } else {
                println!("  {p}");
                changes.push(format!("新增 {p}"));
            }
        }
    }
    if !diff.removed.is_empty() {
        println!("\n移除：");
        for r in &diff.removed {
            println!("  {r}");
            changes.push(format!("移除 {r}"));
        }
    }
    if has_changes {
        println!("\n{}已更新：{}", T::section_title(), path.display());
    }

    Ok(changes)
}

/// JSON 值类型名
fn value_kind(v: &Value) -> &'static str {
    match v {
        Value::Bool(_) => "bool",
        Value::Number(_) => "number",
        Value::String(_) => "string",
        Value::Array(_) => "array",
        Value::Object(_) => "object",
        Value::Null => "null",
    }
}

/// 格式化默认值（字符串加引号）
fn format_default(v: &Value) -> String {
    match v {
        Value::String(s) => format!("\"{s}\""),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::Null => "null".to_string(),
        Value::Array(arr) => {
            let len = arr.len();
            if len == 0 {
                "[]".to_string()
            } else {
                format!("[{len} 个元素]")
            }
        }
        Value::Object(_) => "{}".to_string(),
    }
}

//! 本地 HTTP API：把 dld 的查询与任务执行能力暴露给 QQ 机器人 / 喇叭等工具
//!
//! 设计约束：
//! - 支持查询与执行：单任务可同步执行，代玩（全部任务）走 job 队列（提交 → 轮询）
//! - Cookie 只进不出：登记接口只接收新 Cookie，任何接口的响应都不会返回 Cookie
//! - 默认只监听 127.0.0.1，所有接口（除健康检查）要求 Bearer 令牌
//! - 内置每令牌限流、短时缓存与上游并发限制
//! - 任务执行全局串行：dld 会写共享的 cookies.json / 配置文件，并发执行会写坏文件

pub mod http;
mod jobs;
pub mod upstream;

use std::collections::HashMap;
use std::fs;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use serde_json::{Value, json};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::Semaphore;
use tokio::time::timeout;

use crate::app::App;
use crate::core::accounts::Account;
use crate::core::config::{AccountConfig, GlobalConfig, UpdatableConfig};
use crate::dw::tasks::Task;
use http::{ReadOutcome, Request, Response};
use jobs::{JobStatus, JobStore, report_json};

/// 上游单次请求的整体超时
const UPSTREAM_TIMEOUT: Duration = Duration::from_secs(45);
/// 限流统计窗口
const RATE_WINDOW: Duration = Duration::from_secs(60);
/// 缓存最大条目数
const CACHE_CAPACITY: usize = 256;
/// 同时访问游戏接口的最大并发数
const UPSTREAM_CONCURRENCY: usize = 4;
/// 令牌自动生成时写入的文件名
const TOKEN_FILE_NAME: &str = "api_token.txt";
/// 执行类路由的整体超时（任务执行远慢于单次上游查询）
const EXEC_TIMEOUT: Duration = Duration::from_secs(180);

/// 统一错误类型（携带 HTTP 状态码与机器可读错误码）
#[derive(Debug, Clone)]
pub struct ApiError {
    pub status: u16,
    pub code: &'static str,
    pub message: String,
}

impl ApiError {
    pub fn new(status: u16, code: &'static str, message: impl Into<String>) -> Self {
        Self {
            status,
            code,
            message: message.into(),
        }
    }

    pub fn invalid_param(message: impl Into<String>) -> Self {
        Self::new(400, "invalid_param", message)
    }

    pub fn internal(message: impl Into<String>) -> Self {
        Self::new(500, "internal_error", message)
    }
}

/// 服务启动配置
pub struct ServerConfig {
    pub listen: String,
    pub token: Option<String>,
    pub rate_limit: u32,
    pub cache_ttl: u64,
    pub app: App,
}

struct RateState {
    window_start: Instant,
    count: u32,
}

struct CacheState {
    entries: HashMap<String, (Instant, Value)>,
}

struct ServerState {
    app: App,
    token: String,
    rate_limit: u32,
    cache_ttl: u64,
    rate: Mutex<RateState>,
    cache: Mutex<CacheState>,
    upstream: Semaphore,
    /// 全局执行锁：任务执行 / 账号写操作 / 配置同步互斥（都在写共享文件）
    exec_lock: tokio::sync::Mutex<()>,
    jobs: Mutex<JobStore>,
    started: Instant,
}

impl ServerState {
    fn new(app: App, token: String, rate_limit: u32, cache_ttl: u64) -> Self {
        Self {
            app,
            token,
            rate_limit,
            cache_ttl,
            rate: Mutex::new(RateState {
                window_start: Instant::now(),
                count: 0,
            }),
            cache: Mutex::new(CacheState {
                entries: HashMap::new(),
            }),
            upstream: Semaphore::new(UPSTREAM_CONCURRENCY),
            exec_lock: tokio::sync::Mutex::new(()),
            jobs: Mutex::new(JobStore::new()),
            started: Instant::now(),
        }
    }

    /// 检查限流；超限时返回距窗口重置的秒数（至少 1 秒）
    fn check_rate(&self) -> Option<u64> {
        if self.rate_limit == 0 {
            return None;
        }
        let mut guard = self.rate.lock().unwrap_or_else(|e| e.into_inner());
        let elapsed = guard.window_start.elapsed();
        if elapsed >= RATE_WINDOW {
            guard.window_start = Instant::now();
            guard.count = 0;
        }
        if guard.count >= self.rate_limit {
            let remaining = RATE_WINDOW.saturating_sub(guard.window_start.elapsed());
            let secs = remaining.as_secs_f64().ceil() as u64;
            return Some(secs.max(1));
        }
        guard.count += 1;
        None
    }

    fn cache_get(&self, key: &str) -> Option<Value> {
        if self.cache_ttl == 0 {
            return None;
        }
        let ttl = Duration::from_secs(self.cache_ttl);
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let fresh = guard
            .entries
            .get(key)
            .filter(|(at, _)| at.elapsed() < ttl)
            .map(|(_, value)| value.clone());
        if fresh.is_none() {
            guard.entries.remove(key);
        }
        fresh
    }

    fn cache_put(&self, key: String, value: Value) {
        if self.cache_ttl == 0 {
            return;
        }
        let ttl = Duration::from_secs(self.cache_ttl);
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.entries.retain(|_, (at, _)| at.elapsed() < ttl);
        if guard.entries.len() >= CACHE_CAPACITY
            && let Some(oldest) = guard
                .entries
                .iter()
                .min_by_key(|(_, (at, _))| *at)
                .map(|(k, _)| k.clone())
        {
            guard.entries.remove(&oldest);
        }
        guard.entries.insert(key, (Instant::now(), value));
    }
}

fn now_time_string() -> String {
    jiff::ZonedDateTime::now()
        .strftime("%Y-%m-%d %H:%M:%S")
        .to_string()
}

fn ok_response(data: Value, cached: bool) -> Response {
    Response::json(
        200,
        &json!({
            "ok": true,
            "data": data,
            "meta": {
                "cached": cached,
                "time": now_time_string(),
            },
        }),
    )
}

fn error_response(err: &ApiError, extra_headers: Vec<(String, String)>) -> Response {
    let mut resp = Response::json(
        err.status,
        &json!({
            "ok": false,
            "error": {
                "code": err.code,
                "message": err.message,
            },
            "meta": {
                "cached": false,
                "time": now_time_string(),
            },
        }),
    );
    for (name, value) in extra_headers {
        resp = resp.with_header(&name, value);
    }
    resp
}

// ── 令牌 ──

fn resolve_token(config: &ServerConfig) -> Result<(String, String)> {
    if let Some(t) = config.token.as_deref().map(str::trim).filter(|t| !t.is_empty()) {
        return Ok((t.to_string(), "命令行参数 --token".to_string()));
    }
    if let Ok(t) = std::env::var("DLD_API_TOKEN") {
        let t = t.trim();
        if !t.is_empty() {
            return Ok((t.to_string(), "环境变量 DLD_API_TOKEN".to_string()));
        }
    }
    let path = config.app.paths().data_dir().join(TOKEN_FILE_NAME);
    if let Ok(content) = fs::read_to_string(&path) {
        let t = content.trim();
        if !t.is_empty() {
            return Ok((t.to_string(), format!("{}", path.display())));
        }
    }
    let token = generate_token();
    fs::write(&path, format!("{token}\n"))
        .with_context(|| format!("写入 API 令牌文件失败：{}", path.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o600))
            .with_context(|| format!("收紧 API 令牌文件权限失败：{}", path.display()))?;
    }
    Ok((token, format!("已自动生成并保存到 {}", path.display())))
}

fn generate_token() -> String {
    use std::collections::hash_map::RandomState;
    use std::hash::{BuildHasher, Hasher};
    use std::time::{SystemTime, UNIX_EPOCH};

    static COUNTER: AtomicU64 = AtomicU64::new(0);
    let seed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let counter = COUNTER.fetch_add(1, Ordering::Relaxed);
    let mut out = String::with_capacity(32);
    for round in 0..2u64 {
        let mut hasher = RandomState::new().build_hasher();
        hasher.write_u128(seed);
        hasher.write_u64(counter);
        hasher.write_u64(round);
        hasher.write_u32(std::process::id());
        out.push_str(&format!("{:016x}", hasher.finish()));
    }
    out
}

fn token_matches(expected: &str, provided: &str) -> bool {
    let a = expected.as_bytes();
    let b = provided.as_bytes();
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (x, y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

// ── 服务运行 ──

/// 内嵌的网页版文档与在线调试页（自包含单文件，随二进制分发）
const WEBUI_HTML: &str = include_str!("webui.html");

/// 启动本地 API 服务（查询 + 任务执行，阻塞直到进程退出）
pub async fn run_server(config: ServerConfig) -> Result<()> {
    let (token, token_source) = resolve_token(&config)?;
    let listener = TcpListener::bind(&config.listen)
        .await
        .with_context(|| format!("无法监听 {}", config.listen))?;
    let bound = listener
        .local_addr()
        .map(|a| a.to_string())
        .unwrap_or_else(|_| config.listen.clone());

    if !is_loopback_listen(&config.listen) {
        eprintln!("警告：当前监听地址不是本机回环地址，同一网络中的其他设备可能访问到该接口，请确认已设置强令牌并做好防火墙限制。");
    }

    println!("本地 API 已启动：http://{bound}");
    println!("访问令牌：{token}（来源：{token_source}）");
    println!("查询：GET /api/v1/health、/tasks、/accounts、/profile、/activity、/materials、/records、/wulin、/replay、/logs、/config、/dirs、/jobs、/jobs/{{id}}");
    println!("执行：POST /api/v1/tasks/run、/jobs、/accounts、/config/sync ｜ DELETE /api/v1/accounts/{{qq}}");
    println!("网页文档：http://{bound}/  （浏览器打开，含接口说明与在线调试）");
    let limit_text = if config.rate_limit == 0 {
        "不限流".to_string()
    } else {
        format!("{} 次/分钟", config.rate_limit)
    };
    let cache_text = if config.cache_ttl == 0 {
        "关闭".to_string()
    } else {
        format!("{} 秒", config.cache_ttl)
    };
    println!("限流：{limit_text} ｜ 缓存：{cache_text}");
    println!("按 Ctrl+C 停止");

    let state = Arc::new(ServerState::new(
        config.app,
        token,
        config.rate_limit,
        config.cache_ttl,
    ));

    loop {
        match listener.accept().await {
            Ok((stream, _peer)) => {
                let state = Arc::clone(&state);
                tokio::spawn(async move {
                    handle_connection(state, stream).await;
                });
            }
            Err(e) => {
                eprintln!("接受连接失败：{e}");
                tokio::time::sleep(Duration::from_millis(200)).await;
            }
        }
    }
}

fn is_loopback_listen(listen: &str) -> bool {
    let host = listen.trim();
    let host = if let Some(rest) = host.strip_prefix('[') {
        rest.split(']').next().unwrap_or("")
    } else {
        host.rsplit_once(':').map(|(h, _)| h).unwrap_or(host)
    };
    matches!(host, "127.0.0.1" | "localhost" | "::1")
}

async fn handle_connection(state: Arc<ServerState>, mut stream: TcpStream) {
    let req = match http::read_request(&mut stream).await {
        ReadOutcome::Request(req) => req,
        ReadOutcome::Closed => return,
        ReadOutcome::TooLarge => {
            let resp = error_response(
                &ApiError::new(413, "request_too_large", "请求超过大小限制"),
                Vec::new(),
            );
            let _ = resp.write(&mut stream).await;
            return;
        }
        ReadOutcome::BadRequest(msg) => {
            let resp = error_response(&ApiError::new(400, "bad_request", msg), Vec::new());
            let _ = resp.write(&mut stream).await;
            return;
        }
    };
    let resp = handle_request(state, &req).await;
    let _ = resp.write(&mut stream).await;
}

fn is_cacheable_path(path: &str) -> bool {
    matches!(
        path,
        "/api/v1/profile"
            | "/api/v1/activity"
            | "/api/v1/materials"
            | "/api/v1/records"
            | "/api/v1/wulin"
            | "/api/v1/replay"
    )
}

/// 是否为执行类路由（任务执行 / 账号写操作 / 配置同步）：
/// 放宽超时、不占上游并发配额，避免长任务把查询接口饿死
fn is_exec_route(req: &Request) -> bool {
    match req.method.as_str() {
        "POST" => matches!(
            req.path.as_str(),
            "/api/v1/tasks/run" | "/api/v1/jobs" | "/api/v1/accounts" | "/api/v1/config/sync"
        ),
        "DELETE" => req.path.starts_with("/api/v1/accounts/"),
        _ => false,
    }
}

/// 处理已解析的请求，返回完整响应（便于单元测试）
async fn handle_request(state: Arc<ServerState>, req: &Request) -> Response {
    if req.method != "GET" && req.method != "POST" && req.method != "DELETE" {
        return error_response(
            &ApiError::new(405, "method_not_allowed", "仅支持 GET / POST / DELETE 请求"),
            vec![("Allow".to_string(), "GET, POST, DELETE".to_string())],
        );
    }

    // 网页版文档与在线调试：与 health 一样免鉴权、免限流（页面本身不含任何敏感数据）
    if req.path == "/" || req.path == "/docs" || req.path == "/index.html" {
        return Response {
            status: 200,
            body: WEBUI_HTML.as_bytes().to_vec(),
            content_type: "text/html; charset=utf-8",
            extra_headers: Vec::new(),
        };
    }

    if req.path == "/api/v1/health" {
        let uptime = state.started.elapsed().as_secs();
        let data = json!({
            "status": "ok",
            "version": env!("CARGO_PKG_VERSION"),
            "uptime_seconds": uptime,
            "time": now_time_string(),
        });
        return Response::json(
            200,
            &json!({
                "ok": true,
                "data": data,
                "meta": { "cached": false, "time": now_time_string() },
            }),
        );
    }

    if req.query.contains_key("token") || req.query.contains_key("api_token") {
        return error_response(
            &ApiError::invalid_param("请勿在 URL 中传递令牌，请使用 Authorization: Bearer 请求头"),
            Vec::new(),
        );
    }

    let Some(provided) = req.auth_token() else {
        return error_response(
            &ApiError::new(401, "unauthorized", "缺少访问令牌"),
            vec![("WWW-Authenticate".to_string(), "Bearer".to_string())],
        );
    };
    if !token_matches(&state.token, &provided) {
        return error_response(
            &ApiError::new(401, "unauthorized", "访问令牌无效"),
            vec![("WWW-Authenticate".to_string(), "Bearer".to_string())],
        );
    }

    if let Some(retry_after) = state.check_rate() {
        return error_response(
            &ApiError::new(429, "rate_limited", "请求过于频繁，请稍后再试"),
            vec![("Retry-After".to_string(), retry_after.to_string())],
        );
    }

    let cacheable = req.method == "GET" && is_cacheable_path(&req.path);
    let cache_key = if cacheable {
        let mut key = req.path.clone();
        for (k, v) in &req.query {
            key.push('&');
            key.push_str(k);
            key.push('=');
            key.push_str(v);
        }
        Some(key)
    } else {
        None
    };
    if let Some(key) = &cache_key
        && let Some(hit) = state.cache_get(key)
    {
        return ok_response(hit, true);
    }

    let result = if is_exec_route(req) {
        let st = Arc::clone(&state);
        timeout(EXEC_TIMEOUT, route(st, req)).await
    } else {
        let st = Arc::clone(&state);
        timeout(UPSTREAM_TIMEOUT, async move {
            let _permit = st
                .upstream
                .acquire()
                .await
                .map_err(|_| ApiError::internal("上游并发控制异常"))?;
            route(Arc::clone(&st), req).await
        })
        .await
    };

    match result {
        Ok(Ok(data)) => {
            if cacheable
                && let Some(key) = cache_key
            {
                state.cache_put(key, data.clone());
            }
            ok_response(data, false)
        }
        Ok(Err(err)) => error_response(&err, Vec::new()),
        Err(_) => error_response(
            &ApiError::new(504, "upstream_timeout", "上游请求超时，请稍后再试"),
            Vec::new(),
        ),
    }
}

fn ensure_allowed(req: &Request, allowed: &[&str]) -> Result<(), ApiError> {
    for key in req.query.keys() {
        if !allowed.contains(&key.as_str()) {
            return Err(ApiError::invalid_param(format!("未知参数：{key}")));
        }
    }
    Ok(())
}

fn query_usize(req: &Request, key: &str, default: usize, min: usize, max: usize) -> Result<usize, ApiError> {
    match req.param(key).map(str::trim) {
        None | Some("") => Ok(default),
        Some(raw) => {
            let value = raw
                .parse::<usize>()
                .map_err(|_| ApiError::invalid_param(format!("{key} 必须为整数")))?;
            if value < min || value > max {
                return Err(ApiError::invalid_param(format!(
                    "{key} 必须在 {min}–{max} 之间"
                )));
            }
            Ok(value)
        }
    }
}

fn resolve_account(state: &ServerState, req: &Request) -> Result<Account, ApiError> {
    if let Some(qq) = req.param("account").map(str::trim).filter(|s| !s.is_empty()) {
        if !upstream::is_valid_qq(qq) {
            return Err(ApiError::invalid_param("account 必须为 5–12 位数字 QQ 号"));
        }
        return state.app.accounts().find(qq).map_err(|_| {
            ApiError::new(
                409,
                "no_account",
                format!("未登记 QQ 号为 {qq} 的账号，请先执行 dld 登记"),
            )
        });
    }
    let mut qqs = state
        .app
        .accounts()
        .list_qqs()
        .map_err(|e| ApiError::internal(format!("读取账号列表失败：{e}")))?;
    qqs.sort();
    match qqs.len() {
        0 => Err(ApiError::new(
            409,
            "no_account",
            "尚未登记任何账号，请先执行 dld 登记",
        )),
        1 => state
            .app
            .accounts()
            .find(&qqs[0])
            .map_err(|e| ApiError::internal(format!("读取账号失败：{e}"))),
        _ => Err(ApiError::new(
            400,
            "account_required",
            "已登记多个账号，请使用 account 参数指定 QQ 号",
        )),
    }
}

async fn route(state: Arc<ServerState>, req: &Request) -> Result<Value, ApiError> {
    // 带路径参数的接口先于精确匹配处理
    if let Some(id) = req.path.strip_prefix("/api/v1/jobs/") {
        return route_job_detail(state, req, id);
    }
    if req.method == "DELETE" && let Some(qq) = req.path.strip_prefix("/api/v1/accounts/") {
        return route_account_delete(state, req, qq);
    }
    match req.path.as_str() {
        "/api/v1/tasks" => {
            require_get(req)?;
            ensure_allowed(req, &[])?;
            // 代玩（执行全部任务）不是 Task 枚举成员，作为合成条目排在最前
            let mut list = vec![json!({ "id": "daiwan", "name": "代玩" })];
            list.extend(
                Task::all()
                    .iter()
                    .map(|t| json!({ "id": t.id(), "name": t.name() })),
            );
            let count = list.len();
            Ok(json!({ "count": count, "list": list }))
        }
        "/api/v1/tasks/run" => route_task_run(state, req).await,
        "/api/v1/accounts" => route_accounts(state, req).await,
        "/api/v1/jobs" => route_jobs(state, req),
        "/api/v1/config" => {
            require_get(req)?;
            ensure_allowed(req, &[])?;
            route_config(state, req)
        }
        "/api/v1/config/sync" => route_config_sync(state, req),
        "/api/v1/dirs" => {
            require_get(req)?;
            ensure_allowed(req, &[])?;
            route_dirs(state, req)
        }
        "/api/v1/profile" => {
            require_get(req)?;
            ensure_allowed(req, &["uin", "account"])?;
            let uin = req
                .param("uin")
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .ok_or_else(|| ApiError::invalid_param("缺少必填参数 uin"))?;
            if !upstream::is_valid_qq(uin) {
                return Err(ApiError::invalid_param("uin 必须为 5–12 位数字 QQ 号"));
            }
            let account = resolve_account(&state, req)?;
            upstream::fetch_profile(state.app.http_client(), &account.record.cookie, uin).await
        }
        "/api/v1/activity" => {
            require_get(req)?;
            ensure_allowed(req, &["account"])?;
            let account = resolve_account(&state, req)?;
            upstream::fetch_activity(state.app.http_client(), &account.record.cookie, &account.qq)
                .await
        }
        "/api/v1/materials" => {
            require_get(req)?;
            ensure_allowed(req, &["account", "filter"])?;
            let filter = req
                .param("filter")
                .map(str::trim)
                .filter(|s| !s.is_empty());
            if let Some(f) = filter {
                if f.chars().count() > 32 {
                    return Err(ApiError::invalid_param("filter 长度不能超过 32 个字符"));
                }
                if f.chars().any(char::is_control) {
                    return Err(ApiError::invalid_param("filter 包含非法控制字符"));
                }
            }
            let account = resolve_account(&state, req)?;
            upstream::fetch_materials(
                state.app.http_client(),
                &account.record.cookie,
                &account.qq,
                filter,
            )
            .await
        }
        "/api/v1/records" => {
            require_get(req)?;
            ensure_allowed(req, &["account", "type", "limit", "offset"])?;
            let kind = req
                .param("type")
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or("ledou");
            let limit = query_usize(req, "limit", 20, 1, 100)?;
            let offset = query_usize(req, "offset", 0, 0, 100_000)?;
            let account = resolve_account(&state, req)?;
            upstream::fetch_records(
                state.app.http_client(),
                &account.record.cookie,
                &account.qq,
                kind,
                limit,
                offset,
            )
            .await
        }
        "/api/v1/wulin" => {
            require_get(req)?;
            ensure_allowed(req, &["account", "op", "level", "id"])?;
            let op = req
                .param("op")
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or("groups");
            let level = req
                .param("level")
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let id = req.param("id").map(str::trim).filter(|s| !s.is_empty());
            let account = resolve_account(&state, req)?;
            upstream::fetch_wulin(
                state.app.http_client(),
                &account.record.cookie,
                op,
                level,
                id,
            )
            .await
        }
        "/api/v1/replay" => {
            require_get(req)?;
            ensure_allowed(req, &["account", "id", "type"])?;
            let id = req
                .param("id")
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .ok_or_else(|| ApiError::invalid_param("缺少必填参数 id"))?;
            let source = req
                .param("type")
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or("auto");
            let account = resolve_account(&state, req)?;
            upstream::fetch_replay(state.app.http_client(), &account.record.cookie, id, source)
                .await
        }
        "/api/v1/logs" => {
            require_get(req)?;
            ensure_allowed(req, &["account", "date", "limit"])?;
            let date = req.param("date").map(str::trim).filter(|s| !s.is_empty());
            let limit = query_usize(req, "limit", 50, 1, 500)?;
            let account = resolve_account(&state, req)?;
            upstream::build_logs(state.app.paths(), &account.qq, date, limit)
        }
        _ => Err(ApiError::new(404, "not_found", "接口不存在")),
    }
}

/// 仅允许 GET 请求（非 GET 返回 405）
fn require_get(req: &Request) -> Result<(), ApiError> {
    if req.method != "GET" {
        return Err(ApiError::new(
            405,
            "method_not_allowed",
            "该接口仅支持 GET 请求",
        ));
    }
    Ok(())
}

/// 解析任务名：中文任务名或拼音 id；"代玩"/"daiwan" → None（执行全部任务）
fn resolve_task(name: &str) -> Result<Option<Task>, ApiError> {
    let name = name.trim();
    if name.is_empty() {
        return Err(ApiError::invalid_param("task 不能为空"));
    }
    if name == "代玩" || name.eq_ignore_ascii_case("daiwan") {
        return Ok(None);
    }
    if let Some(task) = Task::all().iter().find(|t| t.name() == name) {
        return Ok(Some(task.clone()));
    }
    if let Some(task) = Task::from_id(name) {
        return Ok(Some(task));
    }
    Err(ApiError::invalid_param(format!(
        "未知任务：{name}（完整列表见 GET /api/v1/tasks）"
    )))
}

/// 解析并校验可选的 qq 参数（缺省 = 全部已登记账号）
fn parse_exec_qq(state: &ServerState, body: &Value) -> Result<Option<String>, ApiError> {
    match body.get("qq") {
        None => Ok(None),
        Some(v) if v.is_null() => Ok(None),
        Some(v) => {
            let qq = v
                .as_str()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .ok_or_else(|| ApiError::invalid_param("qq 必须为字符串"))?;
            if !upstream::is_valid_qq(qq) {
                return Err(ApiError::invalid_param("qq 必须为 5–12 位数字 QQ 号"));
            }
            state
                .app
                .accounts()
                .find(qq)
                .map_err(|_| ApiError::new(409, "no_account", format!("未登记账号：{qq}")))?;
            Ok(Some(qq.to_string()))
        }
    }
}

/// 解析执行类请求体：task（缺省 = 代玩）+ qq（缺省 = 全部账号）
fn parse_task_and_qq(
    state: &ServerState,
    body: &Value,
) -> Result<(Option<Task>, String, Option<String>), ApiError> {
    let task = match body.get("task").filter(|v| !v.is_null()) {
        None => None,
        Some(v) => resolve_task(
            v.as_str()
                .ok_or_else(|| ApiError::invalid_param("task 必须为字符串"))?,
        )?,
    };
    let task_name = task
        .as_ref()
        .map(|t| t.name().to_string())
        .unwrap_or_else(|| "代玩".to_string());
    let qq = parse_exec_qq(state, body)?;
    Ok((task, task_name, qq))
}

/// 提交 job：入队后立即返回 job_id，后台等执行锁再跑（代玩 = task None）
fn submit_job(
    state: &Arc<ServerState>,
    task: Option<Task>,
    task_name: String,
    qq: Option<String>,
) -> Result<Value, ApiError> {
    let job_id = {
        let mut store = state.jobs.lock().unwrap_or_else(|e| e.into_inner());
        store.submit(&task_name, qq.clone())
    };
    let st = Arc::clone(state);
    let job_id_bg = job_id.clone();
    let qq_bg = qq.clone();
    tokio::spawn(async move {
        // dld 会写共享的 cookies.json/config，任务执行必须串行
        let _guard = st.exec_lock.lock().await;
        st.jobs
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .set_status(&job_id_bg, JobStatus::Running);
        let result = st
            .app
            .execute_report(task, qq_bg, false)
            .await
            .map_err(|e| format!("{e:#}"));
        st.jobs
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .set_result(&job_id_bg, result);
    });
    Ok(json!({
        "job_id": job_id,
        "status": "queued",
        "task": task_name,
        "qq": qq,
    }))
}

/// POST /api/v1/tasks/run：单任务同步执行；代玩或 wait=false 走 job
async fn route_task_run(state: Arc<ServerState>, req: &Request) -> Result<Value, ApiError> {
    if req.method != "POST" {
        return Err(ApiError::new(
            405,
            "method_not_allowed",
            "该接口仅支持 POST 请求",
        ));
    }
    ensure_allowed(req, &[])?;
    if req.body.is_empty() {
        return Err(ApiError::invalid_param(
            "缺少请求体：JSON 格式 {\"task\": \"任务名或拼音 id\", \"qq\": \"可选\", \"wait\": true}",
        ));
    }
    let body = req.json().map_err(ApiError::invalid_param)?;
    let (task, task_name, qq) = parse_task_and_qq(&state, &body)?;
    let wait = match body.get("wait") {
        None => true,
        Some(v) if v.is_null() => true,
        Some(v) => match v.as_bool() {
            Some(b) => b,
            None => return Err(ApiError::invalid_param("wait 必须为布尔值")),
        },
    };
    // 代玩或 wait=false：提交 job 后台执行
    if task.is_none() || !wait {
        return submit_job(&state, task, task_name, qq);
    }
    // 同步执行：拿不到全局执行锁说明已有任务在跑
    let _guard = match state.exec_lock.try_lock() {
        Ok(guard) => guard,
        Err(_) => {
            return Err(ApiError::new(
                409,
                "busy",
                "另一个任务正在执行，请稍后再试",
            ))
        }
    };
    let report = state
        .app
        .execute_report(task, qq.clone(), false)
        .await
        .map_err(|e| ApiError::new(502, "exec_failed", format!("任务执行失败：{e:#}")))?;
    Ok(json!({
        "mode": "sync",
        "task": task_name,
        "qq": qq,
        "report": report_json(&report),
    }))
}

/// GET /api/v1/jobs：job 列表；POST /api/v1/jobs：显式提交 job（task 缺省 = 代玩）
fn route_jobs(state: Arc<ServerState>, req: &Request) -> Result<Value, ApiError> {
    match req.method.as_str() {
        "GET" => {
            ensure_allowed(req, &[])?;
            let store = state.jobs.lock().unwrap_or_else(|e| e.into_inner());
            let list = store.list();
            let count = list.len();
            Ok(json!({ "count": count, "list": list }))
        }
        "POST" => {
            ensure_allowed(req, &[])?;
            // 空 body 视为 {}，task 缺省 = 代玩
            let body = req.json().map_err(ApiError::invalid_param)?;
            let (task, task_name, qq) = parse_task_and_qq(&state, &body)?;
            submit_job(&state, task, task_name, qq)
        }
        _ => Err(ApiError::new(
            405,
            "method_not_allowed",
            "该接口仅支持 GET / POST 请求",
        )),
    }
}

/// GET /api/v1/jobs/{id}：job 详情（状态 + 报告摘要）
fn route_job_detail(
    state: Arc<ServerState>,
    req: &Request,
    id: &str,
) -> Result<Value, ApiError> {
    require_get(req)?;
    ensure_allowed(req, &[])?;
    let id = id.trim();
    if id.is_empty() || id.contains('/') {
        return Err(ApiError::new(404, "not_found", "接口不存在"));
    }
    let store = state.jobs.lock().unwrap_or_else(|e| e.into_inner());
    match store.get(id) {
        Some(record) => Ok(record.detail()),
        None => Err(ApiError::new(
            404,
            "not_found",
            format!("未找到 job：{id}"),
        )),
    }
}

/// GET /api/v1/accounts：已登记账号；POST /api/v1/accounts：登记账号
async fn route_accounts(state: Arc<ServerState>, req: &Request) -> Result<Value, ApiError> {
    match req.method.as_str() {
        "GET" => {
            ensure_allowed(req, &[])?;
            let mut qqs = state
                .app
                .accounts()
                .list_qqs()
                .map_err(|e| ApiError::internal(format!("读取账号列表失败：{e}")))?;
            qqs.sort();
            let list: Vec<Value> = qqs.into_iter().map(|qq| json!({ "qq": qq })).collect();
            let count = list.len();
            Ok(json!({ "count": count, "list": list }))
        }
        "POST" => route_account_register(state, req).await,
        _ => Err(ApiError::new(
            405,
            "method_not_allowed",
            "该接口仅支持 GET / POST 请求",
        )),
    }
}

/// POST /api/v1/accounts：登记账号（联网校验 Cookie；响应与日志绝不含 cookie）
async fn route_account_register(
    state: Arc<ServerState>,
    req: &Request,
) -> Result<Value, ApiError> {
    ensure_allowed(req, &[])?;
    if req.body.is_empty() {
        return Err(ApiError::invalid_param(
            "缺少请求体：JSON 格式 {\"cookie\": \"登录 Cookie\"}",
        ));
    }
    let body = req.json().map_err(ApiError::invalid_param)?;
    let cookie = body
        .get("cookie")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| ApiError::invalid_param("缺少 cookie 字段"))?;
    // 先本地校验格式；错误信息不回显输入内容
    let account = Account::from_cookie(cookie).map_err(|_| {
        ApiError::invalid_param("Cookie 格式不正确，需要包含 openId、accessToken、newuin 字段")
    })?;
    let qq = account.qq.clone();
    // 写 cookies.json，与任务执行互斥
    let _guard = match state.exec_lock.try_lock() {
        Ok(guard) => guard,
        Err(_) => {
            return Err(ApiError::new(
                409,
                "busy",
                "另一个任务正在执行，请稍后再试",
            ))
        }
    };
    state
        .app
        .register(cookie)
        .await
        .map_err(|e| ApiError::new(502, "register_failed", format!("登记失败：{e:#}")))?;
    // 响应只含 QQ 号，绝不回显 Cookie
    Ok(json!({ "registered": true, "qq": qq }))
}

/// DELETE /api/v1/accounts/{qq}：注销账号（幂等；仅由 route() 的 DELETE 分支调用）
fn route_account_delete(
    state: Arc<ServerState>,
    req: &Request,
    qq: &str,
) -> Result<Value, ApiError> {
    ensure_allowed(req, &[])?;
    let qq = qq.trim();
    if qq.is_empty() || qq.contains('/') {
        return Err(ApiError::new(404, "not_found", "接口不存在"));
    }
    if !upstream::is_valid_qq(qq) {
        return Err(ApiError::invalid_param("qq 必须为 5–12 位数字 QQ 号"));
    }
    let existed = state.app.accounts().find(qq).is_ok();
    // 写 cookies.json，与任务执行互斥
    let _guard = match state.exec_lock.try_lock() {
        Ok(guard) => guard,
        Err(_) => {
            return Err(ApiError::new(
                409,
                "busy",
                "另一个任务正在执行，请稍后再试",
            ))
        }
    };
    state
        .app
        .unregister(qq)
        .map_err(|e| ApiError::internal(format!("注销失败：{e:#}")))?;
    // unregister 幂等：账号不存在也返回成功，removed 标记是否真的移除了
    Ok(json!({ "removed": existed, "qq": qq }))
}

/// GET /api/v1/config：全局 + 各账号配置（均为玩法配置，无 cookie 类字段）
fn route_config(state: Arc<ServerState>, _req: &Request) -> Result<Value, ApiError> {
    let paths = state.app.paths();
    let global = GlobalConfig::load(paths.global_config_file())
        .map_err(|e| ApiError::internal(format!("读取全局配置失败：{e:#}")))?;
    let global_value = serde_json::to_value(&global)
        .map_err(|e| ApiError::internal(format!("序列化全局配置失败：{e}")))?;
    let mut accounts = Vec::new();
    let qqs = state
        .app
        .accounts()
        .list_qqs()
        .map_err(|e| ApiError::internal(format!("读取账号列表失败：{e}")))?;
    for qq in qqs {
        let config = AccountConfig::load(&paths.account_config_file(&qq))
            .map_err(|e| ApiError::internal(format!("读取账号 {qq} 配置失败：{e:#}")))?;
        accounts.push(json!({ "qq": qq, "config": config }));
    }
    Ok(json!({ "global": global_value, "accounts": accounts }))
}

/// POST /api/v1/config/sync：同步全部账号配置（对应 CLI 同步配置）
fn route_config_sync(state: Arc<ServerState>, req: &Request) -> Result<Value, ApiError> {
    if req.method != "POST" {
        return Err(ApiError::new(
            405,
            "method_not_allowed",
            "该接口仅支持 POST 请求",
        ));
    }
    ensure_allowed(req, &[])?;
    // update_config 会写各账号配置文件，与任务执行互斥
    let _guard = match state.exec_lock.try_lock() {
        Ok(guard) => guard,
        Err(_) => {
            return Err(ApiError::new(
                409,
                "busy",
                "另一个任务正在执行，请稍后再试",
            ))
        }
    };
    let changes = state
        .app
        .update_config()
        .map_err(|e| ApiError::internal(format!("同步配置失败：{e:#}")))?;
    let count = changes.len();
    Ok(json!({ "changes": changes, "count": count }))
}

/// GET /api/v1/dirs：标准目录路径（对应 CLI 标准目录）
fn route_dirs(state: Arc<ServerState>, _req: &Request) -> Result<Value, ApiError> {
    let paths = state.app.paths();
    Ok(json!({
        "data_dir": paths.data_dir().display().to_string(),
        "config_dir": paths.config_dir().display().to_string(),
        "logs_dir": paths.logs_dir().display().to_string(),
        "cookies_file": paths.cookies_file().display().to_string(),
        "global_config_file": paths.global_config_file().display().to_string(),
        "api_token_file": paths.data_dir().join(TOKEN_FILE_NAME).display().to_string(),
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::accounts::AccountStore;
    use crate::core::paths::Paths;
    use std::collections::BTreeMap;

    fn make_request(method: &str, path: &str, query: &[(&str, &str)], token: Option<&str>) -> Request {
        let mut q = BTreeMap::new();
        for (k, v) in query {
            q.insert((*k).to_string(), (*v).to_string());
        }
        let mut headers = BTreeMap::new();
        if let Some(t) = token {
            headers.insert("authorization".to_string(), format!("Bearer {t}"));
        }
        Request {
            method: method.to_string(),
            path: path.to_string(),
            query: q,
            headers,
            body: Vec::new(),
        }
    }

    /// 带 JSON 请求体的请求（body 自动序列化）
    fn make_json_request(method: &str, path: &str, body: Value, token: Option<&str>) -> Request {
        let mut req = make_request(method, path, &[], token);
        req.body = serde_json::to_vec(&body).unwrap();
        req
    }

    /// 在指定数据目录里建一个独立的 ServerState（各测试互不干扰）
    fn state_in(dir: &std::path::Path, token: &str, rate_limit: u32, cache_ttl: u64) -> Arc<ServerState> {
        let paths = Paths::new_from(dir).unwrap();
        let http = crate::core::client::default_http_client().unwrap();
        let accounts = AccountStore::new(paths.cookies_file());
        let app = App::from_parts(paths, http, accounts);
        Arc::new(ServerState::new(app, token.to_string(), rate_limit, cache_ttl))
    }

    fn test_state(token: &str, rate_limit: u32, cache_ttl: u64) -> (tempfile::TempDir, Arc<ServerState>) {
        let dir = tempfile::tempdir().unwrap();
        let state = state_in(dir.path(), token, rate_limit, cache_ttl);
        (dir, state)
    }

    /// handle_request 需要 Arc<ServerState>，这里包一层
    async fn send(state: &Arc<ServerState>, req: &Request) -> Response {
        handle_request(Arc::clone(state), req).await
    }

    fn body_json(resp: &Response) -> Value {
        serde_json::from_slice(&resp.body).unwrap()
    }

    // ── 基础 ──

    #[tokio::test]
    async fn health_needs_no_token() {
        let (_dir, state) = test_state("secret", 60, 15);
        let resp = send(&state, &make_request("GET", "/api/v1/health", &[], None)).await;
        assert_eq!(resp.status, 200);
        let body = body_json(&resp);
        assert_eq!(body["ok"], true);
        assert_eq!(body["data"]["status"], "ok");
    }

    #[tokio::test]
    async fn auth_and_method_checks() {
        let (_dir, state) = test_state("secret", 60, 15);
        let missing = send(&state, &make_request("GET", "/api/v1/accounts", &[], None)).await;
        assert_eq!(missing.status, 401);
        assert_eq!(body_json(&missing)["error"]["code"], "unauthorized");

        let wrong = send(&state, &make_request("GET", "/api/v1/accounts", &[], Some("bad"))).await;
        assert_eq!(wrong.status, 401);

        // POST /api/v1/accounts 现在是合法路径：无 token 应 401，而不是 405
        let post_no_token = send(&state, &make_request("POST", "/api/v1/accounts", &[], None)).await;
        assert_eq!(post_no_token.status, 401);

        // 其余方法（如 PUT）仍 405，并带 Allow 头
        let put = send(&state, &make_request("PUT", "/api/v1/accounts", &[], Some("secret"))).await;
        assert_eq!(put.status, 405);
        assert_eq!(body_json(&put)["error"]["code"], "method_not_allowed");
        assert!(put
            .extra_headers
            .iter()
            .any(|(k, _)| k.eq_ignore_ascii_case("allow")));

        let query_token = send(
            &state,
            &make_request("GET", "/api/v1/accounts", &[("token", "secret")], Some("secret")),
        )
        .await;
        assert_eq!(query_token.status, 400);
        assert_eq!(body_json(&query_token)["error"]["code"], "invalid_param");
    }

    #[test]
    fn token_comparison() {
        assert!(token_matches("abc", "abc"));
        assert!(!token_matches("abc", "abd"));
        assert!(!token_matches("abc", "abcd"));
        assert!(!token_matches("", "x"));
    }

    #[test]
    fn token_generation_is_hex_32() {
        let a = generate_token();
        let b = generate_token();
        assert_eq!(a.len(), 32);
        assert!(a.chars().all(|c| c.is_ascii_hexdigit()));
        assert_ne!(a, b);
    }

    #[test]
    fn token_file_roundtrip() {
        let dir = tempfile::tempdir().unwrap();
        let paths = Paths::new_from(dir.path()).unwrap();
        let http = crate::core::client::default_http_client().unwrap();
        let accounts = AccountStore::new(paths.cookies_file());
        let app = App::from_parts(paths, http, accounts);
        let cfg = ServerConfig {
            listen: "127.0.0.1:0".to_string(),
            token: None,
            rate_limit: 60,
            cache_ttl: 15,
            app,
        };
        let (token1, source1) = resolve_token(&cfg).unwrap();
        assert_eq!(token1.len(), 32);
        assert!(source1.contains("已自动生成"));
        let (token2, _) = resolve_token(&cfg).unwrap();
        assert_eq!(token1, token2);
    }

    #[tokio::test]
    async fn rate_limit_triggers() {
        let (_dir, state) = test_state("secret", 2, 0);
        for _ in 0..2 {
            let resp = send(&state, &make_request("GET", "/api/v1/accounts", &[], Some("secret"))).await;
            assert_eq!(resp.status, 200);
        }
        let limited = send(&state, &make_request("GET", "/api/v1/accounts", &[], Some("secret"))).await;
        assert_eq!(limited.status, 429);
        assert_eq!(body_json(&limited)["error"]["code"], "rate_limited");
        assert!(limited
            .extra_headers
            .iter()
            .any(|(k, _)| k.eq_ignore_ascii_case("retry-after")));
    }

    #[tokio::test]
    async fn accounts_and_unknown_params() {
        let dir = tempfile::tempdir().unwrap();
        let paths = Paths::new_from(dir.path()).unwrap();
        let store = AccountStore::new(paths.cookies_file());
        store
            .save(&Account {
                qq: "1364826576".to_string(),
                record: crate::core::accounts::AccountRecord {
                    cookie: "openId=x; accessToken=y; newuin=1364826576".to_string(),
                },
            })
            .unwrap();
        let http = crate::core::client::default_http_client().unwrap();
        let app = App::from_parts(paths, http, store);
        let state = Arc::new(ServerState::new(app, "secret".to_string(), 0, 0));

        let resp = send(&state, &make_request("GET", "/api/v1/accounts", &[], Some("secret"))).await;
        assert_eq!(resp.status, 200);
        let body = body_json(&resp);
        assert_eq!(body["data"]["count"], 1);
        assert_eq!(body["data"]["list"][0]["qq"], "1364826576");
        // 不返回 Cookie
        assert!(!String::from_utf8_lossy(&resp.body).contains("accessToken"));

        let bad = send(&state, &make_request("GET", "/api/v1/accounts", &[("x", "1")], Some("secret"))).await;
        assert_eq!(bad.status, 400);

        let not_found = send(&state, &make_request("GET", "/api/v1/nope", &[], Some("secret"))).await;
        assert_eq!(not_found.status, 404);

        let missing_uin = send(&state, &make_request("GET", "/api/v1/profile", &[], Some("secret"))).await;
        assert_eq!(missing_uin.status, 400);

        let bad_uin = send(&state, &make_request("GET", "/api/v1/profile", &[("uin", "abc")], Some("secret"))).await;
        assert_eq!(bad_uin.status, 400);

        let bad_account = send(
            &state,
            &make_request("GET", "/api/v1/activity", &[("account", "999999")], Some("secret")),
        )
        .await;
        assert_eq!(bad_account.status, 409);
        assert_eq!(body_json(&bad_account)["error"]["code"], "no_account");

        let bad_type = send(&state, &make_request("GET", "/api/v1/records", &[("type", "nope")], Some("secret"))).await;
        assert_eq!(bad_type.status, 400);

        let bad_limit = send(&state, &make_request("GET", "/api/v1/records", &[("limit", "999")], Some("secret"))).await;
        assert_eq!(bad_limit.status, 400);
    }

    #[test]
    fn cache_respects_ttl() {
        let (_dir, state) = test_state("secret", 0, 15);
        state.cache_put("k".to_string(), json!({"v": 1}));
        assert_eq!(state.cache_get("k"), Some(json!({"v": 1})));
        assert_eq!(state.cache_get("missing"), None);

        let (_dir2, disabled) = test_state("secret", 0, 0);
        disabled.cache_put("k".to_string(), json!({"v": 1}));
        assert_eq!(disabled.cache_get("k"), None);
    }

    #[test]
    fn loopback_detection() {
        assert!(is_loopback_listen("127.0.0.1:8765"));
        assert!(is_loopback_listen("localhost:8765"));
        assert!(is_loopback_listen("[::1]:8765"));
        assert!(!is_loopback_listen("0.0.0.0:8765"));
        assert!(!is_loopback_listen("192.168.1.2:8765"));
    }

    // ── 任务列表与解析 ──

    #[tokio::test]
    async fn tasks_list_contains_daiwan() {
        let (_dir, state) = test_state("secret", 0, 0);
        let resp = send(&state, &make_request("GET", "/api/v1/tasks", &[], Some("secret"))).await;
        assert_eq!(resp.status, 200);
        let list = body_json(&resp)["data"]["list"].as_array().unwrap().clone();
        assert!(list.len() > 100);
        // 代玩是合成条目，排在最前
        assert_eq!(list[0], json!({ "id": "daiwan", "name": "代玩" }));
        assert!(list.iter().any(|t| t["name"] == "乐斗"));
        assert!(list.iter().any(|t| t["id"] == "le_dou"));
    }

    #[test]
    fn resolve_task_unit() {
        assert!(matches!(resolve_task("代玩"), Ok(None)));
        assert!(matches!(resolve_task(" daiwan "), Ok(None)));
        assert!(matches!(resolve_task("DAIWAN"), Ok(None)));
        assert!(matches!(resolve_task("乐斗"), Ok(Some(_))));
        assert!(matches!(resolve_task("le_dou"), Ok(Some(_))));
        assert!(resolve_task("").is_err());
        assert!(resolve_task("不存在的任务xyz").is_err());
    }

    // ── 任务执行 ──

    #[tokio::test]
    async fn run_validations() {
        let (_dir, state) = test_state("secret", 0, 0);

        // 空 body → 400
        let no_body = send(&state, &make_request("POST", "/api/v1/tasks/run", &[], Some("secret"))).await;
        assert_eq!(no_body.status, 400);

        // 坏 JSON → 400
        let mut bad_json = make_request("POST", "/api/v1/tasks/run", &[], Some("secret"));
        bad_json.body = b"{not json".to_vec();
        let bad = send(&state, &bad_json).await;
        assert_eq!(bad.status, 400);

        // 未知任务 → 400
        let unknown = send(
            &state,
            &make_json_request("POST", "/api/v1/tasks/run", json!({"task": "不存在的任务xyz"}), Some("secret")),
        )
        .await;
        assert_eq!(unknown.status, 400);

        // task 非字符串 → 400
        let bad_task = send(
            &state,
            &make_json_request("POST", "/api/v1/tasks/run", json!({"task": 123}), Some("secret")),
        )
        .await;
        assert_eq!(bad_task.status, 400);

        // wait 非布尔 → 400
        let bad_wait = send(
            &state,
            &make_json_request("POST", "/api/v1/tasks/run", json!({"task": "乐斗", "wait": "yes"}), Some("secret")),
        )
        .await;
        assert_eq!(bad_wait.status, 400);

        // GET → 405
        let get = send(&state, &make_request("GET", "/api/v1/tasks/run", &[], Some("secret"))).await;
        assert_eq!(get.status, 405);
    }

    #[tokio::test]
    async fn sync_run_without_accounts_fails() {
        let (_dir, state) = test_state("secret", 0, 0);
        // 没有登记账号时同步执行必然失败（load_all 直接报错），不会 panic
        let resp = send(
            &state,
            &make_json_request("POST", "/api/v1/tasks/run", json!({"task": "乐斗", "wait": true}), Some("secret")),
        )
        .await;
        assert_eq!(resp.status, 502);
        assert_eq!(body_json(&resp)["error"]["code"], "exec_failed");
    }

    #[tokio::test]
    async fn busy_returns_409() {
        let (_dir, state) = test_state("secret", 0, 0);
        // 占住全局执行锁，同步执行应 409 busy
        let guard = state.exec_lock.lock().await;
        let resp = send(
            &state,
            &make_json_request("POST", "/api/v1/tasks/run", json!({"task": "乐斗", "wait": true}), Some("secret")),
        )
        .await;
        assert_eq!(resp.status, 409);
        assert_eq!(body_json(&resp)["error"]["code"], "busy");
        drop(guard);
    }

    #[tokio::test]
    async fn run_daiwan_submits_job() {
        let (_dir, state) = test_state("secret", 0, 0);
        let resp = send(&state, &make_json_request("POST", "/api/v1/tasks/run", json!({}), Some("secret"))).await;
        assert_eq!(resp.status, 200);
        let data = body_json(&resp)["data"].clone();
        assert!(data["job_id"].as_str().unwrap().starts_with("job_"));
        assert_eq!(data["status"], "queued");
        assert_eq!(data["task"], "代玩");
        assert!(data["qq"].is_null());
    }

    #[tokio::test]
    async fn job_flow() {
        let (_dir, state) = test_state("secret", 0, 0);

        // 初始列表为空
        let empty = send(&state, &make_request("GET", "/api/v1/jobs", &[], Some("secret"))).await;
        assert_eq!(empty.status, 200);
        assert_eq!(body_json(&empty)["data"]["count"], 0);

        // 空 body 提交 = 代玩 job（Request::json 对空 body 返回 {}）
        let job1 = send(&state, &make_request("POST", "/api/v1/jobs", &[], Some("secret"))).await;
        assert_eq!(job1.status, 200);
        let id1 = body_json(&job1)["data"]["job_id"].as_str().unwrap().to_string();

        // 指定任务提交
        let job2 = send(
            &state,
            &make_json_request("POST", "/api/v1/jobs", json!({"task": "乐斗"}), Some("secret")),
        )
        .await;
        assert_eq!(job2.status, 200);
        let id2 = body_json(&job2)["data"]["job_id"].as_str().unwrap().to_string();
        assert_ne!(id1, id2);

        // 详情：状态在合法集合内（后台任务可能已跑完，也可能还没开始）
        let detail = send(&state, &make_request("GET", &format!("/api/v1/jobs/{id1}"), &[], Some("secret"))).await;
        assert_eq!(detail.status, 200);
        let detail_body = body_json(&detail);
        let status = detail_body["data"]["status"].as_str().unwrap().to_string();
        assert!(matches!(status.as_str(), "queued" | "running" | "done" | "failed"));

        // 不存在的 job → 404
        let missing = send(&state, &make_request("GET", "/api/v1/jobs/nope", &[], Some("secret"))).await;
        assert_eq!(missing.status, 404);

        // 列表有 2 条
        let list = send(&state, &make_request("GET", "/api/v1/jobs", &[], Some("secret"))).await;
        assert_eq!(body_json(&list)["data"]["count"], 2);
    }

    // ── 账号管理 ──

    #[tokio::test]
    async fn account_register_validations() {
        let (_dir, state) = test_state("secret", 0, 0);

        // 空 body → 400
        let no_body = send(&state, &make_request("POST", "/api/v1/accounts", &[], Some("secret"))).await;
        assert_eq!(no_body.status, 400);

        // 缺 cookie 字段 → 400
        let empty_cookie =
            send(&state, &make_json_request("POST", "/api/v1/accounts", json!({}), Some("secret"))).await;
        assert_eq!(empty_cookie.status, 400);

        // 坏 cookie → 400，且响应不回显输入内容
        let bad_cookie = send(
            &state,
            &make_json_request(
                "POST",
                "/api/v1/accounts",
                json!({"cookie": "not-a-cookie-secret"}),
                Some("secret"),
            ),
        )
        .await;
        assert_eq!(bad_cookie.status, 400);
        assert!(!String::from_utf8_lossy(&bad_cookie.body).contains("not-a-cookie-secret"));

        // cookie 非字符串 → 400
        let bad_type =
            send(&state, &make_json_request("POST", "/api/v1/accounts", json!({"cookie": 123}), Some("secret")))
                .await;
        assert_eq!(bad_type.status, 400);
    }

    #[tokio::test]
    async fn account_delete_validations() {
        let (_dir, state) = test_state("secret", 0, 0);

        // 非法 qq → 400
        let bad_qq = send(&state, &make_request("DELETE", "/api/v1/accounts/abc", &[], Some("secret"))).await;
        assert_eq!(bad_qq.status, 400);

        // 未登记的账号：幂等删除成功，removed=false
        let del = send(&state, &make_request("DELETE", "/api/v1/accounts/1000000", &[], Some("secret"))).await;
        assert_eq!(del.status, 200);
        let data = body_json(&del)["data"].clone();
        assert_eq!(data["removed"], false);
        assert_eq!(data["qq"], "1000000");

        // 账号详情只支持 DELETE 路径，GET → 404
        let get_one = send(&state, &make_request("GET", "/api/v1/accounts/1000000", &[], Some("secret"))).await;
        assert_eq!(get_one.status, 404);
    }

    // ── 配置与目录 ──

    #[tokio::test]
    async fn config_and_dirs_endpoints() {
        let (_dir, state) = test_state("secret", 0, 0);

        let cfg = send(&state, &make_request("GET", "/api/v1/config", &[], Some("secret"))).await;
        assert_eq!(cfg.status, 200);
        let text = String::from_utf8_lossy(&cfg.body).to_string();
        // 配置接口绝不泄露 Cookie 类字段
        assert!(!text.contains("accessToken"));
        assert!(!text.contains("openId"));
        let data = body_json(&cfg)["data"].clone();
        assert!(data["global"].is_object());
        assert!(data["accounts"].is_array());

        let dirs = send(&state, &make_request("GET", "/api/v1/dirs", &[], Some("secret"))).await;
        assert_eq!(dirs.status, 200);
        let data = body_json(&dirs)["data"].clone();
        for key in [
            "data_dir",
            "config_dir",
            "logs_dir",
            "cookies_file",
            "global_config_file",
            "api_token_file",
        ] {
            assert!(data[key].is_string(), "缺少字段 {key}");
        }

        // 无账号时同步配置也成功（只更新全局配置）
        let sync = send(&state, &make_request("POST", "/api/v1/config/sync", &[], Some("secret"))).await;
        assert_eq!(sync.status, 200);

        // 方法约束：POST /tasks → 405；GET /config/sync → 405
        let post_tasks = send(&state, &make_request("POST", "/api/v1/tasks", &[], Some("secret"))).await;
        assert_eq!(post_tasks.status, 405);
        let get_sync = send(&state, &make_request("GET", "/api/v1/config/sync", &[], Some("secret"))).await;
        assert_eq!(get_sync.status, 405);
    }
}

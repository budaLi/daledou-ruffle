use std::sync::Arc;

use anyhow::{Result, bail};
use jiff::ZonedDateTime;
use serde::de::DeserializeOwned;

use crate::core::client::DaLeDouClient;
use crate::core::config::{AccountConfig, GlobalConfig};
use crate::core::log::Logger;

/// 任务执行上下文，绑定单个账号的配置、HTTP 客户端和日志
///
/// 所有任务函数都通过 `&DaLeDou` 获取配置、发起请求、记录日志
/// 由 [`App`](crate::app::App) 在任务执行前创建，任务结束后销毁
pub struct DaLeDou {
    /// 账号 QQ 号
    qq: String,
    /// HTTP 客户端（绑定该账号的 cookie）
    client: DaLeDouClient,
    logger: Logger,
    /// 全局配置（只读，多账号共享）
    global_config: Arc<GlobalConfig>,
    /// 账号配置（每个 QQ 独享）
    config: AccountConfig,
}

impl DaLeDou {
    /// 创建任务执行上下文
    pub fn new(
        qq: &str,
        client: DaLeDouClient,
        logger: Logger,
        global_config: Arc<GlobalConfig>,
        config: AccountConfig,
    ) -> Self {
        Self {
            qq: qq.to_string(),
            client,
            logger,
            global_config,
            config,
        }
    }

    /// 发起 GET 请求并反序列化为目标类型
    pub async fn get<T: DeserializeOwned>(&self, cmd_path: &str) -> Result<T> {
        let json = self.client.get(cmd_path).await?;
        let data = match serde_json::from_value(json) {
            Ok(v) => v,
            Err(e) => bail!("响应格式异常（{cmd_path}）：{e}"),
        };
        Ok(data)
    }

    /// 发起文字版 GET 请求并返回 GBK 解码后的 HTML
    pub async fn get_text(&self, cmd_path: &str) -> Result<String> {
        self.client.get_text(cmd_path).await
    }

    /// 验证当前账号 Cookie 是否有效
    pub async fn verify_cookie(&self) -> Result<()> {
        self.client.verify_cookie().await
    }

    /// 返回账号 QQ 号
    pub fn qq(&self) -> &str {
        &self.qq
    }

    /// 记录任务日志
    ///
    /// 页面解析失败时上游可能把 `None` 当作文案写进日志，这里统一替换成
    /// 可读提示，避免用户看到无意义的 `None` 行
    pub fn log(&self, task_name: &str, msg: &str) {
        let msg = msg.trim();
        if msg.is_empty() {
            return;
        }
        let msg = if msg.contains("None") {
            msg.replace("None", "未找到相关内容")
        } else {
            msg.to_string()
        };
        self.logger
            .log(ZonedDateTime::now().datetime(), task_name, &msg);
    }

    /// Cookie 是否已失效
    pub fn is_invalid(&self) -> bool {
        self.client.is_invalid()
    }

    /// 大乐斗是否处于维护状态
    pub fn is_maintenance(&self) -> bool {
        self.client.is_maintenance()
    }

    /// 是否已连续多次连接失败（判定为网络中断）
    pub fn is_offline(&self) -> bool {
        self.client.is_offline()
    }

    /// 返回全局配置（只读引用）
    pub fn global_config(&self) -> &GlobalConfig {
        &self.global_config
    }

    /// 返回账号配置（只读引用）
    pub fn config(&self) -> &AccountConfig {
        &self.config
    }
}

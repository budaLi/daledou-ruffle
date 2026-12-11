//! Android JNI bridge for the complete task implementation
//!
//! Java runs this blocking entry point on a worker thread. Each call executes
//! exactly one task and returns its structured logs as a JSON string.

#![allow(unsafe_code)]

use std::fs;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

use anyhow::{Context, Result, bail};
use jni::objects::{JClass, JString, JValue};
use jni::sys::jstring;
use jni::{JNIEnv, JavaVM};
use serde_json::{Value, json};
use tokio::runtime::Builder;
use tokio::sync::mpsc;

use crate::core::accounts::Account;
use crate::core::client::{self, DaLeDouClient};
use crate::core::config::{AccountConfig, GlobalConfig, UpdatableConfig};
use crate::core::log::{LOG_CHANNEL_CAPACITY, LogMessage, Logger, append_message};
use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::{self, Task};

fn task_catalog() -> Value {
    Value::Array(
        Task::all()
            .iter()
            .map(|task| {
                json!({
                    "id": task.id(),
                    "name": task.name(),
                    "category": task.category().label(),
                })
            })
            .collect(),
    )
}

struct JavaEventSink {
    vm: JavaVM,
    operation_id: String,
}

impl JavaEventSink {
    fn emit(&self, message: &LogMessage) {
        let Ok(mut env) = self.vm.attach_current_thread() else {
            return;
        };
        let Ok(operation_id) = env.new_string(&self.operation_id) else {
            return;
        };
        let Ok(task_name) = env.new_string(&message.task_name) else {
            return;
        };
        let Ok(result) = env.new_string(&message.result) else {
            return;
        };
        let Ok(event_time) = env.new_string(message.now.strftime("%H:%M:%S").to_string()) else {
            return;
        };
        let _ = env.call_static_method(
            "com/godot/game/DldNativeBridge",
            "onEvent",
            "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V",
            &[
                JValue::Object(&operation_id),
                JValue::Object(&task_name),
                JValue::Object(&result),
                JValue::Object(&event_time),
            ],
        );
    }
}

fn execute_task(
    raw_cookie: &str,
    requested_qq: &str,
    task_id: &str,
    data_dir: &Path,
    event_sink: &JavaEventSink,
) -> Result<Value> {
    let account = Account::from_cookie(raw_cookie).context("Cookie 格式错误")?;
    if !requested_qq.is_empty() && requested_qq != account.qq {
        bail!("账号 QQ 与 Cookie 中的 newuin 不一致");
    }
    let task = Task::from_id(task_id).context("未知任务 ID")?;
    let stable_task_id = task.id().to_string();
    let task_name = task.name().to_string();

    let config_dir = data_dir.join("config");
    let logs_dir = data_dir.join("logs");
    fs::create_dir_all(&config_dir).context("创建配置目录失败")?;
    fs::create_dir_all(&logs_dir).context("创建日志目录失败")?;

    let global_config = Arc::new(
        GlobalConfig::load(&data_dir.join("global_config.json")).context("加载全局配置失败")?,
    );
    let account_config = AccountConfig::load(&config_dir.join(format!("{}.json", account.qq)))
        .context("加载账号配置失败")?;

    let runtime = Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .context("创建异步运行时失败")?;
    let started = Instant::now();

    let (succeeded, logs, invalid, maintenance) = runtime.block_on(async move {
        let http = client::default_http_client().context("创建 HTTP 客户端失败")?;
        let (tx, mut rx) = mpsc::channel(LOG_CHANNEL_CAPACITY);
        let logger = Logger::new(&logs_dir, &account.qq, tx).context("创建日志记录器失败")?;
        let client = DaLeDouClient::new(&http, &account.record.cookie);
        let d = DaLeDou::new(&account.qq, client, logger, global_config, account_config);

        let mut collected = Vec::new();
        {
            let task_future = tasks::run_task(&d, &task);
            tokio::pin!(task_future);
            loop {
                tokio::select! {
                    _ = &mut task_future => break,
                    Some(message) = rx.recv() => {
                        event_sink.emit(&message);
                        append_message(&logs_dir, &message);
                        collected.push(json!({
                            "time": message.now.strftime("%H:%M:%S").to_string(),
                            "task": message.task_name,
                            "message": message.result,
                        }));
                    }
                }
            }
        }
        let invalid = d.is_invalid();
        let maintenance = d.is_maintenance();
        drop(d);

        while let Some(message) = rx.recv().await {
            event_sink.emit(&message);
            append_message(&logs_dir, &message);
            collected.push(json!({
                "time": message.now.strftime("%H:%M:%S").to_string(),
                "task": message.task_name,
                "message": message.result,
            }));
        }
        Ok::<_, anyhow::Error>((!invalid && !maintenance, collected, invalid, maintenance))
    })?;

    Ok(json!({
        "ok": succeeded,
        "task_id": stable_task_id,
        "task_name": task_name,
        "elapsed_ms": started.elapsed().as_millis(),
        "invalid_cookie": invalid,
        "maintenance": maintenance,
        "logs": logs,
    }))
}

fn read_java_string(env: &mut JNIEnv, value: &JString) -> Result<String> {
    Ok(env
        .get_string(value)
        .context("读取 Java 字符串失败")?
        .into())
}

fn panic_message(payload: Box<dyn std::any::Any + Send>) -> String {
    if let Some(message) = payload.downcast_ref::<&str>() {
        (*message).to_string()
    } else if let Some(message) = payload.downcast_ref::<String>() {
        message.clone()
    } else {
        "未知 panic".to_string()
    }
}

fn java_result(env: &mut JNIEnv, result: Result<Value>) -> jstring {
    let value = match result {
        Ok(value) => value,
        Err(error) => json!({"ok": false, "error": format!("{error:#}")}),
    };
    match env.new_string(value.to_string()) {
        Ok(output) => output.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_godot_game_DldNativeBridge_listTasks(
    mut env: JNIEnv,
    _class: JClass,
) -> jstring {
    let result = catch_unwind(AssertUnwindSafe(|| Ok(task_catalog()))).unwrap_or_else(|payload| {
        Err(anyhow::anyhow!(
            "任务目录生成时发生异常：{}",
            panic_message(payload)
        ))
    });
    java_result(&mut env, result)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_godot_game_DldNativeBridge_runTask(
    mut env: JNIEnv,
    _class: JClass,
    cookie: JString,
    qq: JString,
    task_id: JString,
    data_dir: JString,
    operation_id: JString,
) -> jstring {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let cookie = read_java_string(&mut env, &cookie)?;
        let qq = read_java_string(&mut env, &qq)?;
        let task_id = read_java_string(&mut env, &task_id)?;
        let data_dir = PathBuf::from(read_java_string(&mut env, &data_dir)?);
        let operation_id = read_java_string(&mut env, &operation_id)?;
        let vm = env.get_java_vm().context("读取 JavaVM 失败")?;
        let event_sink = JavaEventSink { vm, operation_id };
        execute_task(&cookie, &qq, &task_id, &data_dir, &event_sink)
    }))
    .unwrap_or_else(|payload| {
        Err(anyhow::anyhow!(
            "任务执行时发生异常：{}",
            panic_message(payload)
        ))
    });
    java_result(&mut env, result)
}

//! 任务执行 job（内存队列，供 API 的「代玩 / 异步任务」模式使用）
//!
//! job 只保存在内存里（最多保留 `MAX_JOBS` 条，超出后淘汰最旧的），
//! 进程重启即清空；不做持久化，也不支持取消。

use std::collections::HashMap;
use std::time::Instant;

use serde_json::{Value, json};

use crate::app::TaskReport;

/// 最多保留的 job 条数，超出后淘汰最旧的
const MAX_JOBS: usize = 100;

/// job 状态：queued → running → done / failed
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum JobStatus {
    Queued,
    Running,
    Done,
    Failed,
}

impl JobStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            JobStatus::Queued => "queued",
            JobStatus::Running => "running",
            JobStatus::Done => "done",
            JobStatus::Failed => "failed",
        }
    }
}

/// 单个 job 记录
pub struct JobRecord {
    pub id: String,
    /// 任务显示名（中文名），用于列表/详情响应
    pub task_name: String,
    pub qq: Option<String>,
    pub status: JobStatus,
    pub created: Instant,
    pub finished: Option<Instant>,
    pub report: Option<TaskReport>,
    pub error: Option<String>,
}

impl JobRecord {
    /// 已耗时（秒），未结束则算到当前时刻
    fn elapsed_secs(&self) -> f64 {
        let end = self.finished.unwrap_or_else(Instant::now);
        round1(end.saturating_duration_since(self.created).as_secs_f64())
    }

    /// job 列表用的摘要
    pub fn summary(&self) -> Value {
        json!({
            "job_id": self.id,
            "task": self.task_name,
            "qq": self.qq,
            "status": self.status.as_str(),
            "elapsed_seconds": self.elapsed_secs(),
        })
    }

    /// job 详情：摘要 + 执行报告（成功）或错误信息（失败）
    pub fn detail(&self) -> Value {
        let mut v = self.summary();
        v["report"] = self.report.as_ref().map(report_json).unwrap_or(Value::Null);
        v["error"] = match &self.error {
            Some(msg) => Value::String(msg.clone()),
            None => Value::Null,
        };
        v
    }
}

/// report_json 里结构化日志行的上限（QQ 回复只渲染最近若干条，更早的计入 omitted_lines）
const REPORT_JSON_MAX_LINES: usize = 50;

/// 执行报告 → JSON（摘要截断 200 行 / 8000 字符；结构化日志行只保留最近 50 条）
pub fn report_json(report: &TaskReport) -> Value {
    let omitted = report.lines.len().saturating_sub(REPORT_JSON_MAX_LINES);
    json!({
        "total": report.total,
        "succeeded": report.succeeded(),
        "failed": report.failures.len(),
        "elapsed_seconds": round1(report.elapsed.as_secs_f64()),
        "summary": report.summary_text(200, 8000),
        "lines": report.lines.iter().skip(omitted).map(|l| json!({
            "time": l.time,
            "qq": l.qq,
            "task_name": l.task_name,
            "result": l.result,
        })).collect::<Vec<_>>(),
        "omitted_lines": omitted,
        "failures": report.failures.iter().map(|(qq, msg)| json!([qq, msg])).collect::<Vec<_>>(),
    })
}

/// 耗时保留 1 位小数
fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}

/// 内存 job 存储（HashMap + 插入顺序，最多 `MAX_JOBS` 条）
pub struct JobStore {
    next_id: u64,
    jobs: HashMap<String, JobRecord>,
    /// 提交顺序（旧 → 新），用于淘汰与「最新在前」的列表
    order: Vec<String>,
}

impl JobStore {
    pub fn new() -> Self {
        Self { next_id: 0, jobs: HashMap::new(), order: Vec::new() }
    }

    /// 提交一个新 job，返回其 id
    pub fn submit(&mut self, task_name: &str, qq: Option<String>) -> String {
        let id = format!("job_{}_{}", now_millis(), self.next_id);
        self.next_id += 1;
        self.jobs.insert(
            id.clone(),
            JobRecord {
                id: id.clone(),
                task_name: task_name.to_string(),
                qq,
                status: JobStatus::Queued,
                created: Instant::now(),
                finished: None,
                report: None,
                error: None,
            },
        );
        self.order.push(id.clone());
        while self.order.len() > MAX_JOBS {
            let oldest = self.order.remove(0);
            self.jobs.remove(&oldest);
        }
        id
    }

    pub fn get(&self, id: &str) -> Option<&JobRecord> {
        self.jobs.get(id)
    }

    /// job 列表（最新在前）
    pub fn list(&self) -> Vec<Value> {
        self.order
            .iter()
            .rev()
            .filter_map(|id| self.jobs.get(id))
            .map(|job| job.summary())
            .collect()
    }

    pub fn set_status(&mut self, id: &str, status: JobStatus) {
        if let Some(job) = self.jobs.get_mut(id) {
            job.status = status;
        }
    }

    /// 写入最终结果：成功存报告，失败存错误信息
    pub fn set_result(&mut self, id: &str, result: Result<TaskReport, String>) {
        if let Some(job) = self.jobs.get_mut(id) {
            job.finished = Some(Instant::now());
            match result {
                Ok(report) => {
                    job.status = JobStatus::Done;
                    job.report = Some(report);
                }
                Err(msg) => {
                    job.status = JobStatus::Failed;
                    job.error = Some(msg);
                }
            }
        }
    }
}

fn now_millis() -> u128 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::app::LogLine;

    #[test]
    fn store_evicts_oldest_beyond_capacity() {
        let mut store = JobStore::new();
        let ids: Vec<String> = (0..MAX_JOBS + 5)
            .map(|_| store.submit("代玩", None))
            .collect();
        let list = store.list();
        assert_eq!(list.len(), MAX_JOBS);
        // 列表最新在前
        assert_eq!(list[0]["job_id"], *ids.last().unwrap());
        // 最旧的已被淘汰
        assert!(store.get(&ids[0]).is_none());
        assert!(store.get(&ids[MAX_JOBS]).is_some());
    }

    #[test]
    fn set_result_marks_done_and_failed() {
        let mut store = JobStore::new();
        let ok_id = store.submit("乐斗", None);
        let bad_id = store.submit("代玩", Some("1000001".to_string()));
        store.set_status(&ok_id, JobStatus::Running);
        store.set_status(&bad_id, JobStatus::Running);

        let report = TaskReport {
            total: 1,
            failures: vec![("1000001".to_string(), "boom".to_string())],
            lines: vec![LogLine {
                qq: "1000001".to_string(),
                time: "12:00:00".to_string(),
                task_name: "乐斗".to_string(),
                result: "完成".to_string(),
            }],
            elapsed: std::time::Duration::from_millis(1500),
        };
        store.set_result(&ok_id, Ok(report));
        store.set_result(&bad_id, Err("没有已登记的账号".to_string()));

        let ok = store.get(&ok_id).unwrap();
        assert_eq!(ok.status, JobStatus::Done);
        assert!(ok.report.is_some());
        assert_eq!(ok.detail()["status"], "done");
        assert_eq!(ok.detail()["report"]["total"], 1);
        assert_eq!(ok.detail()["report"]["failed"], 1);
        assert_eq!(ok.detail()["report"]["lines"][0]["result"], "完成");
        assert_eq!(ok.detail()["report"]["omitted_lines"], 0);

        let bad = store.get(&bad_id).unwrap();
        assert_eq!(bad.status, JobStatus::Failed);
        assert_eq!(bad.detail()["error"], "没有已登记的账号");
    }

    #[test]
    fn status_strings() {
        assert_eq!(JobStatus::Queued.as_str(), "queued");
        assert_eq!(JobStatus::Running.as_str(), "running");
        assert_eq!(JobStatus::Done.as_str(), "done");
        assert_eq!(JobStatus::Failed.as_str(), "failed");
    }
}
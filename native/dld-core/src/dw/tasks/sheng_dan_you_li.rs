//! 圣诞有礼
//!
//! 领取圣诞任务奖励与礼盒奖励

use crate::dw::daledou::DaLeDou;
use crate::dw::html::numbers_after;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "圣诞有礼";

pub async fn run(d: &DaLeDou) {
    let Some(mut html) = get(d, TASK, "cmd=newAct&subtype=145").await else {
        return;
    };

    let task_ids: Vec<String> = numbers_after(&html, "task_id=")
        .into_iter()
        .map(str::to_string)
        .collect();
    for id in task_ids {
        let cmd = format!("cmd=newAct&subtype=145&op=1&task_id={id}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &page);
        html = page;
    }

    let indexes: Vec<String> = numbers_after(&html, "index=")
        .into_iter()
        .map(str::to_string)
        .collect();
    for index in indexes {
        let cmd = format!("cmd=newAct&subtype=145&op=2&index={index}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &page);
    }
}

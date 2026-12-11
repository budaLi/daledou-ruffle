//! 十六周年生日祝福
//!
//! 逐个送出生日祝福

use crate::dw::daledou::DaLeDou;
use crate::dw::html::numbers_after;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "十六周年生日祝福";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=165&op=1").await else {
        return;
    };
    let days: Vec<String> = numbers_after(&html, "day=")
        .into_iter()
        .map(str::to_string)
        .collect();

    for day in days {
        let cmd = format!("cmd=newAct&subtype=165&op=3&day={day}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &page);
    }
}

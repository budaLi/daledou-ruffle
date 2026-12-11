//! 新春登录礼
//!
//! 领取全部可领的新春登录礼

use crate::dw::daledou::DaLeDou;
use crate::dw::html::numbers_after;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "新春登录礼";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=99&op=0").await else {
        return;
    };
    let days: Vec<String> = numbers_after(&html, "day=")
        .into_iter()
        .map(str::to_string)
        .collect();
    if days.is_empty() {
        d.log(TASK, "没有礼包领取");
        return;
    }

    for day in days {
        let cmd = format!("cmd=newAct&subtype=99&op=1&day={day}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &html);
    }
}

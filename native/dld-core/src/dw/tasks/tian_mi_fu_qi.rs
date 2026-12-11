//! 甜蜜夫妻
//!
//! 有夫妻关系领取甜蜜好礼，单身领取鼓励好礼

use crate::dw::daledou::DaLeDou;
use crate::dw::html::numbers_after;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "甜蜜夫妻";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=129").await else {
        return;
    };
    let flags: Vec<String> = numbers_after(&html, "flag=")
        .into_iter()
        .map(str::to_string)
        .collect();

    for flag in flags {
        let cmd = format!("cmd=newAct&subtype=129&op=1&flag={flag}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_between(d, TASK, &page, "】</p>", "<br />");
    }
}

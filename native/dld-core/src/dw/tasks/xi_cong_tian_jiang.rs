//! 喜从天降
//!
//! 按剩余燃放次数燃放烟花

use crate::dw::daledou::DaLeDou;
use crate::dw::html::number_after;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "喜从天降";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=137").await else {
        return;
    };
    let Some(count) = number_after(&html, "剩余燃放次数：").and_then(|v| v.parse::<u32>().ok())
    else {
        d.log(TASK, "获取燃放次数失败");
        return;
    };

    for _ in 0..count {
        let Some(html) = get(d, TASK, "cmd=newAct&subtype=137&op=1").await else {
            return;
        };
        log_first_line(d, TASK, &html);
    }
}

//! 元宵节
//!
//! 领取元宵节礼包与许愿奖励

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "元宵节";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=101&op=1").await else {
        return;
    };
    log_between(d, TASK, &html, "】</p>", "<br />");

    let Some(html) = get(d, TASK, "cmd=newAct&subtype=101&op=2&index=0").await else {
        return;
    };
    log_between(d, TASK, &html, "】</p>", "<br />");
}

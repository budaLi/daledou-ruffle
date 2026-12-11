//! 五一礼包
//!
//! 领取五一活动的三个礼包

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "五一礼包";

pub async fn run(d: &DaLeDou) {
    for id in 0..3 {
        let cmd = format!("cmd=newAct&subtype=113&op=1&id={id}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        log_between(d, TASK, &html, "】<br /><br />", "<");
    }
}

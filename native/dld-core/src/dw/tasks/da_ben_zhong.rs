//! 大笨钟
//!
//! 领取大笨钟整点奖励

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "大笨钟";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=18").await else {
        return;
    };
    log_between(d, TASK, &html, "<br /><br /><br />", "<br />");
}

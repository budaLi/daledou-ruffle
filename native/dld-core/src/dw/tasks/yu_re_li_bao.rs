//! 预热礼包
//!
//! 领取周年预热礼包

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "预热礼包";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=117&op=1").await else {
        return;
    };
    log_between(d, TASK, &html, "<br /><br />", "<");
}

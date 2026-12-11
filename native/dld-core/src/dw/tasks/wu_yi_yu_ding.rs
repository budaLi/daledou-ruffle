//! 五一预订
//!
//! 领取五一预订奖励

use crate::dw::daledou::DaLeDou;
use crate::dw::html::number_after;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "五一预订";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=lokireservation").await else {
        return;
    };
    let Some(id) = number_after(&html, "idx=") else {
        return;
    };

    let cmd = format!("cmd=lokireservation&op=draw&idx={id}");
    let Some(html) = get(d, TASK, &cmd).await else {
        return;
    };
    log_between(d, TASK, &html, "<br /><br />", "<");
}

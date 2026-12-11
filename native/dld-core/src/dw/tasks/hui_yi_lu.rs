//! 回忆录
//!
//! 每周四领取回忆礼包、进阶礼包

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "回忆录";

pub async fn run(d: &DaLeDou) {
    if ZonedDateTime::now().weekday() != Weekday::Thursday {
        return;
    }

    for id in 1..=10 {
        let cmd = format!("cmd=newAct&subtype=171&op=3&id={id}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        log_between(d, TASK, &html, "6点<br />", "<br />");
    }
}

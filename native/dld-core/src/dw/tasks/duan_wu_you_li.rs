//! 端午有礼
//!
//! 周四领取端午香粽礼包

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "端午有礼";

pub async fn run(d: &DaLeDou) {
    if ZonedDateTime::now().weekday() != Weekday::Thursday {
        return;
    }

    for _ in 0..2 {
        let Some(html) = get(d, TASK, "cmd=newAct&subtype=121&op=1&index=3").await else {
            return;
        };
        log_between(d, TASK, &html, "】<br /><br />", "<br />");
        if html.contains("您的端午香粽不足") {
            break;
        }
    }

    let Some(html) = get(d, TASK, "cmd=newAct&subtype=121&op=1&index=2").await else {
        return;
    };
    log_between(d, TASK, &html, "】<br /><br />", "<br />");
}

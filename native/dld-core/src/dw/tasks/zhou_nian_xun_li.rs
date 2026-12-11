//! 周年巡礼
//!
//! 周四逐个场景领取周年巡礼礼物

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::number_after;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "周年巡礼";

pub async fn run(d: &DaLeDou) {
    if ZonedDateTime::now().weekday() != Weekday::Thursday {
        return;
    }

    for scene in 1..=7u32 {
        let cmd = format!("cmd=newAct&subtype=150&op=2&sceneId={scene}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };

        if html.contains("他已经给过你礼物了") {
            d.log(TASK, &format!("地点{scene}礼物已领取"));
            continue;
        }
        if scene == 7 && !html.contains("点击继续") {
            d.log(TASK, &format!("地点{scene}礼物已领取"));
            continue;
        }

        let Some(id) = number_after(&html, "itemId=").map(str::to_string) else {
            continue;
        };
        let cmd = format!("cmd=newAct&subtype=150&op=5&itemId={id}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        log_between(d, TASK, &html, "礼物<br />", "<br />");
    }
}

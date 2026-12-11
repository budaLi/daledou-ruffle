//! 长安盛会
//!
//! 领取盛会豪礼与签到宝箱，再消耗转动次数参与全民挑战

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{number_after, numbers_after};
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "长安盛会";

pub async fn run(d: &DaLeDou) {
    let Some(mut html) = get(d, TASK, "cmd=newAct&subtype=118&op=2&select_id=5089").await else {
        return;
    };
    let ids: Vec<String> = numbers_after(&html, "op=1&amp;id=")
        .into_iter()
        .map(str::to_string)
        .collect();

    for id in ids {
        if id == "1" || id == "2" {
            let cmd = format!("cmd=newAct&subtype=118&op=1&id={id}");
            let Some(page) = get(d, TASK, &cmd).await else {
                return;
            };
            log_first_line(d, TASK, &page);
            html = page;
        } else {
            let Some(count) =
                number_after(&html, "剩余转动次数：").and_then(|value| value.parse::<u32>().ok())
            else {
                d.log(TASK, "获取剩余转动次数失败");
                return;
            };
            for _ in 0..count {
                let cmd = format!("cmd=newAct&subtype=118&op=1&id={id}");
                let Some(page) = get(d, TASK, &cmd).await else {
                    return;
                };
                log_first_line(d, TASK, &page);
                html = page;
            }
        }
    }
}

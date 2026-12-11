//! 冰雪企缘
//!
//! 领取冰雪企缘提供的全部礼包

use crate::dw::daledou::DaLeDou;
use crate::dw::html::numbers_after;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "冰雪企缘";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=158&op=0").await else {
        return;
    };
    let gifts: Vec<String> = numbers_after(&html, "gift_type=")
        .into_iter()
        .map(str::to_string)
        .collect();
    if gifts.is_empty() {
        d.log(TASK, "没有礼包领取");
        return;
    }

    for gift in gifts {
        let cmd = format!("cmd=newAct&subtype=158&op=2&gift_type={gift}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &page);
    }
}

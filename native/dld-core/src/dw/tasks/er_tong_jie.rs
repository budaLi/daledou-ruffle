//! 儿童节
//!
//! 疯狂许愿并领取愿望奖励

use crate::core::config::parse_type;
use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "儿童节";

pub async fn run(d: &DaLeDou) {
    let Some(mut html) = get(d, TASK, "cmd=newAct&subtype=130").await else {
        return;
    };
    if html.contains("取消返回") {
        let Some(page) = get(d, TASK, "cmd=newAct&subtype=130&op=6").await else {
            return;
        };
        html = page;
    }
    if !html.contains("op=2") {
        d.log(TASK, "你已经领取过了");
        return;
    }

    let Some((wish_type, sub_type)) = parse_type(&d.config().儿童节.id) else {
        d.log(TASK, "你没有设置儿童节");
        return;
    };
    let cmd = format!("cmd=newAct&subtype=130&op=2&type={wish_type}");
    if get(d, TASK, &cmd).await.is_none() {
        return;
    }
    let cmd = format!("cmd=newAct&subtype=130&op=3&type={wish_type}&sub_type={sub_type}");
    let Some(html) = get(d, TASK, &cmd).await else {
        return;
    };
    log_between(d, TASK, &html, "】</p>", "<");
}

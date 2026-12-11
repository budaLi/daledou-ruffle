//! 金秋福利
//!
//! 反向历练并自动挑战斗神塔

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{dou_shen_ta, fan_xiang_li_lian};

const TASK: &str = "金秋福利";

pub async fn run(d: &DaLeDou) {
    let config = &d.config().金秋福利;
    fan_xiang_li_lian(d, TASK, config.历练.enabled).await;
    dou_shen_ta(d, TASK, config.斗神塔.count).await;
}

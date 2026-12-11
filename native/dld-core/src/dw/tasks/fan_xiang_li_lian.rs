//! 反向历练
//!
//! 依次挑战历练场景中的 BOSS

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::fan_xiang_li_lian;

const TASK: &str = "反向历练";

pub async fn run(d: &DaLeDou) {
    fan_xiang_li_lian(d, TASK, true).await;
}

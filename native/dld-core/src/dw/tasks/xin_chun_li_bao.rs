//! 新春礼包
//!
//! 依次领取三个新春礼包

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "新春礼包";
/// 新春礼包 ID
const GIFT_IDS: [u32; 3] = [280, 281, 282];

pub async fn run(d: &DaLeDou) {
    for id in GIFT_IDS {
        let cmd = format!("cmd=xinChunGift&subtype=2&giftid={id}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &html);
    }
}

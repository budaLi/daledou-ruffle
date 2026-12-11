//! 煮元宵
//!
//! 领取烹饪次数后反复搅拌，成熟度足够时收下元宵

use crate::dw::daledou::DaLeDou;
use crate::dw::html::number_after;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "煮元宵";
/// 烹饪次数上限
const COOK_TIMES: u32 = 4;
/// 每次烹饪的最多搅拌次数
const STIR_TIMES: u32 = 20;
/// 成熟度达标值
const MATURITY: u32 = 96;

pub async fn run(d: &DaLeDou) {
    if get(d, TASK, "cmd=yuanxiao2014").await.is_none() {
        return;
    }

    for _ in 0..COOK_TIMES {
        let Some(html) = get(d, TASK, "cmd=yuanxiao2014&op=1").await else {
            return;
        };
        if html.contains("领取烹饪次数") {
            d.log(TASK, "没有烹饪次数了");
            break;
        }

        let mut html = html;
        for _ in 0..STIR_TIMES {
            let Some(maturity) =
                number_after(&html, "当前元宵成熟度：").and_then(|v| v.parse::<u32>().ok())
            else {
                d.log(TASK, "获取元宵成熟度失败");
                return;
            };
            if maturity < MATURITY {
                let Some(page) = get(d, TASK, "cmd=yuanxiao2014&op=2").await else {
                    return;
                };
                html = page;
                continue;
            }

            let Some(page) = get(d, TASK, "cmd=yuanxiao2014&op=3").await else {
                return;
            };
            log_between(d, TASK, &page, "活动规则</a><br /><br />", "。");
            break;
        }
    }
}

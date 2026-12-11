//! 客栈同福
//!
//! 页面出现配置中的指定字符时献酒，直到黄酒用尽或没有匹配

use crate::dw::daledou::DaLeDou;
use crate::dw::html::number_after;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "客栈同福";

pub async fn run(d: &DaLeDou) {
    let patterns = &d.config().客栈同福.献酒;
    if patterns.is_empty() {
        d.log(TASK, "你没有设置出现字符");
        return;
    }

    let Some(html) = get(d, TASK, "cmd=newAct&subtype=154").await else {
        return;
    };
    let Some(count) = number_after(&html, "现有黄酒数量：").and_then(|v| v.parse::<u32>().ok())
    else {
        d.log(TASK, "获取黄酒数量失败");
        return;
    };
    if count == 0 {
        d.log(TASK, "黄酒数量不足");
        return;
    }

    let mut is_libation = false;
    for _ in 0..count {
        for pattern in patterns {
            let Some(html) = get(d, TASK, "cmd=newAct&subtype=154").await else {
                return;
            };
            if !html.contains(pattern.as_str()) {
                continue;
            }

            is_libation = true;
            let Some(html) = get(d, TASK, "cmd=newAct&subtype=155").await else {
                return;
            };
            log_between(d, TASK, &html, "】<br /><p>", "<br />");
            if html.contains("黄酒不足") {
                return;
            }
        }

        if !is_libation {
            d.log(TASK, "没有找到匹配，本次无操作");
            break;
        }
    }
}

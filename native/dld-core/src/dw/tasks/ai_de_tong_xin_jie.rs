//! 爱的同心结
//!
//! 按配置赠送同心结，再按顺序兑换礼包

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "爱的同心结";
/// 兑换顺序与次数：礼包5、4、3、2、1
const 兑换: [(u32, u32); 5] = [(4016, 2), (4015, 4), (4014, 10), (4013, 16), (4012, 20)];

pub async fn run(d: &DaLeDou) {
    for uin in &d.config().爱的同心结.qq {
        let cmd = format!("cmd=loveknot&sub=3&uin={uin}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &html);
        if html.contains("你当前没有同心结哦") {
            break;
        }
    }

    for (id, count) in 兑换 {
        for _ in 0..count {
            let cmd = format!("cmd=loveknot&sub=2&id={id}");
            let Some(html) = get(d, TASK, &cmd).await else {
                return;
            };
            log_first_line(d, TASK, &html);
            if !html.contains("恭喜您兑换成功") {
                break;
            }
        }
    }
}

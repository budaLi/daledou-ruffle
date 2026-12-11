//! 星盘
//!
//! 每周四按现有材料把宝石合成为更高的 2、3、4 级

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{leading_number, trailing_number};
use crate::dw::tasks::common::{MATERIALS_ONLY, first_line, get};

const TASK: &str = "星盘";

pub async fn run(d: &DaLeDou) {
    if ZonedDateTime::now().weekday() != Weekday::Thursday {
        return;
    }

    if MATERIALS_ONLY {
        d.log(TASK, "已按「只堆材料」停用：不合成宝石");
        return;
    }

    for gem_type in 1..=8 {
        let cmd = format!("cmd=astrolabe&op=showgemupgrade&gem_type={gem_type}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };

        // 首条是表头说明，从第二条取最多三个可合成宝石
        let items: Vec<_> = 宝石项(&html).into_iter().skip(1).take(3).collect();
        for (material_name, gem, need, possess) in items {
            let (Ok(need), Ok(possess)) = (need.parse::<u32>(), possess.parse::<u32>()) else {
                continue;
            };
            if need == 0 {
                continue;
            }
            for _ in 0..possess / need {
                let cmd = format!("cmd=astrolabe&op=upgradegem&gem_type={gem_type}&gem={gem}");
                let Some(page) = get(d, TASK, &cmd).await else {
                    return;
                };
                d.log(TASK, &format!("{material_name} -> {}", first_line(&page)));
            }
        }
    }
}

/// 取所有「=名称=…gem=编号…数量 （拥有数」中的 (名称, 宝石, 需要, 拥有)
///
/// 对应 `findall(r"<br />=(.*?)=.*?gem=(\d+).*?(\d+) （(\d+)")`
fn 宝石项(html: &str) -> Vec<(&str, &str, &str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, after)) = rest.split_once("<br />=") {
        let Some((material_name, after_name)) = after.split_once('=') else {
            rest = after;
            continue;
        };
        let Some((_, after_gem)) = after_name.split_once("gem=") else {
            rest = after_name;
            continue;
        };
        let gem = leading_number(after_gem);
        if gem.is_empty() {
            rest = after_gem;
            continue;
        }
        let after_gem = &after_gem[gem.len()..];
        let Some((need, possess, consumed)) = 需求(after_gem) else {
            rest = after_gem;
            continue;
        };
        out.push((material_name, gem, need, possess));
        rest = &after_gem[consumed..];
    }
    out
}

/// 取「需要数量 （拥有数量」，返回两者以及拥有数量之后的位置
fn 需求(text: &str) -> Option<(&str, &str, usize)> {
    let mut rest = text;
    let mut offset = 0;
    while let Some((before, after)) = rest.split_once(" （") {
        let need = trailing_number(before);
        let after_pos = offset + before.len() + " （".len();
        let possess = leading_number(after);
        if !need.is_empty() && !possess.is_empty() {
            return Some((need, possess, after_pos + possess.len()));
        }
        offset = after_pos;
        rest = after;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_宝石项() {
        let html = concat!(
            "<br />=表头说明= gem=0 0 （0",
            "<br />=攻击宝石= gem=12 5 （17",
            "<br />=防御宝石= gem=13 4 （12",
        );
        assert_eq!(
            宝石项(html),
            vec![
                ("表头说明", "0", "0", "0"),
                ("攻击宝石", "12", "5", "17"),
                ("防御宝石", "13", "4", "12"),
            ]
        );
    }

    #[test]
    fn test_需求() {
        assert_eq!(需求("5 （17尾部"), Some(("5", "17", 1 + 4 + 2)));
        assert_eq!(需求("没有数量"), None);
    }
}

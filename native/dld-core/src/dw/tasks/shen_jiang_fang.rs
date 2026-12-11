//! 神匠坊
//!
//! 每周四普通合成符石、分解多余符石，再用符石水晶打造符石

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{between, leading_number, number_after};
use crate::dw::tasks::common::{MATERIALS_ONLY, NO_CONTENT, get};

const TASK: &str = "神匠坊";

pub async fn run(d: &DaLeDou) {
    if ZonedDateTime::now().weekday() != Weekday::Thursday {
        return;
    }

    if MATERIALS_ONLY {
        d.log(TASK, "已按「只堆材料」停用：不合成、不分解、不打造符石");
        return;
    }

    普通合成(d).await;
    符石分解(d).await;
    符石打造(d).await;
}

async fn 普通合成(d: &DaLeDou) {
    for page_no in 1..20 {
        let cmd = format!("cmd=weapongod&sub=12&stone_type=0&quality=0&page={page_no}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        // 先记下分页信息，合成请求会覆盖页面内容
        let has_next = html.contains("下一页");

        for (possess, need, stone_id) in 合成项(&html) {
            let (Ok(possess), Ok(need)) = (possess.parse::<u32>(), need.parse::<u32>()) else {
                continue;
            };
            if need == 0 {
                continue;
            }
            for _ in 0..possess / need {
                let cmd = format!("cmd=weapongod&sub=13&stone_id={stone_id}");
                let Some(page) = get(d, TASK, &cmd).await else {
                    return;
                };
                d.log(
                    TASK,
                    between(&page, "背包<br /></p>", "<").unwrap_or(NO_CONTENT),
                );
            }
        }

        if !has_next {
            break;
        }
    }
}

async fn 符石分解(d: &DaLeDou) {
    let mut stones: Vec<(String, String, String)> = Vec::new();
    for page_no in 1..10 {
        d.log(TASK, &format!("查找符石分解第 {page_no} 页"));
        let cmd = format!("cmd=weapongod&sub=9&stone_type=0&page={page_no}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        stones.extend(分解项(&html).into_iter().map(|(name, num, stone_id)| {
            (name.to_string(), num.to_string(), stone_id.to_string())
        }));
        if !html.contains("下一页") {
            break;
        }
    }

    for (name, num, stone_id) in stones {
        // 只分解 1、2 级符石
        if !name.ends_with('I') || name.ends_with("III") {
            continue;
        }
        let cmd = format!("cmd=weapongod&sub=11&stone_id={stone_id}&num={num}&i_p_w={num}%7C");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        let result = between(&page, "背包</a><br /></p>", "<").unwrap_or(NO_CONTENT);
        d.log(TASK, &format!("{name} -> {result}"));
    }
}

async fn 符石打造(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=weapongod&sub=7").await else {
        return;
    };
    let Some(count) = number_after(&html, "符石水晶：").and_then(|value| value.parse::<u32>().ok())
    else {
        d.log(TASK, "获取符石水晶数量失败");
        return;
    };

    for _ in 0..count / 60 {
        let Some(page) = get(d, TASK, "cmd=weapongod&sub=8&produce_type=1&times=10").await else {
            return;
        };
        d.log(
            TASK,
            between(&page, "背包</a><br /></p>", "<").unwrap_or(NO_CONTENT),
        );
    }
    for _ in 0..(count % 60) / 6 {
        let Some(page) = get(d, TASK, "cmd=weapongod&sub=8&produce_type=1&times=1").await else {
            return;
        };
        d.log(
            TASK,
            between(&page, "背包</a><br /></p>", "<").unwrap_or(NO_CONTENT),
        );
    }
}

/// 取所有「拥有：拥有数/需要数…stone_id=编号」
///
/// 对应 `findall(r"拥有：(\d+)/(\d+).*?stone_id=(\d+)")`
fn 合成项(html: &str) -> Vec<(&str, &str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, after)) = rest.split_once("拥有：") {
        let possess = leading_number(after);
        if possess.is_empty() {
            rest = after;
            continue;
        }
        let after_possess = &after[possess.len()..];
        let Some(after_slash) = after_possess.strip_prefix('/') else {
            rest = after_possess;
            continue;
        };
        let need = leading_number(after_slash);
        if need.is_empty() {
            rest = after_slash;
            continue;
        }
        let after_need = &after_slash[need.len()..];
        let Some((stone_id, inner)) = 键值数字(after_need, "stone_id=") else {
            rest = after_need;
            continue;
        };
        out.push((possess, need, stone_id));
        rest = &after_need[inner..];
    }
    out
}

/// 取所有「>编号. 名称 (数量:数量)…stone_id=编号」
///
/// 对应 `findall(r">\d+. (.*?) \(数量:(\d+).*?stone_id=(\d+)")`
fn 分解项(html: &str) -> Vec<(&str, &str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, after)) = rest.split_once('>') {
        let number = leading_number(after);
        if number.is_empty() {
            rest = after;
            continue;
        }
        let after_number = &after[number.len()..];
        let Some(any) = after_number.chars().next() else {
            break;
        };
        let after_any = &after_number[any.len_utf8()..];
        let Some(after_space) = after_any.strip_prefix(' ') else {
            rest = after_any;
            continue;
        };
        let Some((name, after_name)) = after_space.split_once(" (数量:") else {
            rest = after_space;
            continue;
        };
        let num = leading_number(after_name);
        if num.is_empty() {
            rest = after_name;
            continue;
        }
        let after_num = &after_name[num.len()..];
        let Some((stone_id, inner)) = 键值数字(after_num, "stone_id=") else {
            rest = after_num;
            continue;
        };
        out.push((name, num, stone_id));
        rest = &after_num[inner..];
    }
    out
}

/// 在文本中查找 `key` 后紧跟的数字，返回数字及数字之后的位置
fn 键值数字<'a>(text: &'a str, key: &str) -> Option<(&'a str, usize)> {
    let mut rest = text;
    while let Some((_, tail)) = rest.split_once(key) {
        let digits = leading_number(tail);
        if !digits.is_empty() {
            let consumed = text.len() - tail.len() + digits.len();
            return Some((digits, consumed));
        }
        rest = tail;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_合成项() {
        let html = "拥有：5/2 石头<a stone_id=7>拥有：1/3 stone_id=8";
        assert_eq!(合成项(html), vec![("5", "2", "7"), ("1", "3", "8")]);
    }

    #[test]
    fn test_分解项() {
        let html = ">3. 一级符石 (数量:12) <a stone_id=9>>4、 二级符石 (数量:2) stone_id=10";
        assert_eq!(
            分解项(html),
            vec![("一级符石", "12", "9"), ("二级符石", "2", "10")]
        );
    }
}

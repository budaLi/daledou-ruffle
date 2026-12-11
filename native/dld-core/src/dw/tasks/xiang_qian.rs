//! 镶嵌
//!
//! 每周四把魂珠碎片合成为 1 级，再逐级升级魂珠

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{between, leading_number};
use crate::dw::tasks::common::{MATERIALS_ONLY, NO_CONTENT, get};

const TASK: &str = "镶嵌";

pub async fn run(d: &DaLeDou) {
    if ZonedDateTime::now().weekday() != Weekday::Thursday {
        return;
    }

    if MATERIALS_ONLY {
        d.log(TASK, "已按「只堆材料」停用：不合成碎片、不升级魂珠");
        return;
    }

    for pearl_type in 1..=7 {
        let cmd = format!("cmd=upgradepearl&type=1&pearl_type={pearl_type}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        let 碎片: Vec<_> = 碎片项(&html);
        let 魂珠: Vec<_> = 魂珠项(&html).into_iter().take(3).collect();

        for (need, possess, exchangetype) in 碎片 {
            let (Ok(need), Ok(possess)) = (need.parse::<u32>(), possess.parse::<u32>()) else {
                continue;
            };
            if need == 0 {
                continue;
            }
            for _ in 0..possess / need {
                // 魂珠碎片 -> 1
                let cmd = format!("cmd=upgradepearl&type=6&exchangetype={exchangetype}");
                let Some(page) = get(d, TASK, &cmd).await else {
                    return;
                };
                d.log(
                    TASK,
                    between(&page, "魂珠升级</p><p>", "</p>").unwrap_or(NO_CONTENT),
                );
            }
        }

        for (material_name, need, possess, pearl_id) in 魂珠 {
            let (Ok(need), Ok(possess)) = (need.parse::<u32>(), possess.parse::<u32>()) else {
                continue;
            };
            if need == 0 {
                continue;
            }
            for _ in 0..possess / need {
                // 1 -> 2 -> 3 -> 4
                let cmd =
                    format!("cmd=upgradepearl&type=3&pearl_id={pearl_id}&pearl_type={pearl_type}");
                let Some(page) = get(d, TASK, &cmd).await else {
                    return;
                };
                let result = between(&page, "魂珠升级</p><p>", "<").unwrap_or(NO_CONTENT);
                d.log(TASK, &format!("{material_name} -> {result}"));
            }
        }
    }
}

/// 取所有「…:需要, 拥有…exchangetype=编号」
///
/// 对应 `findall(r"<br />.*?:(\d+), (\d+).*?exchangetype=(\d+)")`
fn 碎片项(html: &str) -> Vec<(&str, &str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, after)) = rest.split_once("<br />") {
        let Some((need, possess, exchangetype, consumed)) = 碎片匹配(after) else {
            rest = after;
            continue;
        };
        out.push((need, possess, exchangetype));
        rest = &after[consumed..];
    }
    out
}

fn 碎片匹配(text: &str) -> Option<(&str, &str, &str, usize)> {
    let mut search = 0;
    while let Some(pos) = text[search..].find(':') {
        let colon = search + pos;
        let after_colon = &text[colon + 1..];
        let need = leading_number(after_colon);
        if need.is_empty() {
            search = colon + 1;
            continue;
        }
        let after_need = &after_colon[need.len()..];
        let Some(after_sep) = after_need.strip_prefix(", ") else {
            search = colon + 1;
            continue;
        };
        let possess = leading_number(after_sep);
        if possess.is_empty() {
            search = colon + 1;
            continue;
        }
        let after_possess = &after_sep[possess.len()..];
        let (exchangetype, inner) = 键值数字(after_possess, "exchangetype=")?;
        let consumed = colon + 1 + need.len() + ", ".len() + possess.len() + inner;
        return Some((need, possess, exchangetype, consumed));
    }
    None
}

/// 取所有「>换行名称:需要, 拥有…pearl_id=编号」
///
/// 对应 `findall(r"><br />(.*?):(\d+), (\d+).*?pearl_id=(\d+)")`
fn 魂珠项(html: &str) -> Vec<(&str, &str, &str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, after)) = rest.split_once("><br />") {
        let Some((material_name, need, possess, pearl_id, consumed)) = 魂珠匹配(after) else {
            rest = after;
            continue;
        };
        out.push((material_name, need, possess, pearl_id));
        rest = &after[consumed..];
    }
    out
}

fn 魂珠匹配(text: &str) -> Option<(&str, &str, &str, &str, usize)> {
    let mut search = 0;
    while let Some(pos) = text[search..].find(':') {
        let colon = search + pos;
        let after_colon = &text[colon + 1..];
        let need = leading_number(after_colon);
        if need.is_empty() {
            search = colon + 1;
            continue;
        }
        let after_need = &after_colon[need.len()..];
        let Some(after_sep) = after_need.strip_prefix(", ") else {
            search = colon + 1;
            continue;
        };
        let possess = leading_number(after_sep);
        if possess.is_empty() {
            search = colon + 1;
            continue;
        }
        let after_possess = &after_sep[possess.len()..];
        let (pearl_id, inner) = 键值数字(after_possess, "pearl_id=")?;
        let consumed = colon + 1 + need.len() + ", ".len() + possess.len() + inner;
        return Some((&text[..colon], need, possess, pearl_id, consumed));
    }
    None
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
    fn test_碎片项() {
        let html = concat!(
            "<br />魂珠碎片:5, 17<a href=\"?exchangetype=3\">",
            "<br />说明:没有数字",
            "<br />其它:2, 9 后面 exchangetype=7",
        );
        assert_eq!(碎片项(html), vec![("5", "17", "3"), ("2", "9", "7")]);
    }

    #[test]
    fn test_魂珠项() {
        let html = concat!(
            "><br />一级魂珠:4, 8<a href=\"?pearl_id=41\">",
            "><br />二级魂珠:2, 3<a href=\"?pearl_id=42\">",
        );
        assert_eq!(
            魂珠项(html),
            vec![("一级魂珠", "4", "8", "41"), ("二级魂珠", "2", "3", "42")]
        );
    }
}

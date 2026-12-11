//! 春联大赛
//!
//! 按题库选择下联，并领取斗币

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{leading_number, numbers_between};
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "春联大赛";

pub async fn run(d: &DaLeDou) {
    let Some(mut html) = get(d, TASK, "cmd=newAct&subtype=146&op=1").await else {
        return;
    };
    if html.contains("您的活跃度不足") {
        d.log(TASK, "您的活跃度不足50");
        return;
    }

    let couplets = &d.config().春联大赛.对联;
    for _ in 0..3 {
        if html.contains("今日答题已结束") {
            d.log(TASK, "今日答题已结束");
            break;
        }

        let shang_lian = 上联(&html);
        if let Some(shang_lian) = shang_lian {
            d.log(TASK, &format!("上联: {shang_lian}"));
        }

        let Some(couplets) = shang_lian.and_then(|shang| couplets.get(shang)) else {
            d.log(TASK, "题库没有找到对联，请在配置文件更新题库");
            break;
        };
        let Some(index) = 选项表(&html).and_then(|options| 选择(&options, couplets)) else {
            d.log(TASK, "题库没有找到对联，请在配置文件更新题库");
            break;
        };

        let cmd = format!("cmd=newAct&subtype=146&op=3&index={index}");
        let Some(_) = get(d, TASK, &cmd).await else {
            return;
        };
        d.log(TASK, &format!("下联: {couplets}"));

        let Some(page) = get(d, TASK, "cmd=newAct&subtype=146&op=2").await else {
            return;
        };
        log_first_line(d, TASK, &page);
        html = page;
    }

    let ids: Vec<String> = numbers_between(&html, "id=", "\">领取")
        .into_iter()
        .map(str::to_string)
        .collect();
    for id in ids {
        let cmd = format!("cmd=newAct&subtype=146&op=4&id={id}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &page);
    }
}

/// 在选项表中查找与题库下联一致的 index
fn 选择<'a>(options: &[(&'a str, &'a str)], couplets: &str) -> Option<&'a str> {
    options
        .iter()
        .find(|(text, _)| *text == couplets)
        .map(|(_, index)| *index)
}

/// 取「上联：」后直到空格或 `&` 的内容
fn 上联(html: &str) -> Option<&str> {
    let rest = html.split_once("上联：")?.1;
    let end = rest.find([' ', '&']).unwrap_or(rest.len());
    Some(&rest[..end])
}

/// 取 A、B、C 三个选项
fn 选项表(html: &str) -> Option<Vec<(&str, &str)>> {
    let mut options = Vec::new();
    for label in ['A', 'B', 'C'] {
        options.push(选项(html, label)?);
    }
    Some(options)
}

/// 对应 `findall(r"<br />A.(.*?)<.*?index=(\d+)")[0]`
fn 选项(html: &str, label: char) -> Option<(&str, &str)> {
    let prefix = format!("<br />{label}");
    let rest = html.split_once(&prefix)?.1;
    let mut chars = rest.char_indices();
    let (_, any) = chars.next()?;
    let after_any = &rest[any.len_utf8()..];
    let (text, after_text) = after_any.split_once('<')?;
    let (_, after_index) = after_text.split_once("index=")?;
    let index = leading_number(after_index);
    if index.is_empty() {
        return None;
    }
    Some((text, index))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_上联() {
        assert_eq!(上联("上联：天增岁月人增寿&nbsp;"), Some("天增岁月人增寿"));
        assert_eq!(上联("上联：春回大地"), Some("春回大地"));
        assert_eq!(上联("没有上联"), None);
    }

    #[test]
    fn test_选项() {
        let html = "<br />A. 福满人间<br />index=11<br />B、新春大吉<br />index=12";
        assert_eq!(选项(html, 'A'), Some((" 福满人间", "11")));
        assert_eq!(选项(html, 'B'), Some(("新春大吉", "12")));
        assert_eq!(选项(html, 'C'), None);
    }
}

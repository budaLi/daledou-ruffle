//! 愚人节
//!
//! 燃放礼花获取幸运值，并拆开全部礼包

use crate::dw::daledou::DaLeDou;
use crate::dw::html::numbers_between;
use crate::dw::tasks::common::get;

const TASK: &str = "愚人节";
/// 礼花燃放次数上限
const FIRE_TIMES: u32 = 5;

pub async fn run(d: &DaLeDou) {
    let Some(mut html) = get(d, TASK, "cmd=foolsday&gb_id=5").await else {
        return;
    };
    log文案(d, &html);
    for _ in 1..FIRE_TIMES {
        if !html.contains("提升20幸运值") {
            break;
        }
        let Some(page) = get(d, TASK, "cmd=foolsday&gb_id=5").await else {
            return;
        };
        log文案(d, &page);
        html = page;
    }

    let ids: Vec<String> = numbers_between(&html, "gb_id=", "\">拆开")
        .into_iter()
        .map(str::to_string)
        .collect();
    for id in ids {
        let Some(mut page) = get(d, TASK, &format!("cmd=foolsday&gb_id={id}")).await else {
            return;
        };
        if page.contains("确认") {
            d.log(TASK, "今日幸运度较低，是否确认拆开礼包？");
            let Some(next) = get(d, TASK, "cmd=foolsday&gb_id=1").await else {
                return;
            };
            page = next;
        }
        log文案(d, &page);
    }
}

/// 记录活动结果；解析失败时给出一条可读提示
fn log文案(d: &DaLeDou, html: &str) {
    match 愚人节文案(html) {
        Some(text) => d.log(TASK, text),
        None => d.log(TASK, "未获取到礼包结果"),
    }
}

/// 取首个「数字<br /><br />文案<」中的文案
fn 愚人节文案(html: &str) -> Option<&str> {
    const 标记: &str = "<br /><br />";
    let mut rest = html;
    while let Some(pos) = rest.find(标记) {
        if rest[..pos].ends_with(|c: char| c.is_ascii_digit()) {
            let after = &rest[pos + 标记.len()..];
            return after.split_once('<').map(|(text, _)| text);
        }
        rest = &rest[pos + 标记.len()..];
    }
    None
}

#[cfg(test)]
mod tests {
    use super::愚人节文案;

    #[test]
    fn test_愚人节文案() {
        assert_eq!(
            愚人节文案("幸运值1<br /><br />获得100点券<br />继续"),
            Some("获得100点券")
        );
        assert_eq!(愚人节文案("没有数字<br /><br />前的内容"), None);
        assert_eq!(愚人节文案("前文<br /><br />无数字"), None);
    }
}

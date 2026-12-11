//! 兵法
//!
//! 周四为队伍助威并领取助威奖励，周六领取冠军奖励

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::leading_number;
use crate::dw::tasks::common::{get, log_between};

const TASK: &str = "兵法";

pub async fn run(d: &DaLeDou) {
    let today = ZonedDateTime::now().weekday();

    if today == Weekday::Thursday {
        let Some(html) = get(d, TASK, "cmd=brofight&subtype=13").await else {
            return;
        };
        if let Some(teamid) = 助威队伍(&html) {
            let cmd = format!("cmd=brofight&subtype=13&teamid={teamid}&type=5&op=cheer");
            let Some(page) = get(d, TASK, &cmd).await else {
                return;
            };
            log_between(d, TASK, &page, "领奖</a><br />", "<br />");
        }
    }

    if today != Weekday::Saturday {
        return;
    }

    let Some(html) = get(d, TASK, "cmd=brofight&subtype=13&op=draw").await else {
        return;
    };
    log_between(d, TASK, &html, "领奖</a><br />", "<br />");

    for fight_type in 1..=5 {
        let cmd = format!("cmd=brofight&subtype=10&type={fight_type}");
        let Some(html) = get(d, TASK, &cmd).await else {
            return;
        };
        for (remainder, champion_uin) in 排行项(&html) {
            // 剩余次数为 0 表示该组已领过
            if remainder == "0" {
                continue;
            }
            let cmd = format!(
                "cmd=brofight&subtype=10&op=draw&champion_uin={champion_uin}&type={fight_type}"
            );
            let Some(page) = get(d, TASK, &cmd).await else {
                return;
            };
            log_between(d, TASK, &page, "排行</a><br />", "<br />");
            return;
        }
    }
}

/// 取「teamid=编号…助威</a>」中的编号
fn 助威队伍(html: &str) -> Option<&str> {
    let mut rest = html;
    while let Some((_, tail)) = rest.split_once("teamid=") {
        let teamid = leading_number(tail);
        if !teamid.is_empty() && tail[teamid.len()..].contains("助威</a>") {
            return Some(teamid);
        }
        rest = tail;
    }
    None
}

/// 取所有「50000…剩余次数…champion_uin=编号」
///
/// 对应 `findall(r"50000.*?(\d+).*?champion_uin=(\d+)")`
fn 排行项(html: &str) -> Vec<(&str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, after)) = rest.split_once("50000") {
        let Some((remainder, tail)) = 首个数字(after) else {
            rest = after;
            continue;
        };
        let Some((champion_uin, consumed)) = 键值数字(tail, "champion_uin=") else {
            rest = tail;
            continue;
        };
        out.push((remainder, champion_uin));
        rest = &tail[consumed..];
    }
    out
}

/// 取文本中第一段连续数字及数字之后的内容
fn 首个数字(text: &str) -> Option<(&str, &str)> {
    let pos = text.bytes().position(|byte| byte.is_ascii_digit())?;
    let digits = leading_number(&text[pos..]);
    Some((digits, &text[pos + digits.len()..]))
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
    fn test_助威队伍() {
        assert_eq!(助威队伍("a teamid=123&x 助威</a>"), Some("123"));
        assert_eq!(助威队伍("teamid=123 没有按钮"), None);
        assert_eq!(助威队伍("没有队伍"), None);
    }

    #[test]
    fn test_排行项() {
        let html = "50000 abc 120 champion_uin=456 50000 0 champion_uin=789";
        assert_eq!(排行项(html), vec![("120", "456"), ("0", "789")]);
    }
}

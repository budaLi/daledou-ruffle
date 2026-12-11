//! 生肖福卡
//!
//! 好友赠卡、分享福卡、领取福卡，周四再合卡与抽奖

use jiff::ZonedDateTime;
use jiff::civil::Weekday;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{leading_number, numbers_after, numbers_in};
use crate::dw::tasks::common::{get, log_between, log_first_line};

const TASK: &str = "生肖福卡";

pub async fn run(d: &DaLeDou) {
    好友赠卡(d).await;
    分享福卡(d).await;
    领取福卡(d).await;

    if ZonedDateTime::now().weekday() != Weekday::Thursday {
        return;
    }
    合卡(d).await;
    抽奖(d).await;
}

async fn 好友赠卡(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=174&op=4").await else {
        return;
    };
    for (uin, card_id) in 赠卡项(&html) {
        let cmd = format!("cmd=newAct&subtype=174&op=6&oppuin={uin}&card_id={card_id}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_first_line(d, TASK, &page);
    }
}

async fn 分享福卡(d: &DaLeDou) {
    let Some(qq) = d.config().生肖福卡.qq else {
        return;
    };
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=174").await else {
        return;
    };
    let Some((number, card_id)) = 福卡项(&html).into_iter().max_by_key(|(number, _)| *number)
    else {
        return;
    };
    if number < 2 {
        return;
    }

    let cmd = format!("cmd=newAct&subtype=174&op=5&oppuin={qq}&card_id={card_id}&confirm=1");
    let Some(page) = get(d, TASK, &cmd).await else {
        return;
    };
    log_between(d, TASK, &page, "~<br /><br />", "<br />");
}

async fn 领取福卡(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=174").await else {
        return;
    };
    let ids: Vec<String> = numbers_after(&html, "task_id=")
        .into_iter()
        .map(str::to_string)
        .collect();
    for id in ids {
        let cmd = format!("cmd=newAct&subtype=174&op=7&task_id={id}");
        let Some(page) = get(d, TASK, &cmd).await else {
            return;
        };
        log_between(d, TASK, &page, "~<br /><br />", "<br />");
    }
}

async fn 合卡(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=174").await else {
        return;
    };
    let Some((month, day)) = 合卡日期(&html) else {
        return;
    };
    let today = ZonedDateTime::now().date();
    if today.month() as u8 == month && today.day() as u8 == day {
        return;
    }

    let Some(page) = get(d, TASK, "cmd=newAct&subtype=174&op=8").await else {
        return;
    };
    log_between(d, TASK, &page, "。<br /><br />", "<br />");
}

async fn 抽奖(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=174").await else {
        return;
    };
    let Some((month, day)) = 兑奖日期(&html) else {
        return;
    };
    let today = ZonedDateTime::now().date();
    if !(today.month() as u8 == month && today.day() as u8 >= day) {
        return;
    }

    let Some(page) = get(d, TASK, "cmd=newAct&subtype=174&op=9").await else {
        return;
    };
    log_between(d, TASK, &page, "。<br /><br />", "<br />");

    let Some(html) = get(d, TASK, "cmd=newAct&subtype=174&op=2").await else {
        return;
    };
    for (id, data) in 抽奖项(&html) {
        let count = numbers_in(data)
            .into_iter()
            .filter_map(|number| number.parse::<u32>().ok())
            .min();
        let Some(count) = count else {
            continue;
        };
        for _ in 0..count {
            let cmd = format!("cmd=newAct&subtype=174&op=10&id={id}&confirm=1");
            let Some(page) = get(d, TASK, &cmd).await else {
                return;
            };
            let page = if page.contains("您还未合成周年福卡") {
                let cmd = format!("cmd=newAct&subtype=174&op=10&id={id}");
                let Some(next) = get(d, TASK, &cmd).await else {
                    return;
                };
                next
            } else {
                page
            };
            log_between(d, TASK, &page, "幸运抽奖<br /><br />", "<br />");
        }
    }
}

/// 取「合卡时间：…至X月Y日」中的月日
fn 合卡日期(html: &str) -> Option<(u8, u8)> {
    let rest = html.split_once("合卡时间：")?.1;
    至月日(rest)
}

/// 取「兑奖时间：X月Y日」中的月日
fn 兑奖日期(html: &str) -> Option<(u8, u8)> {
    let rest = html.split_once("兑奖时间：")?.1;
    月日(rest)
}

/// 从文本中找到首个「至X月Y日」
fn 至月日(text: &str) -> Option<(u8, u8)> {
    let mut rest = text;
    while let Some(pos) = rest.find('至') {
        let after = &rest[pos + '至'.len_utf8()..];
        if let Some(date) = 月日(after) {
            return Some(date);
        }
        rest = after;
    }
    None
}

/// 解析「X月Y日」
fn 月日(text: &str) -> Option<(u8, u8)> {
    let month = leading_number(text);
    if month.is_empty() {
        return None;
    }
    let after_month = text[month.len()..].strip_prefix('月')?;
    let day = leading_number(after_month);
    if day.is_empty() {
        return None;
    }
    after_month[day.len()..].strip_prefix('日')?;
    Some((month.parse().ok()?, day.parse().ok()?))
}

/// 取「送您…*…oppuin=QQ…id=卡」中的 (QQ, 卡)
fn 赠卡项(html: &str) -> Vec<(&str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some(pos) = rest.find("送您") {
        let after = &rest[pos + "送您".len()..];
        let Some((_, after_star)) = after.split_once('*') else {
            rest = after;
            continue;
        };
        let Some((_, after_uin)) = after_star.split_once("oppuin=") else {
            rest = after_star;
            continue;
        };
        let uin = leading_number(after_uin);
        if uin.is_empty() {
            rest = after_uin;
            continue;
        }
        let after_uin = &after_uin[uin.len()..];
        let Some((_, after_id)) = after_uin.split_once("id=") else {
            rest = after_uin;
            continue;
        };
        let card_id = leading_number(after_id);
        if card_id.is_empty() {
            rest = after_id;
            continue;
        }
        out.push((uin, card_id));
        rest = &after_id[card_id.len()..];
    }
    out
}

/// 取「生肖 数量…id=卡」中数量最多的一张
///
/// 对应 `([子丑寅卯辰巳午未申酉戌亥][鼠牛虎兔龙蛇马羊猴鸡狗猪])\s+(\d+).*?id=(\d+)`
fn 福卡项(html: &str) -> Vec<(u32, &str)> {
    const 地支: [char; 12] = [
        '子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥',
    ];
    const 生肖: [char; 12] = [
        '鼠', '牛', '虎', '兔', '龙', '蛇', '马', '羊', '猴', '鸡', '狗', '猪',
    ];

    let mut out = Vec::new();
    let mut rest = html;
    while let Some((pos, first)) = rest.char_indices().find(|(_, c)| 地支.contains(c)) {
        let tail = &rest[pos..];
        let mut chars = tail.chars();
        let _ = chars.next();
        let Some(second) = chars.next() else {
            break;
        };
        if !生肖.contains(&second) {
            rest = &tail[first.len_utf8()..];
            continue;
        }

        let after_pair = &tail[first.len_utf8() + second.len_utf8()..];
        let after_space = after_pair.trim_start_matches(char::is_whitespace);
        if after_space.len() == after_pair.len() {
            rest = after_pair;
            continue;
        }

        let number = leading_number(after_space);
        if number.is_empty() {
            rest = after_space;
            continue;
        }
        let after_number = &after_space[number.len()..];
        let Some((_, after_id)) = after_number.split_once("id=") else {
            rest = after_number;
            continue;
        };
        let card_id = leading_number(after_id);
        if card_id.is_empty() {
            rest = after_id;
            continue;
        }
        let Ok(number) = number.parse::<u32>() else {
            rest = after_id;
            continue;
        };
        out.push((number, card_id));
        rest = &after_id[card_id.len()..];
    }
    out
}

/// 取「id=编号…<br />内容<br />」中的 (编号, 内容)
fn 抽奖项(html: &str) -> Vec<(&str, &str)> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some(pos) = rest.find("id=") {
        let after = &rest[pos + "id=".len()..];
        let id = leading_number(after);
        if id.is_empty() {
            rest = after;
            continue;
        }
        let after_id = &after[id.len()..];
        let Some((_, after_br)) = after_id.split_once("<br />") else {
            rest = after_id;
            continue;
        };
        let Some((data, after_end)) = after_br.split_once("<br />") else {
            rest = after_br;
            continue;
        };
        out.push((id, data));
        rest = after_end;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_月日() {
        assert_eq!(月日("10月15日"), Some((10, 15)));
        assert_eq!(月日("5月1日 结束"), Some((5, 1)));
        assert_eq!(月日("10日"), None);
        assert_eq!(月日("月10日"), None);
    }

    #[test]
    fn test_至月日() {
        assert_eq!(至月日("合卡时间：1月1日至2月3日"), Some((2, 3)));
        assert_eq!(至月日("没有日期"), None);
    }

    #[test]
    fn test_合卡日期与兑奖日期() {
        assert_eq!(合卡日期("合卡时间：01月01日至02月03日"), Some((2, 3)));
        assert_eq!(兑奖日期("兑奖时间：02月04日"), Some((2, 4)));
        assert_eq!(兑奖日期("没有兑奖时间"), None);
    }

    #[test]
    fn test_赠卡项() {
        let html = "送您福卡*鼠卡 oppuin=123 id=456 送您牛卡*牛卡 oppuin=789 id=1011";
        assert_eq!(赠卡项(html), vec![("123", "456"), ("789", "1011")]);
    }

    #[test]
    fn test_福卡项() {
        let html = "子鼠 3<br />id=11 丑牛 1 id=12 寅虎2 id=13";
        assert_eq!(福卡项(html), vec![(3, "11"), (1, "12")]);
    }

    #[test]
    fn test_抽奖项() {
        let html = "id=4<br />5<br />id=7<br />2 3<br />";
        assert_eq!(抽奖项(html), vec![("4", "5"), ("7", "2 3")]);
    }
}

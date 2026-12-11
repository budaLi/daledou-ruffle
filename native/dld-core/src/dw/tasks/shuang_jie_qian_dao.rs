//! 双节签到
//!
//! 领取签到奖励，并在活动最后一天补签

use jiff::ZonedDateTime;

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "双节签到";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=144&op=1").await else {
        return;
    };
    log_first_line(d, TASK, &html);

    let Some((month, day)) = 结束月日(&html) else {
        d.log(TASK, "获取结束日期失败");
        return;
    };
    let today = ZonedDateTime::now().date();
    let Some((year, last_month, last_day)) = 前一天(today.year(), month, day) else {
        d.log(TASK, "获取结束日期失败");
        return;
    };
    if today.year() == year && today.month() as u8 == last_month && today.day() as u8 == last_day {
        let Some(html) = get(d, TASK, "cmd=newAct&subtype=144&op=3").await else {
            return;
        };
        log_first_line(d, TASK, &html);
    }
}

/// 取「至X月」中的月份与「至X月Y日」中的日期
fn 结束月日(html: &str) -> Option<(u8, u8)> {
    Some((至月(html)?, 至月日(html)?))
}

/// 对应 `findall(r"至(\d+)月")[0]`
fn 至月(html: &str) -> Option<u8> {
    let mut rest = html;
    while let Some(pos) = rest.find('至') {
        let after = &rest[pos + '至'.len_utf8()..];
        if let Some((month, tail)) = 取数字(after)
            && tail.starts_with('月')
        {
            return Some(month);
        }
        rest = after;
    }
    None
}

/// 对应 `findall(r"至\d+月(\d+)日")[0]`
fn 至月日(html: &str) -> Option<u8> {
    let mut rest = html;
    while let Some(pos) = rest.find('至') {
        let after = &rest[pos + '至'.len_utf8()..];
        if let Some((_, day)) = 解析月日(after) {
            return Some(day);
        }
        rest = after;
    }
    None
}

fn 解析月日(text: &str) -> Option<(u8, u8)> {
    let (month, rest) = 取数字(text)?;
    let rest = rest.strip_prefix('月')?;
    let (day, rest) = 取数字(rest)?;
    rest.strip_prefix('日')?;
    Some((month, day))
}

fn 取数字(text: &str) -> Option<(u8, &str)> {
    let used = text.bytes().take_while(u8::is_ascii_digit).count();
    if used == 0 {
        return None;
    }
    Some((text[..used].parse().ok()?, &text[used..]))
}

/// 计算前一天，日期非法时返回 `None`
fn 前一天(year: i16, month: u8, day: u8) -> Option<(i16, u8, u8)> {
    if !(1..=12).contains(&month) || !(1..=月份天数(year, month)).contains(&day) {
        return None;
    }
    if day > 1 {
        return Some((year, month, day - 1));
    }
    if month > 1 {
        let prev = month - 1;
        return Some((year, prev, 月份天数(year, prev)));
    }
    Some((year - 1, 12, 31))
}

/// 某年某月的天数
fn 月份天数(year: i16, month: u8) -> u8 {
    match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 => 29,
        2 => 28,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::{前一天, 结束月日, 至月, 至月日};

    #[test]
    fn test_结束月日() {
        assert_eq!(结束月日("活动时间：至10月15日"), Some((10, 15)));
        assert_eq!(结束月日("活动时间：至今"), None);
    }

    // 月份与日期分开匹配，日期需要完整的「至X月Y日」
    #[test]
    fn test_至月与至月日() {
        assert_eq!(至月("开始至9月 结束至10月15日"), Some(9));
        assert_eq!(至月日("开始至9月 结束至10月15日"), Some(15));
        assert_eq!(至月日("只有至9月"), None);
        assert_eq!(结束月日("只有至9月"), None);
    }

    #[test]
    fn test_前一天() {
        assert_eq!(前一天(2026, 10, 15), Some((2026, 10, 14)));
        assert_eq!(前一天(2026, 3, 1), Some((2026, 2, 28)));
        assert_eq!(前一天(2024, 3, 1), Some((2024, 2, 29)));
        assert_eq!(前一天(2026, 1, 1), Some((2025, 12, 31)));
        assert_eq!(前一天(2026, 13, 1), None);
    }
}

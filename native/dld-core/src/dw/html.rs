//! 文字版 HTML 提取辅助
//!
//! 文字版接口返回 GBK 解码后的 HTML，玩法数据以固定文案和内联链接的形式出现
//! 这里提供不依赖正则的轻量提取函数，找不到时返回 `None` 或空列表

/// 取 `start` 之后、`end` 之前的第一段内容
///
/// 对应 `find(r"start(.*?)end")`
pub fn between<'a>(html: &'a str, start: &str, end: &str) -> Option<&'a str> {
    let rest = html.split_once(start)?.1;
    Some(rest.split_once(end)?.0)
}

/// 取所有 `start` 之后、`end` 之前的内容
///
/// 对应 `findall(r"start(.*?)end")`
pub fn all_between<'a>(html: &'a str, start: &str, end: &str) -> Vec<&'a str> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, tail)) = rest.split_once(start) {
        let Some((middle, after)) = tail.split_once(end) else {
            break;
        };
        out.push(middle);
        rest = after;
    }
    out
}

/// 取 `prefix` 之后紧随的连续数字
///
/// 对应 `find(r"prefix(\d+)")`
pub fn number_after<'a>(html: &'a str, prefix: &str) -> Option<&'a str> {
    let rest = html.split_once(prefix)?.1;
    let digits = leading_number(rest);
    (!digits.is_empty()).then_some(digits)
}

/// 取所有 `prefix` 之后紧随的连续数字
///
/// 对应 `findall(r"prefix(\d+)")`
pub fn numbers_after<'a>(html: &'a str, prefix: &str) -> Vec<&'a str> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, tail)) = rest.split_once(prefix) {
        let digits = leading_number(tail);
        if digits.is_empty() {
            rest = tail;
        } else {
            out.push(digits);
            rest = &tail[digits.len()..];
        }
    }
    out
}

/// 取所有「`prefix` 后紧跟数字、数字后紧跟 `suffix`」中的数字
///
/// 对应 `findall(r"prefix(\d+)suffix")`
pub fn numbers_between<'a>(html: &'a str, prefix: &str, suffix: &str) -> Vec<&'a str> {
    let mut out = Vec::new();
    let mut rest = html;
    while let Some((_, tail)) = rest.split_once(prefix) {
        let digits = leading_number(tail);
        if digits.is_empty() {
            rest = tail;
            continue;
        }
        let Some(after) = tail[digits.len()..].strip_prefix(suffix) else {
            rest = tail;
            continue;
        };
        out.push(digits);
        rest = after;
    }
    out
}

/// 取 `suffix` 之前紧邻的连续数字
///
/// 对应 `find(r"(\d+)suffix")`
pub fn number_before<'a>(html: &'a str, suffix: &str) -> Option<&'a str> {
    let (before, _) = html.split_once(suffix)?;
    let digits = trailing_number(before);
    (!digits.is_empty()).then_some(digits)
}

/// 取字符串开头连续的数字，可能为空
pub fn leading_number(text: &str) -> &str {
    let end = text.bytes().take_while(u8::is_ascii_digit).count();
    &text[..end]
}

/// 取字符串结尾连续的数字，可能为空
pub fn trailing_number(text: &str) -> &str {
    let start = text.bytes().rev().take_while(u8::is_ascii_digit).count();
    &text[text.len() - start..]
}

/// 取字符串中所有连续的数字串
///
/// 对应 `findall(r"\d+")`
pub fn numbers_in(text: &str) -> Vec<&str> {
    let bytes = text.as_bytes();
    let mut out = Vec::new();
    let mut start = None;
    for (i, b) in bytes.iter().enumerate() {
        if b.is_ascii_digit() {
            start.get_or_insert(i);
        } else if let Some(s) = start.take() {
            out.push(&text[s..i]);
        }
    }
    if let Some(s) = start {
        out.push(&text[s..]);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_between() {
        let html = "a<br />b<br />c";
        assert_eq!(between(html, "<br />", "<br />"), Some("b"));
        assert_eq!(between(html, "x", "<br />"), None);
    }

    #[test]
    fn test_all_between() {
        let html = "[1][2][3]";
        assert_eq!(all_between(html, "[", "]"), vec!["1", "2", "3"]);
        assert!(all_between(html, "{", "}").is_empty());
    }

    #[test]
    fn test_number_after() {
        let html = "拥有：12/34 数量：5";
        assert_eq!(number_after(html, "拥有："), Some("12"));
        assert_eq!(number_after(html, "数量："), Some("5"));
        assert_eq!(number_after(html, "缺失："), None);
        assert_eq!(number_after(html, "拥有："), Some("12"));
    }

    #[test]
    fn test_numbers_after() {
        let html = "id=1 x id=22 y id=333";
        assert_eq!(numbers_after(html, "id="), vec!["1", "22", "333"]);
        assert!(numbers_after(html, "none=").is_empty());
    }

    #[test]
    fn test_numbers_between() {
        let html = "至3月 至15日 至x月";
        assert_eq!(numbers_between(html, "至", "月"), vec!["3"]);
        assert_eq!(numbers_between(html, "至", "日"), vec!["15"]);
        assert!(numbers_between(html, "至", "年").is_empty());
    }

    #[test]
    fn test_number_before() {
        let html = "12 （5） 数量 7 个";
        assert_eq!(number_before(html, " （"), Some("12"));
        assert_eq!(number_before(html, " 个"), Some("7"));
        assert_eq!(number_before(html, " 只"), None);
    }

    #[test]
    fn test_numbers_in() {
        assert_eq!(numbers_in("a1b22c"), vec!["1", "22"]);
        assert!(numbers_in("abc").is_empty());
        assert_eq!(numbers_in("007"), vec!["007"]);
    }

    #[test]
    fn test_leading_and_trailing() {
        assert_eq!(leading_number("12ab3"), "12");
        assert_eq!(leading_number("ab"), "");
        assert_eq!(trailing_number("ab12"), "12");
        assert_eq!(trailing_number("ab"), "");
    }
}

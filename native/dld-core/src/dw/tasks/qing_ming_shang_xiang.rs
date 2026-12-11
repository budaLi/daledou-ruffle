//! 清明上香
//!
//! 按页面给出的上香次数逐个上香

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{get, log_first_line};

const TASK: &str = "清明上香";

pub async fn run(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=142").await else {
        return;
    };
    let 上香项 = 上香项(&html);

    for (id, count) in 上香项 {
        for _ in 0..count {
            let cmd = format!("cmd=newAct&subtype=142&op=1&id={id}");
            let Some(html) = get(d, TASK, &cmd).await else {
                return;
            };
            log_first_line(d, TASK, &html);
        }
    }
}

/// 取全部 `id=数字…（次数）` 中的 (id, 次数)
fn 上香项(html: &str) -> Vec<(u32, u32)> {
    let mut items = Vec::new();
    let mut rest = html;
    while let Some(pos) = rest.find("id=") {
        let after_id = &rest[pos + 3..];
        let Some((id, used)) = 取数字(after_id) else {
            rest = after_id;
            continue;
        };
        let tail = &after_id[used..];
        if let Some((count, consumed)) = 上香次数(tail) {
            items.push((id, count));
            rest = &tail[consumed..];
        } else {
            rest = tail;
        }
    }
    items
}

/// 取 `…（次数）` 中的次数与消耗的字节数
fn 上香次数(tail: &str) -> Option<(u32, usize)> {
    let mut rest = tail;
    while let Some(pos) = rest.find('（') {
        let after_open = &rest[pos + '（'.len_utf8()..];
        if let Some((count, used)) = 取数字(after_open)
            && after_open[used..].starts_with('）')
        {
            let consumed = pos + '（'.len_utf8() + used + '）'.len_utf8();
            return Some((count, consumed));
        }
        rest = after_open;
    }
    None
}

/// 取开头的连续数字与消耗的字节数
fn 取数字(text: &str) -> Option<(u32, usize)> {
    let used = text.bytes().take_while(u8::is_ascii_digit).count();
    if used == 0 {
        return None;
    }
    let value = text[..used].parse().ok()?;
    Some((value, used))
}

#[cfg(test)]
mod tests {
    use super::上香项;

    #[test]
    fn test_上香项() {
        let html = "id=12 前往（3）<br />id=7 前往（1）";
        assert_eq!(上香项(html), vec![(12, 3), (7, 1)]);
    }

    #[test]
    fn test_上香项_忽略无效项() {
        let html = "id=abc（3） id=5 前往（2）";
        assert_eq!(上香项(html), vec![(5, 2)]);
    }
}

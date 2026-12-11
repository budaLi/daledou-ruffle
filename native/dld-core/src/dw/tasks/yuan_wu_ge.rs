//! 元武阁
//!
//! 文字版 `cmd=career`（职业武阶系统）。只做两件事：
//!
//! 1. 物品兑换：跟随文案含「兑换」的链接
//! 2. 开盒：跟随文案含「开启」「开盒」「宝箱」的链接
//!
//! 不做武阶提升、强化、修炼等任何消耗材料改变养成结果的操作。
//! 页面里只有本系统（`cmd=career` / `cmd=job…`）的链接才会被跟随，
//! 且每条链接只请求一次，单次运行最多 [`MAX_ACTIONS`] 条，
//! 避免误点首页上其它玩法的入口。

use std::collections::BTreeSet;

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::{first_line, get};
use crate::dw::text_index::html_to_text;

const TASK: &str = "元武阁";

/// 文字版青武阁入口
const PAGE: &str = "cmd=career";

/// 单次运行最多跟随的链接数量
const MAX_ACTIONS: usize = 20;

/// 允许跟随的链接文案关键字
const ALLOWED: [&str; 4] = ["兑换", "开启", "开盒", "宝箱"];

/// 禁止跟随的链接文案关键字（强化/养成类）
const BLOCKED: [&str; 7] = ["强化", "升级", "提升", "进阶", "修炼", "融合", "打造"];

pub async fn run(d: &DaLeDou) {
    let Some(page) = get(d, TASK, PAGE).await else {
        return;
    };

    let mut seen = BTreeSet::new();
    let actions: Vec<(String, String)> = 链接项(&page)
        .into_iter()
        .filter(|(cmd, text)| 是本系统(cmd) && 可执行(text))
        .filter(|(cmd, _)| seen.insert(cmd.clone()))
        .take(MAX_ACTIONS)
        .collect();

    if actions.is_empty() {
        d.log(TASK, "没有可兑换或可开的盒子");
        return;
    }

    d.log(TASK, &format!("待处理 {} 项", actions.len()));
    for (cmd, text) in actions {
        let Some(result) = get(d, TASK, &cmd).await else {
            return;
        };
        d.log(TASK, &format!("{text} -> {}", first_line(&result)));
    }
}

/// 链接是否指向元武阁系统本身
fn 是本系统(cmd: &str) -> bool {
    cmd.contains("cmd=career") || cmd.contains("cmd=job")
}

/// 链接文案是否属于允许的操作
fn 可执行(text: &str) -> bool {
    ALLOWED.iter().any(|key| text.contains(key)) && !BLOCKED.iter().any(|key| text.contains(key))
}

/// 提取页面里的（链接命令，链接文案）
///
/// 链接命令去掉域名与前导 `?`，只保留查询串；`&amp;` 还原为 `&`。
/// 没有 `cmd=` 或不是 `?...` 形式的链接丢弃
fn 链接项(html: &str) -> Vec<(String, String)> {
    let lower = html.to_ascii_lowercase();
    let mut items = Vec::new();
    let mut pos = 0usize;

    while let Some(rel) = lower[pos..].find("<a") {
        let start = pos + rel;
        let after = start + 2;

        // `<a>` 或 `<a href=...>`；排除 `<abbr>` 等其它以 a 开头的标签
        let follows_ok = lower[after..]
            .chars()
            .next()
            .is_some_and(|c| c == '>' || c.is_ascii_whitespace());
        if !follows_ok {
            pos = after;
            continue;
        }

        let Some(open_rel) = lower[after..].find('>') else {
            break;
        };
        let tag_end = after + open_rel;
        let content_start = tag_end + 1;
        let Some(close_rel) = lower[content_start..].find("</a>") else {
            break;
        };
        let content_end = content_start + close_rel;

        if let Some(href) = 属性值(&html[after..tag_end], "href")
            && let Some(cmd) = 链接命令(href)
        {
            items.push((cmd, html_to_text(&html[content_start..content_end])));
        }

        pos = content_end + 4;
    }

    items
}

/// 取标签内指定属性的值（只处理带引号的写法）
fn 属性值<'a>(tag: &'a str, name: &str) -> Option<&'a str> {
    let lower = tag.to_ascii_lowercase();
    let key = format!("{name}=");
    let i = lower.find(&key)?;
    let rest = tag[i + key.len()..].trim_start();
    let quote = rest.chars().next().filter(|c| *c == '"' || *c == '\'')?;
    let rest = &rest[1..];
    let end = rest.find(quote)?;
    Some(&rest[..end])
}

/// 把 href 转成可以直接交给 `get_text` 的查询串
fn 链接命令(href: &str) -> Option<String> {
    let href = href.replace("&amp;", "&");
    let (_, query) = href.split_once('?')?;
    if !query.contains("cmd=") {
        return None;
    }
    Some(query.to_string())
}

#[cfg(test)]
mod tests {
    use super::{可执行, 是本系统, 链接命令, 链接项};

    // 相对、绝对链接都还原成查询串
    #[test]
    fn test_链接命令() {
        assert_eq!(
            链接命令("?cmd=career&sub=1").as_deref(),
            Some("cmd=career&sub=1")
        );
        assert_eq!(
            链接命令("//dld.qzapp.z.qq.com/qpet/cgi-bin/phonepk?cmd=career&amp;sub=2").as_deref(),
            Some("cmd=career&sub=2")
        );
        assert_eq!(链接命令("javascript:void(0)"), None);
        assert_eq!(链接命令("?sub=1"), None);
    }

    // 只跟随本系统、且文案属于兑换/开盒的链接
    #[test]
    fn test_链接项过滤() {
        let html = r#"<a href="?cmd=career&sub=1">兑换礼包</a>
<a href="?cmd=career&sub=2">武阶强化</a>
<a href="?cmd=job_system&boxopen=1&boxId=3">开启宝箱</a>
<a href="?cmd=career&sub=3">武阶提升</a>
<a href="?cmd=dragonphoenix">龙凰之境兑换</a>"#;

        let items: Vec<_> = 链接项(html)
            .into_iter()
            .filter(|(cmd, text)| 是本系统(cmd) && 可执行(text))
            .map(|(_, text)| text)
            .collect();

        assert_eq!(items, vec!["兑换礼包", "开启宝箱"]);
    }

    // 属性值支持单/双引号，忽略大小写
    #[test]
    fn test_属性值大写属性() {
        let html = r#"<A HREF='?cmd=career&sub=9'>领取</A>"#;
        let items = 链接项(html);
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].0, "cmd=career&sub=9");
    }
}

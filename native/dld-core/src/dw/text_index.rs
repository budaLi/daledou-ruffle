//! 文字版首页索引
//!
//! 文字版首页（`cmd=index&style=1`）会为当前开放的每个玩法输出一个入口链接，
//! 未开放或已下线的玩法不会出现。据此判断活动是否开放，避免盲目请求已关闭的接口

use std::collections::BTreeSet;

use anyhow::{Result, bail};

use crate::dw::daledou::DaLeDou;

/// 文字版首页命令
pub const INDEX_CMD: &str = "cmd=index&style=1";
/// 首页哨兵文案：缺失说明返回的不是正常首页（繁忙、维护或登录失效）
const INDEX_SENTINEL: &str = "邪神秘宝";

/// 文字版首页入口集合
#[derive(Debug, Clone, Default)]
pub struct TextIndex {
    links: BTreeSet<String>,
}

impl TextIndex {
    /// 从首页 HTML 构建入口集合（自动去重）
    pub fn from_html(html: &str) -> Self {
        Self {
            links: extract_anchor_texts(html).into_iter().collect(),
        }
    }

    /// 指定入口当前是否开放
    pub fn is_open(&self, name: &str) -> bool {
        self.links.contains(name)
    }

    /// 开放入口数量
    pub fn len(&self) -> usize {
        self.links.len()
    }

    /// 是否没有任何入口
    pub fn is_empty(&self) -> bool {
        self.links.is_empty()
    }

    /// 遍历所有开放入口（按字典序）
    pub fn names(&self) -> impl Iterator<Item = &str> {
        self.links.iter().map(String::as_str)
    }
}

/// 拉取文字版首页并校验
pub async fn fetch(d: &DaLeDou) -> Result<TextIndex> {
    let html = d.get_text(INDEX_CMD).await?;
    if !html.contains(INDEX_SENTINEL) {
        bail!("文字版首页校验失败（未发现「{INDEX_SENTINEL}」），可能繁忙或维护");
    }
    Ok(TextIndex::from_html(&html))
}

/// 提取所有 `<a>` 标签的可见文本
///
/// 只保留纯文本内容，忽略标签和多余空白，空链接丢弃
fn extract_anchor_texts(html: &str) -> Vec<String> {
    // ASCII 小写副本与原串字节长度一致，可安全复用下标
    let lower = html.to_ascii_lowercase();
    let mut texts = Vec::new();
    let mut pos = 0usize;

    while let Some(rel) = lower[pos..].find("<a") {
        let start = pos + rel;
        let after = start + 2;

        // `<a>` 或 `<a href=...>`；排除 `<abbr>` 等以 a 开头的其它标签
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
        let content_start = after + open_rel + 1;
        let Some(close_rel) = lower[content_start..].find("</a>") else {
            break;
        };
        let content_end = content_start + close_rel;

        let text = html_to_text(&html[content_start..content_end]);
        if !text.is_empty() {
            texts.push(text);
        }
        pos = content_end + 4;
    }

    texts
}

/// 把 HTML 片段转成单行纯文本（去标签、解实体、压缩空白）
pub fn html_to_text(fragment: &str) -> String {
    let mut out = String::with_capacity(fragment.len());
    let mut in_tag = false;

    for c in fragment.chars() {
        match c {
            '<' => in_tag = true,
            '>' => in_tag = false,
            _ if !in_tag => out.push(c),
            _ => {}
        }
    }

    let decoded = decode_entities(out.trim());
    decoded.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// 解码常见 HTML 实体（未知实体原样保留）
fn decode_entities(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;

    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        let tail = &rest[i..];

        // 实体最长 `&nbsp;`，超过 10 字节按普通字符处理
        let matched = tail.find(';').filter(|semi| *semi <= 10).and_then(|semi| {
            let ch = match &tail[1..semi] {
                "amp" => '&',
                "lt" => '<',
                "gt" => '>',
                "quot" => '"',
                "apos" => '\'',
                "nbsp" => ' ',
                _ => return None,
            };
            Some((ch, semi))
        });

        match matched {
            Some((ch, semi)) => {
                out.push(ch);
                rest = &tail[semi + 1..];
            }
            None => {
                out.push('&');
                rest = &tail[1..];
            }
        }
    }

    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    use super::{TextIndex, extract_anchor_texts, html_to_text};

    // 普通文字链接按出现顺序提取
    #[test]
    fn test_extract_simple_anchors() {
        let html = r#"<a href="x">每日奖励</a><a href='y'>邪神秘宝</a>"#;
        assert_eq!(extract_anchor_texts(html), vec!["每日奖励", "邪神秘宝"]);
    }

    // 链接内嵌标签时只保留文字
    #[test]
    fn test_extract_nested_tags() {
        let html = r#"<a href="x"><span class="t">每日奖励</span></a>"#;
        assert_eq!(extract_anchor_texts(html), vec!["每日奖励"]);
    }

    // 空白与 &nbsp; 压缩为单个空格，首尾空白去掉
    #[test]
    fn test_extract_trims_whitespace_and_entities() {
        let html = "<a href=\"x\">\n 每日&nbsp;奖励 \t</a>";
        assert_eq!(extract_anchor_texts(html), vec!["每日 奖励"]);
    }

    // 其它以 a 开头的标签不应误判为链接
    #[test]
    fn test_extract_ignores_other_a_tags() {
        let html = r#"<abbr>提示</abbr><a href="x">任务</a><area>"#;
        assert_eq!(extract_anchor_texts(html), vec!["任务"]);
    }

    // 空链接和纯图片链接丢弃
    #[test]
    fn test_extract_skips_empty_anchors() {
        let html = r#"<a href="x"></a><a href="y"><img src="z"></a><a href="w">有</a>"#;
        assert_eq!(extract_anchor_texts(html), vec!["有"]);
    }

    // 大写标签同样识别
    #[test]
    fn test_extract_case_insensitive() {
        let html = r#"<A HREF="x">祈福</A>"#;
        assert_eq!(extract_anchor_texts(html), vec!["祈福"]);
    }

    // 未闭合链接不 panic，已提取部分保留
    #[test]
    fn test_extract_unclosed_anchor() {
        let html = r#"<a href="x">先</a><a href="y">后"#;
        assert_eq!(extract_anchor_texts(html), vec!["先"]);
    }

    // html_to_text 解常见实体
    #[test]
    fn test_html_to_text_entities() {
        assert_eq!(
            html_to_text("a&amp;b&lt;c&gt;d&quot;e&apos;f"),
            "a&b<c>d\"e'f"
        );
    }

    // 未知实体原样保留
    #[test]
    fn test_html_to_text_unknown_entity() {
        assert_eq!(html_to_text("&copy; 2026"), "&copy; 2026");
    }

    // 入口集合去重并支持开放判断
    #[test]
    fn test_text_index_dedup_and_is_open() {
        let html = r#"<a href="x">任务</a><a href="y">任务</a><a href="z">邪神秘宝</a>"#;
        let index = TextIndex::from_html(html);
        assert_eq!(index.len(), 2);
        assert!(index.is_open("任务"));
        assert!(index.is_open("邪神秘宝"));
        assert!(!index.is_open("星盘"));
    }
}

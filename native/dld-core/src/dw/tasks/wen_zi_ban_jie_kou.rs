//! 文字版接口
//!
//! 拉取文字版首页，列出当前开放的玩法入口，并与已实现的自动化任务逐一对照，
//! 输出尚未覆盖的入口清单，作为后续补齐接口的依据

use std::collections::BTreeSet;

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::Task;
use crate::dw::text_index::{self, TextIndex};

const TASK: &str = "文字版接口";
/// 日志最多列出的入口数量
const MAX_REPORT: usize = 20;

/// 首页入口文案与任务名不一致时的对应关系
const LINK_ALIASES: &[(&str, &str)] = &[
    ("le_dou", "好友"),
    ("dian_feng_zhi_zhan", "巅峰之战进行中"),
    ("wu_yi_li_bao", "5.1礼包"),
];

/// 已实现但没有独立任务条目的首页入口
const EXTRA_LINK_NAMES: &[&str] = &["帮友"];

pub async fn run(d: &DaLeDou) {
    let index = match text_index::fetch(d).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("首页索引获取失败：{e}"));
            return;
        }
    };

    d.log(TASK, &format!("首页共开放 {} 个入口", index.len()));

    let covered = implemented_links();
    let open_covered = index.names().filter(|n| covered.contains(*n)).count();
    d.log(TASK, &format!("已覆盖 {open_covered} 个入口"));

    let missing = uncovered(&index);
    if missing.is_empty() {
        d.log(TASK, "所有开放入口均已实现");
        return;
    }

    d.log(TASK, &format!("未实现 {} 个入口", missing.len()));
    let shown = missing
        .iter()
        .take(MAX_REPORT)
        .copied()
        .collect::<Vec<_>>()
        .join("、");
    d.log(TASK, &format!("未实现入口：{shown}"));
}

/// 已实现任务及其首页入口名称集合
fn implemented_links() -> BTreeSet<&'static str> {
    let mut set: BTreeSet<&'static str> = Task::all().iter().map(Task::name).collect();

    for (id, link) in LINK_ALIASES {
        if Task::all().iter().any(|task| task.id() == *id) {
            set.insert(*link);
        }
    }

    set.extend(EXTRA_LINK_NAMES);
    set
}

/// 首页中尚未实现的入口
fn uncovered(index: &TextIndex) -> Vec<&str> {
    let covered = implemented_links();
    index
        .names()
        .filter(|name| !covered.contains(*name))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::{LINK_ALIASES, uncovered};
    use crate::dw::tasks::Task;
    use crate::dw::text_index::TextIndex;

    // 别名指向的任务必须真实存在
    #[test]
    fn test_alias_ids_exist() {
        for (id, _) in LINK_ALIASES {
            assert!(
                Task::all().iter().any(|task| task.id() == *id),
                "别名的任务 {id} 不存在"
            );
        }
    }

    // 已实现入口不计入未实现清单
    #[test]
    fn test_uncovered_skips_implemented() {
        let index = TextIndex::from_html(
            r#"<a href="a">每日奖励</a><a href="b">好友</a><a href="c">帮友</a><a href="d">巅峰之战进行中</a>"#,
        );
        assert!(uncovered(&index).is_empty());
    }

    // 未实现入口按字典序返回，已实现的星盘/镶嵌不再列入
    #[test]
    fn test_uncovered_lists_missing_entries() {
        let index = TextIndex::from_html(
            r#"<a href="a">星盘</a><a href="b">每日奖励</a><a href="c">藏经阁</a><a href="d">镶嵌</a><a href="e">聚宝盆</a>"#,
        );
        assert_eq!(uncovered(&index), vec!["聚宝盆", "藏经阁"]);
    }
}

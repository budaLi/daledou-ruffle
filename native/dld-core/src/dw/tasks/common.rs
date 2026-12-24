//! 文字版任务公共流程
//!
//! 文字版活动大多按「请求 → 从固定文案提取 → 记录日志」的模式实现，
//! 节日福利还需共用反向历练与斗神塔两个流程，统一收敛在这里

use std::time::Duration;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{between, leading_number};

/// 只堆材料策略
///
/// 为 `true` 时停用一切会消耗材料或改变养成结果的强化类操作
/// （融合、合成、分解、打造、温养、心法修炼等），
/// 只保留领取、兑换、开盒这类纯获取行为。
/// 需要恢复这些玩法时把它改回 `false` 即可。
///
/// 例外：经脉传功是活跃度任务「传功12次」的刚需，不再受此开关停用
/// （见 jing_mai 任务，单次最多传功 12 次）。
pub const MATERIALS_ONLY: bool = true;

/// 文字版活动关闭页的常见文案
const CLOSED_MARKERS: [&str; 3] = ["不在活动时间", "活动已结束", "系统繁忙"];

/// 页面是否为活动关闭提示页（如「不在活动时间」「很抱歉，系统繁忙」）
pub fn is_closed_page(html: &str) -> bool {
    CLOSED_MARKERS.iter().any(|marker| html.contains(marker))
}

/// 发起文字版请求；失败或活动关闭时记录日志并返回 `None`
pub async fn get(d: &DaLeDou, task: &str, cmd: &str) -> Option<String> {
    match d.get_text(cmd).await {
        Ok(html) if is_closed_page(&html) => {
            d.log(task, "活动未开放");
            None
        }
        Ok(html) => Some(html),
        Err(e) => {
            d.log(task, &format!("{e}"));
            None
        }
    }
}

/// 页面未返回可解析内容时的统一兜底文案
pub const NO_CONTENT: &str = "未找到相关内容";

/// 取 `<br />` 与下一个 `<` 之间的第一行内容，找不到时返回兜底文案
pub fn first_line(html: &str) -> &str {
    between(html, "<br />", "<").unwrap_or(NO_CONTENT)
}

/// 记录第一行内容
pub fn log_first_line(d: &DaLeDou, task: &str, html: &str) {
    d.log(task, first_line(html));
}

/// 记录 `start` 与 `end` 之间的内容，找不到时记录兜底文案
pub fn log_between(d: &DaLeDou, task: &str, html: &str, start: &str, end: &str) {
    d.log(task, between(html, start, end).unwrap_or(NO_CONTENT));
}

/// 取 `prefix` 后数字、`<br />` 与下一个 `<br />` 之间的内容
///
/// 对应 `find(r"prefix\d+<br />(.*?)<br />")`
pub fn after_number_line<'a>(html: &'a str, prefix: &str) -> Option<&'a str> {
    let rest = html.split_once(prefix)?.1;
    let digits = leading_number(rest);
    let rest = rest[digits.len()..].strip_prefix("<br />")?;
    rest.split_once("<br />").map(|(value, _)| value)
}

/// 历练高等级到低等级场景每关最后两个 BOSS 的 ID
pub fn boss_ids() -> impl Iterator<Item = u32> {
    (0..20u32).flat_map(|i| {
        let id = 6394 - 20 * i;
        [id, id - 1]
    })
}

/// 过滤出已解锁的 BOSS：编号大于当前历练进度的一律不试
pub fn reachable_boss_ids(max_id: u32) -> Vec<u32> {
    boss_ids().filter(|id| *id <= max_id).collect()
}

/// 查询历练已解锁的最高 BOSS 编号（`cur_npc_id`）；查询失败返回 `None`
async fn max_unlocked_boss(d: &DaLeDou) -> Option<u32> {
    let json: serde_json::Value = d.get("cmd=mappush&type=0").await.ok()?;
    parse_cur_npc_id(&json)
}

/// 从历练进度响应中取出 `cur_npc_id`
fn parse_cur_npc_id(json: &serde_json::Value) -> Option<u32> {
    if json.get("result").and_then(|v| v.as_str()) != Some("0") {
        return None;
    }
    let value = json.get("cur_npc_id")?;
    value
        .as_str()
        .and_then(|v| v.parse().ok())
        .or_else(|| value.as_u64().and_then(|v| u32::try_from(v).ok()))
}

/// 乐斗达人等级对应的斗神塔冷却时间
pub fn doushenta_cd(level: Option<&str>) -> u64 {
    match level.and_then(|v| v.parse().ok()) {
        Some(1) => 7,
        Some(2) => 6,
        Some(3) => 5,
        Some(4) => 4,
        Some(5) => 3,
        Some(6) => 2,
        Some(7..=10) => 1,
        _ => 10,
    }
}

/// 查询乐斗达人等级并换算斗神塔冷却时间
pub async fn fetch_doushenta_cd(d: &DaLeDou, task: &str) -> u64 {
    let Some(html) = get(d, task, "cmd=ledouvip").await else {
        return 10;
    };
    let level = html
        .split_once("当前级别：")
        .map(|(_, rest)| leading_number(rest))
        .filter(|v| !v.is_empty());
    doushenta_cd(level)
}

/// 斗神塔自动挑战，直到失败或次数用完
pub async fn dou_shen_ta(d: &DaLeDou, task: &str, count: u32) {
    if count == 0 {
        d.log(task, &format!("斗神塔 -> 你设置自动挑战次数为{count}"));
        return;
    }

    let second = fetch_doushenta_cd(d, task).await;
    for _ in 0..count {
        let Some(html) = get(d, task, "cmd=towerfight&type=11").await else {
            return;
        };
        d.log(task, &format!("斗神塔 -> {}", first_line(&html)));

        if !html.contains("结束挑战") {
            break;
        }

        tokio::time::sleep(Duration::from_secs(second)).await;
        let Some(html) = get(d, task, "cmd=towerfight&type=7").await else {
            return;
        };
        d.log(task, &format!("斗神塔 -> {}", first_line(&html)));
    }
}

/// 反向历练：自动使用活力药水后按场景逐个挑战 BOSS
///
/// 先查询历练进度，只挑战已解锁的 BOSS。低等级账号尚未解锁任何场景时
/// 只记一行日志，不再逐个尝试 40 个 BOSS。进度查询失败时退回逐个尝试。
pub async fn fan_xiang_li_lian(d: &DaLeDou, task: &str, enabled: bool) {
    if !enabled {
        return;
    }

    let Some(html) = get(d, task, "cmd=view&type=6").await else {
        return;
    };
    if html.contains("开启自动使用活力药水") && get(d, task, "cmd=set&type=11").await.is_some()
    {
        d.log(task, "历练 -> 开启自动使用活力药水");
    }

    let max_id = max_unlocked_boss(d).await.unwrap_or(u32::MAX);
    let ids = reachable_boss_ids(max_id);
    if ids.is_empty() {
        d.log(task, "历练 -> 尚未解锁历练场景，跳过反向历练");
        return;
    }

    for id in ids {
        for _ in 0..3 {
            let cmd = format!("cmd=mappush&subtype=3&mapid=6&npcid={id}&pageid=2");
            let Some(html) = get(d, task, &cmd).await else {
                return;
            };

            if html.contains("您还没有打到该历练场景") {
                let text = between(&html, "介绍</a><br />", "<br />").unwrap_or(NO_CONTENT);
                d.log(task, &format!("历练 -> {text}"));
                break;
            }

            let text = after_number_line(&html, "阅历值：").unwrap_or(NO_CONTENT);
            d.log(task, &format!("历练 -> {text}"));

            if html.contains("活力不足") || html.contains("活力药水使用次数已达到每日上限")
            {
                return;
            }
            if !html.contains("BOSS") {
                break;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // 取第一行，找不到时返回兜底文案
    #[test]
    fn test_first_line() {
        assert_eq!(first_line("<p>x</p><br />内容<br />后面"), "内容");
        assert_eq!(first_line("没有换行"), NO_CONTENT);
    }

    // 指定文案之间的内容
    #[test]
    fn test_log_between_bounds() {
        let html = "【恭喜】得到奖励<br />";
        assert_eq!(between(html, "】<br />", "<br />"), None);
        assert_eq!(
            after_number_line("阅历值：12<br />升到3级<br />", "阅历值："),
            Some("升到3级")
        );
        assert_eq!(
            after_number_line("阅历值：12<br />升到3级", "阅历值："),
            None
        );
    }

    // 历练 BOSS 共 40 个，从 6394 递减到 6013
    #[test]
    fn test_boss_ids() {
        let ids: Vec<u32> = boss_ids().collect();
        assert_eq!(ids.len(), 40);
        assert_eq!(ids[0], 6394);
        assert_eq!(ids[1], 6393);
        assert_eq!(ids[38], 6014);
        assert_eq!(ids[39], 6013);
    }

    // 只挑战已解锁的 BOSS
    #[test]
    fn test_reachable_boss_ids() {
        // 全部通关或查询失败时保留全部 40 个
        assert_eq!(reachable_boss_ids(u32::MAX).len(), 40);
        assert_eq!(reachable_boss_ids(6394).len(), 40);
        // 最高进度 6393 时排除 6394
        let ids = reachable_boss_ids(6393);
        assert_eq!(ids.len(), 39);
        assert_eq!(ids[0], 6393);
        // 第一关场景的两个 BOSS
        assert_eq!(reachable_boss_ids(6014), vec![6014, 6013]);
        // 尚未打到任何场景
        assert!(reachable_boss_ids(6012).is_empty());
        assert!(reachable_boss_ids(1005).is_empty());
    }

    // 解析历练进度响应中的 cur_npc_id
    #[test]
    fn test_parse_cur_npc_id() {
        let json: serde_json::Value = serde_json::from_str(
            r#"{"result":"0","msg":"","cur_npc_id":"6394","next_npc_id":"0"}"#,
        )
        .unwrap();
        assert_eq!(parse_cur_npc_id(&json), Some(6394));

        // 空字符串（全新账号）解析为 None，退回逐个尝试
        let json: serde_json::Value =
            serde_json::from_str(r#"{"result":"0","cur_npc_id":""}"#).unwrap();
        assert_eq!(parse_cur_npc_id(&json), None);

        // result 非 0 时不采信
        let json: serde_json::Value =
            serde_json::from_str(r#"{"result":"-1","cur_npc_id":"6394"}"#).unwrap();
        assert_eq!(parse_cur_npc_id(&json), None);

        // 数字类型同样兼容
        let json: serde_json::Value =
            serde_json::from_str(r#"{"result":"0","cur_npc_id":6014}"#).unwrap();
        assert_eq!(parse_cur_npc_id(&json), Some(6014));
    }

    // 达人等级映射冷却时间
    #[test]
    fn test_doushenta_cd() {
        assert_eq!(doushenta_cd(Some("1")), 7);
        assert_eq!(doushenta_cd(Some("6")), 2);
        assert_eq!(doushenta_cd(Some("10")), 1);
        assert_eq!(doushenta_cd(Some("11")), 10);
        assert_eq!(doushenta_cd(None), 10);
        assert_eq!(doushenta_cd(Some("x")), 10);
    }
}

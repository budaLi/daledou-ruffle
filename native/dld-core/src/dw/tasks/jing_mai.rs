//! 经脉传功
//!
//! 活跃度任务「传功12次」的自动化入口：单次运行最多传功 12 次
//! （`DAILY_CHUAN_GONG`），做满即停，避免多耗传功符。本任务是
//! 「只堆材料」`MATERIALS_ONLY` 的例外——传功是活跃度刚需，故不受其停用。
//!
//! 传功得到的内力先进入「待拾取」列表（文字版 `sub=1` 页面里
//! `sub=4&intf_id=&cult=&idx=` 的链接）。拾取后进入丹田，丹田凑满
//! 4 个再合成时，合成只保留其中等级/修为最高的那一个，所以不能像
//! 以前那样「传功一次 → 一键拾取 → 立刻合成」，否则会把不想要的
//! 经脉顶成最终结果。
//!
//! 现在的流程：
//!
//! 1. 读 `sub=1` 页面，解析待拾取候选（等级、修为、`idx`）
//! 2. 候选不够时继续传功（`sub=2&master_id=`），直到能把丹田补满 4 个
//! 3. 按（等级，修为）从高到低挑出最好的几个，逐个拾取
//!    （`sub=4&intf_id=&cult=&idx=`，`idx` 大的先拾，避免索引位移）
//! 4. 丹田满 4 个内才合成（`sub=10&op=4`），最终保留的就是挑出来的最佳内力
//!
//! 候选等级优先取 `cmd=intfmerid&sub=3` 的 JSON 数据（按 intfid+修为对应），
//! 取不到时才退回页面文本里的 `LV` 标记。
//!
//! 真经脉的内力融合（`cmd=intfmerid&sub=24&type=1`）留待后续接入。

use serde_json::Value;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{between, number_after, numbers_between};
use crate::dw::tasks::common::{NO_CONTENT, first_line, get};

const TASK: &str = "经脉";

/// 单次传功至少需要的传功符数量
const CHUAN_GONG_COST: u32 = 200;

/// 单次运行最多传功次数：对应活跃度任务「传功12次」，做满即停
const DAILY_CHUAN_GONG: u32 = 12;

/// 单次运行最多处理轮数，防止服务端异常时无限循环
const MAX_ROUNDS: u32 = 40;

/// 连续相同传功结果达到该次数时判定为无法继续
const MAX_SAME_RESULT: u32 = 3;

/// 内力满级（第一阶段目标）
const MAX_LEVEL: u32 = 5;

/// 丹田里凑满多少个内力再合成
const MERGE_SIZE: usize = 4;

pub async fn run(d: &DaLeDou) {
    if let Some(state) = fetch_state(d).await {
        d.log(TASK, &format!("当前：{}", summarize(&state)));
        if all_level_five(&state) {
            d.log(TASK, "内力已全部 5 级，无需传功");
            return;
        }
    }

    level_up(d).await;

    if let Some(state) = fetch_state(d).await {
        d.log(TASK, &format!("结果：{}", summarize(&state)));
    }
}

/// 待拾取的内力
#[derive(Debug, Clone, PartialEq, Eq)]
struct Candidate {
    intf_id: u32,
    cult: u32,
    idx: u32,
    level: Option<u32>,
    name: String,
}

impl Candidate {
    /// 排名依据：先等级，再修为
    fn rank(&self) -> (u32, u32) {
        (self.level.unwrap_or(0), self.cult)
    }

    fn label(&self) -> String {
        let level = match self.level {
            Some(level) => format!("LV{level}"),
            None => "LV?".to_string(),
        };
        if self.name.is_empty() {
            format!("{level}（内力{}）", self.intf_id)
        } else {
            format!("{} {level}", self.name)
        }
    }
}

/// 传功循环：攒候选 → 挑最好的 → 拾取 → 丹田满 4 个才合成
async fn level_up(d: &DaLeDou) {
    if !prepare(d).await {
        return;
    }

    let mut rounds = 0u32;
    let mut chuan_gong = 0u32;
    let mut picked_total = 0u32;
    let mut merges = 0u32;
    let mut last_result = String::new();
    let mut same_result = 0u32;
    let mut blocked = false;
    let mut stuck = 0u32;
    let mut last_mark: Option<(usize, usize, Option<(u32, u32, u32)>)> = None;
    let mut last_stored_full = false;

    while rounds < MAX_ROUNDS {
        rounds += 1;

        let Some(state) = state_quiet(d).await else {
            d.log(TASK, "经脉状态读取失败，停止传功");
            break;
        };
        if all_level_five(&state) {
            d.log(TASK, "内力已全部 5 级，停止传功");
            break;
        }
        let stored = occupied_count(&state);

        // 丹田已满 4 个，合成一次（只保留最好的那个）
        if stored >= MERGE_SIZE {
            if last_stored_full {
                d.log(TASK, "合成后丹田仍有 4 个内力，停止");
                break;
            }
            last_stored_full = true;
            if !synthesize(d).await {
                break;
            }
            merges += 1;
            blocked = false;
            last_mark = None;
            continue;
        }
        last_stored_full = false;

        let Some(page) = get(d, TASK, "cmd=intfmerid&sub=1").await else {
            break;
        };
        let Some(count) =
            number_after(&page, "传功符</a>:").and_then(|value| value.parse::<u32>().ok())
        else {
            d.log(TASK, "传功 -> 获取传功符数量失败");
            break;
        };

        let mut staged = parse_candidates(&page);
        enrich_levels(d, &mut staged).await;

        // 连续两轮状态完全一样，说明请求没有产生任何变化
        let top = staged
            .iter()
            .max_by_key(|c| c.rank())
            .map(|c| (c.idx, c.intf_id, c.cult));
        let mark = (stored, staged.len(), top);
        if last_mark == Some(mark) {
            stuck += 1;
            if stuck >= MAX_SAME_RESULT {
                d.log(TASK, "没有进展，停止传功（可能待拾取已满且无法拾取）");
                break;
            }
        } else {
            stuck = 0;
        }
        last_mark = Some(mark);

        // 候选足够补满丹田，或者已经无法继续传功时，先把手上最好的挑走
        let need = MERGE_SIZE - stored;
        let drain = !staged.is_empty() && (blocked || count < CHUAN_GONG_COST);
        if staged.len() >= need || drain {
            let take = need.min(staged.len());
            let chosen = best_candidates(&mut staged, take);
            let mut picked = 0usize;
            for candidate in &chosen {
                if pickup_one(d, candidate).await {
                    picked += 1;
                } else {
                    break;
                }
            }
            if picked == 0 {
                blocked = true;
                continue;
            }
            picked_total += picked as u32;
            blocked = false;
            continue;
        }

        if blocked || count < CHUAN_GONG_COST {
            if blocked {
                d.log(TASK, "待拾取已满且无法拾取，停止传功");
            } else {
                d.log(
                    TASK,
                    &format!("传功 -> 传功符 {count}，不足 {CHUAN_GONG_COST}，停止"),
                );
            }
            break;
        }

        let Some(master) = numbers_between(&page, "master_id=", "\">传功</a>")
            .iter()
            .filter_map(|value| value.parse::<u32>().ok())
            .max()
        else {
            d.log(TASK, "传功 -> 页面未找到可用的传功师");
            break;
        };

        let cmd = format!("cmd=intfmerid&sub=2&master_id={master}");
        let Some(html) = get(d, TASK, &cmd).await else {
            break;
        };
        let result = result_text(&html).to_string();
        d.log(TASK, &format!("传功（{master}）-> {result}"));
        chuan_gong += 1;

        // 活跃度任务「传功12次」做满即停，避免多耗传功符
        if chuan_gong >= DAILY_CHUAN_GONG {
            d.log(TASK, &format!("今日传功已达 {DAILY_CHUAN_GONG} 次，停止"));
            break;
        }

        if html.contains("传功符不足！") {
            d.log(TASK, "传功符不足，停止传功");
            break;
        }

        if result == last_result {
            same_result += 1;
            if same_result >= MAX_SAME_RESULT {
                d.log(TASK, "传功结果连续相同，改为拾取已有候选");
                blocked = true;
            }
        } else {
            last_result = result;
            same_result = 0;
        }
    }

    d.log(
        TASK,
        &format!("本次传功 {chuan_gong} 次、拾取 {picked_total} 个、合成 {merges} 次"),
    );
}

/// 从候选里挑出最好的若干个；返回时按 `idx` 从大到小排好，先拾后面的
fn best_candidates(staged: &mut [Candidate], take: usize) -> Vec<Candidate> {
    staged.sort_by(|a, b| b.rank().cmp(&a.rank()));
    let mut chosen: Vec<Candidate> = staged.iter().take(take).cloned().collect();
    chosen.sort_by(|a, b| b.idx.cmp(&a.idx));
    chosen
}

/// 解析 `sub=1` 页面里待拾取的内力链接
fn parse_candidates(page: &str) -> Vec<Candidate> {
    let mut out: Vec<Candidate> = Vec::new();
    let mut pos = 0usize;

    while let Some(found) = page[pos..].find("sub=4") {
        let at = pos + found;
        let window = head_chars(&page[at..], 160);
        let intf_id = number_after(window, "intf_id=").and_then(parse_u32);
        let cult = number_after(window, "cult=")
            .and_then(parse_u32)
            .unwrap_or(0);
        let idx = number_after(window, "idx=").and_then(parse_u32);

        if let (Some(intf_id), Some(idx)) = (intf_id, idx)
            && !out.iter().any(|c| c.idx == idx)
        {
            let (name, level) = candidate_label(page, at);
            out.push(Candidate {
                intf_id,
                cult,
                idx,
                level,
                name,
            });
        }

        pos = at + "sub=4".len();
    }

    out
}

/// 取候选的名称与等级：优先看链接自身文字，再看链接前面的说明文字
fn candidate_label(page: &str, at: usize) -> (String, Option<u32>) {
    let own = link_text(page, at);
    if split_label(&own).1.is_some() {
        return split_label(&own);
    }

    let anchor_start = page[..at].rfind('<').unwrap_or(at);
    let before = strip_tags(tail_chars(&page[..anchor_start], 160));
    let line = before.rsplit('\n').next().unwrap_or("");
    let combined = format!("{line} {own}");
    let (name, level) = split_label(&combined);
    (name, level)
}

/// 链接 `<a ...>文字</a>` 中的文字
fn link_text(page: &str, at: usize) -> String {
    let Some(gt) = page[at..].find('>') else {
        return String::new();
    };
    let inner = &page[at + gt + 1..];
    let text = inner.split("</a>").next().unwrap_or("");
    strip_tags(text).trim().to_string()
}

/// 从「洗髓经 LV4」这类文本里拆出名称与等级
fn split_label(text: &str) -> (String, Option<u32>) {
    let Some((marker_at, marker_len)) = find_level_marker(text) else {
        return (String::new(), None);
    };
    let after = &text[marker_at + marker_len..];
    let digits: String = after
        .chars()
        .skip_while(|c| !c.is_ascii_digit())
        .take_while(|c| c.is_ascii_digit())
        .collect();
    let Ok(level) = digits.parse::<u32>() else {
        return (String::new(), None);
    };

    let name = text[..marker_at]
        .trim()
        .rsplit([' ', '：', ':', '，', ',', '、', '\u{3000}'])
        .next()
        .unwrap_or("")
        .trim()
        .to_string();

    (name, Some(level))
}

/// 找 `LV` / `Lv` / `等级` 标记，返回（字节位置，标记长度）
fn find_level_marker(text: &str) -> Option<(usize, usize)> {
    if let Some(at) = text.find("等级") {
        return Some((at, "等级".len()));
    }
    let lower = text.to_ascii_lowercase();
    let at = lower.find("lv")?;
    Some((at, 2))
}

/// 用 JSON 系统信息（`sub=3`）校正候选等级：按 intfid + 修为对应
async fn enrich_levels(d: &DaLeDou, staged: &mut [Candidate]) {
    if staged.is_empty() {
        return;
    }
    let Ok(sys) = d.get::<Value>("cmd=intfmerid&sub=3").await else {
        return;
    };

    let mut used = vec![false; staged.len()];
    for item in rows(&sys, "intf_array") {
        let intf_id = number(item.get("intfid"));
        let cult = number(item.get("cur_cult"));
        let (Some(intf_id), Some(cult)) = (intf_id, cult) else {
            continue;
        };
        let Some(pos) = (0..staged.len())
            .find(|&i| !used[i] && staged[i].intf_id == intf_id && staged[i].cult == cult)
        else {
            continue;
        };

        used[pos] = true;
        staged[pos].level = number(item.get("level"));
        let name = text(item.get("intf_name"));
        if !name.is_empty() {
            staged[pos].name = name;
        }
    }
}

/// 关闭合成二次确认、取消传功符不足时用斗豆代替
async fn prepare(d: &DaLeDou) -> bool {
    let Some(mut page) = get(d, TASK, "cmd=intfmerid&sub=1").await else {
        return false;
    };
    if page.contains("关闭")
        && let Some(next) = get(d, TASK, "cmd=intfmerid&sub=19").await
    {
        d.log(TASK, "传功 -> 关闭合成二次确认");
        page = next;
    }
    if page.contains("取消")
        && page.contains("doudou=0")
        && get(d, TASK, "cmd=intfmerid&sub=21&doudou=0")
            .await
            .is_some()
    {
        d.log(TASK, "传功 -> 取消传功符不足时用斗豆代替");
    }
    true
}

/// 单个拾取，`idx` 是待拾取列表里的位置
async fn pickup_one(d: &DaLeDou, candidate: &Candidate) -> bool {
    let cmd = format!(
        "cmd=intfmerid&sub=4&intf_id={}&cult={}&idx={}",
        candidate.intf_id, candidate.cult, candidate.idx
    );
    let Some(html) = get(d, TASK, &cmd).await else {
        return false;
    };
    let result = result_text(&html).to_string();
    d.log(
        TASK,
        &format!(
            "拾取 {}（#{}）-> {result}",
            candidate.label(),
            candidate.idx
        ),
    );
    !(result.contains("失败") || result.contains("不足") || result.contains("错误"))
}

/// 合成丹田里的内力，保留等级/修为最高的一个
async fn synthesize(d: &DaLeDou) -> bool {
    let Some(html) = get(d, TASK, "cmd=intfmerid&sub=10&op=4").await else {
        return false;
    };
    d.log(TASK, &format!("合成 -> {}", result_text(&html)));
    true
}

/// 取操作结果文案，兼容 `</p>结果<p>` 与 `<br />结果<br />` 两种格式
fn result_text(html: &str) -> &str {
    if let Some(text) = between(html, "</p>", "<p>") {
        return text;
    }
    let line = first_line(html);
    if line == NO_CONTENT { NO_CONTENT } else { line }
}

/// 读取经脉数据（不记录失败日志），用于循环内的进度判断
async fn state_quiet(d: &DaLeDou) -> Option<Value> {
    d.get::<Value>("cmd=intfmerid").await.ok()
}

/// 读取经脉数据；失败时返回 `None`，不影响文字版传功
async fn fetch_state(d: &DaLeDou) -> Option<Value> {
    match d.get::<Value>("cmd=intfmerid").await {
        Ok(state) => {
            let result = text(state.get("result"));
            if !result.is_empty() && result != "0" {
                d.log(
                    TASK,
                    &format!("经脉数据读取失败：{}", text(state.get("msg"))),
                );
                return None;
            }
            Some(state)
        }
        Err(e) => {
            d.log(TASK, &format!("经脉数据读取失败：{e}"));
            None
        }
    }
}

/// 经脉概况：槽位占用、丹田内力数量与等级分布
fn summarize(state: &Value) -> String {
    let meridians = rows(state, "merid_array");
    let powers = rows(state, "intf_array");
    let occupied = meridians.iter().filter(|item| is_occupied(item)).count();
    let levels = level_distribution(meridians.iter().chain(powers.iter()));
    let unlocked = number(state.get("slot_num")).unwrap_or(meridians.len() as u32);
    format!(
        "槽位 {occupied}/{}（已解锁 {unlocked}），丹田 {} 个：{levels}",
        meridians.len(),
        powers.len()
    )
}

/// 丹田里已有的内力个数（合成前要凑满 4 个）
fn occupied_count(state: &Value) -> usize {
    rows(state, "intf_array")
        .iter()
        .filter(|item| is_occupied(item))
        .count()
}

/// 所有已获得的内力是否都已满级
fn all_level_five(state: &Value) -> bool {
    let mut seen = false;
    for item in rows(state, "merid_array")
        .iter()
        .chain(rows(state, "intf_array").iter())
    {
        if !is_occupied(item) {
            continue;
        }
        seen = true;
        if number(item.get("level")) != Some(MAX_LEVEL) {
            return false;
        }
    }
    seen
}

/// 统计已获得内力的等级分布，例如 `5级×2 4级×1`
fn level_distribution<'a>(items: impl Iterator<Item = &'a Value>) -> String {
    let mut counts = [0usize; MAX_LEVEL as usize + 1];
    for item in items {
        if !is_occupied(item) {
            continue;
        }
        if let Some(level) = number(item.get("level")).and_then(|v| usize::try_from(v).ok())
            && level < counts.len()
        {
            counts[level] += 1;
        }
    }
    let text = (1..counts.len())
        .rev()
        .filter(|&level| counts[level] > 0)
        .map(|level| format!("{level}级×{}", counts[level]))
        .collect::<Vec<_>>()
        .join(" ");
    if text.is_empty() {
        "无".to_string()
    } else {
        text
    }
}

/// 槽位或丹田条目是否已有内力
fn is_occupied(item: &Value) -> bool {
    let id = text(item.get("intfid"));
    !id.is_empty() && id != "0"
}

/// 取 JSON 数组字段
fn rows<'a>(state: &'a Value, key: &str) -> &'a [Value] {
    state
        .get(key)
        .and_then(Value::as_array)
        .map(Vec::as_slice)
        .unwrap_or(&[])
}

/// 取字段文本，兼容字符串与数字
fn text(value: Option<&Value>) -> String {
    match value {
        Some(Value::String(value)) => value.clone(),
        Some(Value::Number(value)) => value.to_string(),
        Some(Value::Bool(value)) => value.to_string(),
        _ => String::new(),
    }
}

/// 取字段数字，兼容字符串与数字
fn number(value: Option<&Value>) -> Option<u32> {
    match value? {
        Value::Number(value) => value.as_u64().and_then(|v| u32::try_from(v).ok()),
        Value::String(value) => value.trim().parse().ok(),
        _ => None,
    }
}

fn parse_u32(value: &str) -> Option<u32> {
    value.parse().ok()
}

/// 去掉 HTML 标签
fn strip_tags(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut depth = 0u32;
    for ch in text.chars() {
        match ch {
            '<' => depth += 1,
            '>' => depth = depth.saturating_sub(1),
            _ if depth == 0 => out.push(ch),
            _ => {}
        }
    }
    out
}

/// 取文本开头最多 `max` 个字符（不会切在 UTF-8 中间）
fn head_chars(text: &str, max: usize) -> &str {
    match text.char_indices().nth(max) {
        Some((at, _)) => &text[..at],
        None => text,
    }
}

/// 取文本结尾最多 `max` 个字符（不会切在 UTF-8 中间）
fn tail_chars(text: &str, max: usize) -> &str {
    let count = text.chars().count();
    if count <= max {
        return text;
    }
    let at = text
        .char_indices()
        .nth(count - max)
        .map(|(at, _)| at)
        .unwrap_or(0);
    &text[at..]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn state(json: &str) -> Value {
        serde_json::from_str(json).unwrap()
    }

    const SAMPLE: &str = r#"{
        "result": "0",
        "slot_num": "3",
        "merid_array": [
            {"id": "1", "type": "1", "intfid": "11", "level": "5"},
            {"id": "2", "type": "2", "intfid": "0", "level": "0"},
            {"id": "3", "type": "3", "intfid": "12", "level": "4"}
        ],
        "intf_array": [
            {"intfid": "21", "level": "3"},
            {"intfid": "22", "level": "5"}
        ]
    }"#;

    const PAGE: &str = r#"<p>传功符</a>:1200</p>
<p>紫薇心法 LV2 <a href="?cmd=intfmerid&amp;sub=4&amp;intf_id=111&amp;cult=45&amp;idx=0">拾取</a></p>
<p><a href="?cmd=intfmerid&amp;sub=4&amp;intf_id=107&amp;cult=0&amp;idx=1">洗髓经 LV4 拾取</a></p>
<p>达摩神功 LV5：<a href="?cmd=intfmerid&amp;sub=4&amp;intf_id=108&amp;cult=120&amp;idx=2">拾取</a></p>"#;

    // 页面里的拾取链接都能解析出来，等级优先取链接文字
    #[test]
    fn test_parse_candidates() {
        let list = parse_candidates(PAGE);
        assert_eq!(list.len(), 3);
        assert_eq!(list[0].intf_id, 111);
        assert_eq!(list[0].cult, 45);
        assert_eq!(list[0].idx, 0);
        assert_eq!(list[0].level, Some(2));
        assert_eq!(list[1].level, Some(4));
        assert_eq!(list[2].level, Some(5));
    }

    // 链接没有等级时看前面的说明文字
    #[test]
    fn test_level_from_preceding_text() {
        let html = r#"<p>紫薇心法 LV3 <a href="?cmd=intfmerid&sub=4&intf_id=111&cult=88&idx=5">拾取</a></p>"#;
        let list = parse_candidates(html);
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].level, Some(3));
        assert_eq!(list[0].cult, 88);
        assert_eq!(list[0].idx, 5);
    }

    // 没有等级信息也能解析出来，只是排名靠后
    #[test]
    fn test_parse_without_level() {
        let html = r#"<a href="?cmd=intfmerid&sub=4&intf_id=120&cult=270&idx=0">拾取</a>"#;
        let list = parse_candidates(html);
        assert_eq!(list[0].level, None);
        assert_eq!(list[0].rank(), (0, 270));
    }

    // 同名链接只保留一个（按 idx 去重）
    #[test]
    fn test_parse_dedup_by_idx() {
        let html = r#"<a href="?cmd=intfmerid&sub=4&intf_id=1&cult=2&idx=3">拾取</a>
<a href="?cmd=intfmerid&sub=4&intf_id=1&cult=2&idx=3">拾取</a>"#;
        assert_eq!(parse_candidates(html).len(), 1);
    }

    // 挑前四个：先比等级再比修为，返回时按 idx 倒序，先拾后面的
    #[test]
    fn test_best_candidates() {
        let mut list = vec![
            Candidate {
                intf_id: 1,
                cult: 10,
                idx: 0,
                level: Some(1),
                name: String::new(),
            },
            Candidate {
                intf_id: 2,
                cult: 90,
                idx: 1,
                level: Some(4),
                name: String::new(),
            },
            Candidate {
                intf_id: 3,
                cult: 20,
                idx: 2,
                level: Some(5),
                name: String::new(),
            },
            Candidate {
                intf_id: 4,
                cult: 70,
                idx: 3,
                level: Some(4),
                name: String::new(),
            },
            Candidate {
                intf_id: 5,
                cult: 0,
                idx: 4,
                level: Some(2),
                name: String::new(),
            },
        ];
        let chosen = best_candidates(&mut list, 4);
        let ids: Vec<u32> = chosen.iter().map(|c| c.intf_id).collect();
        // 保留等级 5、4、4、2，丢掉 1 级；按 idx 从大到小
        assert_eq!(ids, vec![5, 4, 3, 2]);
    }

    // 等级相同按修为排序
    #[test]
    fn test_best_candidates_tie_by_cult() {
        let mut list = vec![
            Candidate {
                intf_id: 1,
                cult: 10,
                idx: 0,
                level: Some(3),
                name: String::new(),
            },
            Candidate {
                intf_id: 2,
                cult: 80,
                idx: 1,
                level: Some(3),
                name: String::new(),
            },
        ];
        let chosen = best_candidates(&mut list, 1);
        assert_eq!(chosen[0].intf_id, 2);
    }

    // 名称与等级解析
    #[test]
    fn test_split_label() {
        assert_eq!(split_label("洗髓经 LV4"), ("洗髓经".to_string(), Some(4)));
        assert_eq!(split_label("LV12"), (String::new(), Some(12)));
        assert_eq!(split_label("等级：7"), (String::new(), Some(7)));
        assert_eq!(split_label("没有等级"), (String::new(), None));
    }

    // 从页面提取全部传功师链接，取最高等级
    #[test]
    fn test_master_ids() {
        let html = r#"<a href="?cmd=intfmerid&sub=2&master_id=9000">传功</a>
<a href="?cmd=intfmerid&sub=2&master_id=9004">传功</a>
<a href="?cmd=intfmerid&sub=2&master_id=9002">传功</a>"#;
        let master = numbers_between(html, "master_id=", "\">传功</a>")
            .iter()
            .filter_map(|value| value.parse::<u32>().ok())
            .max();
        assert_eq!(master, Some(9004));
    }

    // 页面没有传功链接时不选人
    #[test]
    fn test_no_master() {
        let ids = numbers_between("<a>一键拾取</a>", "master_id=", "\">传功</a>");
        assert!(ids.is_empty());
    }

    // 概况统计包含槽位内与丹田内的内力
    #[test]
    fn test_summarize() {
        let state = state(SAMPLE);
        assert_eq!(
            summarize(&state),
            "槽位 2/3（已解锁 3），丹田 2 个：5级×2 4级×1 3级×1"
        );
    }

    // 丹田数量只统计有内力的格子
    #[test]
    fn test_occupied_count() {
        let sample = state(SAMPLE);
        assert_eq!(occupied_count(&sample), 2);
        assert_eq!(
            occupied_count(&state(
                r#"{"intf_array": [{"intfid": "0"}, {"intfid": "9"}]}"#
            )),
            1
        );
    }

    // 存在未满级内力时继续传功
    #[test]
    fn test_all_level_five_false() {
        assert!(!all_level_five(&state(SAMPLE)));
    }

    // 全部满级时跳过传功
    #[test]
    fn test_all_level_five_true() {
        let state = state(
            r#"{"merid_array": [{"intfid": "11", "level": 5}],
                "intf_array": [{"intfid": "21", "level": "5"}]}"#,
        );
        assert!(all_level_five(&state));
    }

    // 没有任何内力时不视为已完成
    #[test]
    fn test_all_level_five_empty() {
        let state = state(r#"{"merid_array": [], "intf_array": []}"#);
        assert!(!all_level_five(&state));
    }

    // 兼容两种结果文案格式
    #[test]
    fn test_result_text() {
        assert_eq!(result_text("<p>标题</p>传功成功<p>下一行"), "传功成功");
        assert_eq!(result_text("<br />传功成功<br />"), "传功成功");
        assert_eq!(result_text("无标签内容"), NO_CONTENT);
    }

    // 数字与字符串字段都能解析
    #[test]
    fn test_number_and_text() {
        let state = state(r#"{"result": 0, "slot_num": "12", "merid_array": []}"#);
        assert_eq!(text(state.get("result")), "0");
        assert_eq!(number(state.get("slot_num")), Some(12));
        assert_eq!(number(state.get("missing")), None);
    }

    // 按字符截断，不会切坏中文
    #[test]
    fn test_char_slicing() {
        assert_eq!(head_chars("紫薇心法", 2), "紫薇");
        assert_eq!(tail_chars("紫薇心法", 2), "心法");
        assert_eq!(head_chars("abc", 10), "abc");
        assert_eq!(tail_chars("abc", 10), "abc");
    }
}

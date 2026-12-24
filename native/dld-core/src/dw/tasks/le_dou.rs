//! 好友乐斗、乐斗好友NPC、帮友NPC、侠侣NPC、结拜NPC、心魔、师徒妻拜
//!
//! 跳过已乐斗
//!
//! 活跃度「乐斗20次」只统计好友乐斗（`cmd=fight&B_UID=`，每次消耗 10 体力），
//! NPC/帮友/侠侣的 `cmd=fight&puin=` 不计数。因此先补好友乐斗，
//! 只有剩余次数才需要靠心魔 3 次兜底

use std::collections::HashSet;

use serde::Deserialize;

use crate::dw::daledou::DaLeDou;
use crate::dw::html::{between, leading_number, number_after};

const TASK: &str = "乐斗";

/// 每天最多补多少次好友乐斗，避免体力不足时无限尝试
const 好友乐斗上限: usize = 10;

pub async fn run(d: &DaLeDou) {
    // 先取自己等级：好友_乐斗 据此优先打等级差≤20 的好友
    //（日常任务「好友切磋」只统计等级差≤20 的乐斗）
    let visit_data = self_visit(d).await;
    let lilian: Option<u32> = visit_data
        .as_ref()
        .and_then(|v| v.baseinfo.lilian.parse().ok());

    好友_乐斗(d, lilian).await;

    let Some(view_data) = view(d).await else {
        return;
    };

    let Some(visit_data) = visit_data else {
        return;
    };

    let lilian = lilian.unwrap_or(0);
    好友_npc(d, &view_data, lilian).await;

    if visit_data.baseinfo.factionid != "0" {
        帮友_npc(d).await;
    }

    if visit_data.marry.parternuin != "0" {
        // 大色魔、四姑娘、曾小三
        侠侣_npc(d, &[13, 15, 152]).await;
    }

    if !visit_data.brother.brother_list.is_empty() {
        let b: u32 = visit_data.brother.brotherhood.parse().unwrap_or(0);
        let mut npcs = vec![17u8];
        // 强盗
        if b >= 800 {
            npcs.push(18);
        }
        // 盗圣
        if b >= 2500 {
            npcs.push(153);
        }
        侠侣_npc(d, &npcs).await;
    }

    心魔(d, &visit_data).await;
    师傅(d, &visit_data).await;
    徒弟(d, &visit_data).await;
    夫妻(d, &visit_data).await;
    结拜(d, &visit_data).await;
}

/// 好友乐斗：补足活跃度「乐斗20次」与日常任务「好友切磋」
///
/// 只有好友列表里的 `cmd=fight&B_UID=` 才计入「乐斗20次」，每次固定消耗 10 体力
/// （体力不足时服务端按账号设置自动使用体力药水）。列表里已乐斗的好友
/// 会变成「已乐斗」纯文本、不再带 fight 链接，天然幂等。
///
/// 日常任务「好友切磋」要求与 7 个等级差≤20 的好友乐斗，因此先打等级
/// 达标的（两项都计入），等级未知的次之，超出的最后（只计入乐斗20次）。
///
/// 每打一场就查一次 `cmd=liveness` 的 `fights_20` 标记，达成即停，
/// 避免每天多打、白耗体力
///
/// 注意：限流/临时繁忙时服务端会以 HTTP 200 返回通用拒绝
/// `{"result":"-2","msg":"很抱歉，系统繁忙，请稍后再试!"}`——那不是乐斗
/// 结果，不能计入次数；遇到即中止，并如实区分「请求数」与「确认数」
async fn 好友_乐斗(d: &DaLeDou, own_level: Option<u32>) {
    if 乐斗20次已达成(d).await {
        d.log(TASK, "乐斗20次已达成，跳过好友乐斗");
        return;
    }

    let mut candidates: Vec<(String, u32, Option<u32>)> = Vec::new();
    let mut busy_pages = 0usize;
    for page in 1..=5u32 {
        let html = match d.get_text(&format!("cmd=friendlist&page={page}&type=1")).await {
            Ok(v) => v,
            Err(e) => {
                d.log(TASK, &format!("{e}"));
                continue;
            }
        };
        if 服务器繁忙(&html) {
            busy_pages += 1;
            continue;
        }
        for (uin, link_page, level) in 可战好友(&html, page) {
            candidates.push((uin.to_string(), link_page, level));
        }
    }

    if candidates.is_empty() {
        if busy_pages > 0 {
            d.log(TASK, &format!("好友列表 {busy_pages}/5 页返回「系统繁忙」，本次跳过好友乐斗"));
        } else {
            d.log(TASK, "没有可乐斗的好友");
        }
        return;
    }

    // 稳定排序：同权重内保持列表页原有顺序
    candidates.sort_by_key(|c| 候选排序(own_level, &c.2));

    let mut done = 0usize;
    let mut confirmed = 0usize;
    let mut in_range = 0usize;
    let mut unmatched_logged = false;
    let mut seen = HashSet::new();

    for (uin, link_page, level) in candidates {
        if done >= 好友乐斗上限 {
            break;
        }
        if !seen.insert(uin.clone()) {
            continue;
        }

        let cmd = format!("cmd=fight&B_UID={uin}&page={link_page}&type=1");
        let html = match d.get_text(&cmd).await {
            Ok(v) => v,
            Err(e) => {
                d.log(TASK, &format!("{e}"));
                break;
            }
        };

        // 服务端通用拒绝（限流/繁忙）：不是乐斗结果，不计数，直接中止
        if 服务器繁忙(&html) {
            d.log(
                TASK,
                &format!("服务器返回「系统繁忙」，好友乐斗中止（已请求 {done} 次，确认 {confirmed} 次，请稍后重试）"),
            );
            return;
        }
        done += 1;

        if let Some(text) = between(&html, "你主动与", "。") {
            d.log(TASK, &format!("你主动与{text}。"));
            confirmed += 1;
            if 候选排序(own_level, &level) == 0 {
                in_range += 1;
            }
        } else if !unmatched_logged {
            // 第一次遇到「既非确认乐斗、也非繁忙/体力」的响应：留个样本便于排查
            unmatched_logged = true;
            let snippet: String = html.chars().take(120).collect();
            d.log(TASK, &format!("乐斗响应未含「你主动与」标记，前120字：{snippet}"));
        }

        if html.contains("体力不足") || html.contains("体力值不足") || html.contains("太累") {
            d.log(TASK, &format!("体力不足，好友乐斗请求 {done} 次（确认 {confirmed} 次）"));
            return;
        }

        if 乐斗20次已达成(d).await {
            d.log(
                TASK,
                &format!("乐斗20次已达成（好友乐斗请求 {done} 次，确认 {confirmed} 次，等级差达标 {in_range} 次）"),
            );
            return;
        }
    }

    d.log(
        TASK,
        &format!("好友乐斗请求 {done} 次（确认 {confirmed} 次，等级差达标 {in_range} 次）"),
    );
}

/// 今日活跃度「乐斗20次」是否已达成
///
/// `cmd=liveness` 的 `fights_20` 字段在达成时从 `0` 变为 `1`（实测）
async fn 乐斗20次已达成(d: &DaLeDou) -> bool {
    let Ok(data) = d.get::<serde_json::Value>("cmd=liveness").await else {
        return false;
    };
    data.get("fights_20").and_then(|v| v.as_str()) == Some("1")
}

/// 响应是否为服务端通用拒绝（限流/临时繁忙）
///
/// 这类响应 HTTP 200、非空、也不是登录页，但内容是
/// `{"result":"-2","msg":"很抱歉，系统繁忙，请稍后再试!"}`，
/// 不是页面/乐斗结果。`get_text` 会把它当成功返回，调用方必须
/// 自行识别，不能当作请求成功计数
fn 服务器繁忙(html: &str) -> bool {
    html.contains("系统繁忙")
        || html.contains("请稍后再试")
        || html.contains("\"result\":\"-2\"")
        || html.contains("\"result\":-2")
}

#[cfg(test)]
mod 服务器繁忙测试 {
    use super::服务器繁忙;

    #[test]
    fn 识别繁忙拒绝() {
        assert!(服务器繁忙("{\"result\":\"-2\",\"msg\":\"很抱歉，系统繁忙，请稍后再试!\"}"));
        assert!(服务器繁忙("系统繁忙，稍后再试"));
    }

    #[test]
    fn 正常页面不误判() {
        assert!(!服务器繁忙("你主动与小明乐斗了一场。"));
        assert!(!服务器繁忙("您已经太累了，今天不能再乐斗了"));
        assert!(!服务器繁忙("<html>好友列表……67级……</html>"));
    }
}

/// 解析好友列表里「还能乐斗」的好友：返回 `(uin, 链接里的 page)`
///
/// 已乐斗的好友不带 `cmd=fight` 链接，因此不会被解析出来；
/// `cmd=sfight`（收徒）以 `s` 开头，不会误命中
fn 可战好友(html: &str, page: u32) -> Vec<(&str, u32, Option<u32>)> {
    const PAT: &str = "cmd=fight&amp;B_UID=";

    // 全部「数字级」文本的位置：fight 链接前最近的一个即该好友的等级
    let levels: Vec<(usize, u32)> = html
        .match_indices('级')
        .filter_map(|(pos, _)| {
            let digits: String = html[..pos]
                .chars()
                .rev()
                .take_while(|c| c.is_ascii_digit())
                .collect::<Vec<_>>()
                .into_iter()
                .rev()
                .collect();
            digits.parse::<u32>().ok().map(|lvl| (pos, lvl))
        })
        .collect();

    let mut out = Vec::new();
    let mut offset = 0usize;
    let mut rest = html;

    while let Some((before, tail)) = rest.split_once(PAT) {
        // fight 链接（cmd=fight 处）在完整 html 中的位置
        let link_pos = offset + before.len();
        offset += before.len() + PAT.len();

        let digits = leading_number(tail);
        if digits.is_empty() {
            rest = tail;
            continue;
        }

        // levels 按位置升序，反向找第一个在链接前的即最近等级
        let level = levels
            .iter()
            .rev()
            .find(|(pos, _)| *pos < link_pos)
            .map(|(_, lvl)| *lvl);

        let after = &tail[digits.len()..];
        let link_page = number_after(after, "page=")
            .and_then(|v| v.parse().ok())
            .unwrap_or(page);
        out.push((digits, link_page, level));
        rest = after;
    }

    out
}

/// 好友乐斗候选的排序权重：
/// 0 = 等级差≤20（「好友切磋」与「乐斗20次」都计入），
/// 1 = 等级未知，
/// 2 = 等级差>20（只计入「乐斗20次」）
fn 候选排序(own_level: Option<u32>, level: &Option<u32>) -> u8 {
    match (own_level, level) {
        (Some(own), Some(lv)) if own.abs_diff(*lv) <= 20 => 0,
        (Some(_), Some(_)) => 2,
        _ => 1,
    }
}

#[derive(Deserialize)]
struct View {
    result: String,
    msg: String,
    info: Vec<Info>,
}

#[derive(Deserialize)]
struct Info {
    uin: String,
    enable: String,
    faceid: Option<String>, // 玩家才有该字段
}

async fn view(d: &DaLeDou) -> Option<View> {
    let cmd = format!("cmd=view&kind=1&sub=1&selfuin={}", d.qq());
    let data: View = match d.get(&cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return None;
        }
    };

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return None;
    }

    Some(data)
}

#[derive(Deserialize)]
struct Visit {
    result: String,
    msg: String,
    baseinfo: BaseInfo,
    shifu: ShiFu,
    tudi: Vec<TuDi>,
    marry: Marry,
    brother: Brother,
}

#[derive(Deserialize)]
struct BaseInfo {
    lilian: String,            // 玩家等级
    factionid: String,         // 帮派id
    devil_inside_flag: String, // 是否可以乐斗心魔
}

#[derive(Deserialize)]
struct ShiFu {
    #[serde(default)]
    uin: String,
}

#[derive(Deserialize)]
struct TuDi {
    uin: String,
}

#[derive(Deserialize)]
struct Marry {
    #[serde(default)]
    parternuin: String,
}

#[derive(Deserialize)]
struct Brother {
    #[serde(default, rename = "brotherList")]
    brother_list: Vec<BrotherList>,
    #[serde(default)]
    brotherhood: String, // 义气度
}

#[derive(Deserialize)]
struct BrotherList {
    brotheruin: String,
}

/// 账号资料数据
async fn self_visit(d: &DaLeDou) -> Option<Visit> {
    let cmd = format!("cmd=visit&puin={}&kind=1", d.qq());
    let data: Visit = match d.get(&cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return None;
        }
    };

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return None;
    }

    Some(data)
}

#[derive(Deserialize)]
struct UinVisit {
    result: String,
    msg: String,
    #[serde(default)]
    uin: String,
    baseinfo: UinBaseInfo,
}

#[derive(Deserialize)]
struct UinBaseInfo {
    #[serde(default)]
    fightflag: String, // 是否乐斗过该玩家
}

/// 指定uin账号资料数据
async fn uin_visit(d: &DaLeDou, uin: &str) -> Option<UinVisit> {
    let cmd = format!("cmd=visit&puin={uin}&kind=1");
    let data: UinVisit = match d.get(&cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return None;
        }
    };

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return None;
    }

    Some(data)
}

async fn 好友_npc(d: &DaLeDou, data: &View, lilian: u32) {
    for item in &data.info {
        if item.faceid.is_some() {
            break;
        }
        if item.enable == "1" && npc_lv_ok(&item.uin, lilian) {
            乐斗(d, &format!("cmd=fight&puin={}", item.uin)).await;
        }
    }
}

// NPC 等级门槛
fn npc_lv_ok(uin: &str, lilian: u32) -> bool {
    match uin {
        "9" => lilian >= 20,    // 乐斗剑君
        "11" => lilian >= 30,   // 月敏妹妹
        "12" => lilian >= 40,   // 俊猴王
        "16" => lilian >= 50,   // 乐斗程管
        "33" => lilian >= 60,   // 金毛鹅王
        "155" => lilian >= 90,  // 一灯大师
        "156" => lilian >= 100, // 黄药师
        _ => true,              // 其他 NPC 无门槛
    }
}

async fn 帮友_npc(d: &DaLeDou) {
    #[derive(Deserialize)]
    struct ViewMember {
        result: String,
        msg: String,
        #[serde(default)]
        list: Vec<List>,
    }

    #[derive(Deserialize)]
    struct List {
        uin: String,
        fight: String,
        faceid: Option<String>, // 玩家才有该字段
    }

    let data: ViewMember = match d.get("cmd=viewmember").await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return;
        }
    };

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return;
    }

    // 跳过列表第一个（守护神）
    for item in data.list.iter().skip(1) {
        if item.faceid.is_some() {
            break;
        }
        if item.fight == "1" {
            乐斗(d, &format!("cmd=fight&uin={}", item.uin)).await;
        }
    }
}

async fn 侠侣_npc(d: &DaLeDou, uin: &[u8]) {
    #[derive(Deserialize)]
    struct ViewNpc {
        result: String,
        msg: String,
        baseinfo: BaseInfo,
    }

    #[derive(Deserialize)]
    struct BaseInfo {
        #[serde(default)]
        fightflag: String, // 乐斗状态
    }

    for u in uin {
        let cmd = format!("cmd=viewnpc&id={u}");
        let data: ViewNpc = match d.get(&cmd).await {
            Ok(v) => v,
            Err(e) => {
                d.log(TASK, &format!("{e}"));
                return;
            }
        };

        if data.result != "0" {
            d.log(TASK, &data.msg);
            return;
        }

        // 未乐斗
        if data.baseinfo.fightflag == "1" {
            乐斗(d, &format!("cmd=fight&puin={u}")).await;
        }
    }
}

async fn 心魔(d: &DaLeDou, visit_data: &Visit) {
    // 与心魔乐斗已到上限（3次）
    if visit_data.baseinfo.devil_inside_flag == "0" {
        return;
    }

    for _ in 0..3 {
        乐斗(d, &format!("cmd=fight&puin={}", d.qq())).await;
    }
}

async fn 师傅(d: &DaLeDou, visit_data: &Visit) {
    // 没有师傅
    if visit_data.shifu.uin.is_empty() {
        return;
    }

    let Some(data) = uin_visit(d, &visit_data.shifu.uin).await else {
        return;
    };

    // 未乐斗
    if data.baseinfo.fightflag == "0" {
        乐斗(d, &format!("cmd=fight&puin={}", data.uin)).await;
    }
}

async fn 徒弟(d: &DaLeDou, visit_data: &Visit) {
    for item in &visit_data.tudi {
        // 单人访问失败跳过即可：日常任务「师徒切磋」要求打*所有*徒弟
        let Some(data) = uin_visit(d, &item.uin).await else {
            continue;
        };

        // 未乐斗
        if data.baseinfo.fightflag == "0" {
            乐斗(d, &format!("cmd=fight&puin={}", data.uin)).await;
        }
    }
}

async fn 夫妻(d: &DaLeDou, visit_data: &Visit) {
    // 没有结婚
    if visit_data.marry.parternuin == "0" {
        return;
    }

    let Some(data) = uin_visit(d, &visit_data.marry.parternuin).await else {
        return;
    };

    // 未乐斗
    if data.baseinfo.fightflag == "0" {
        乐斗(d, &format!("cmd=fight&puin={}", data.uin)).await;
    }
}

async fn 结拜(d: &DaLeDou, visit_data: &Visit) {
    for item in &visit_data.brother.brother_list {
        let Some(data) = uin_visit(d, &item.brotheruin).await else {
            return;
        };

        // 未乐斗
        if data.baseinfo.fightflag == "0" {
            乐斗(d, &format!("cmd=fight&puin={}", data.uin)).await;
        }
    }
}

async fn 乐斗(d: &DaLeDou, cmd: &str) {
    #[derive(Deserialize)]
    struct Fight {
        result: String,
        msg: String,
        #[serde(default)]
        repid: String,
    }

    // 乐斗
    let data: Fight = match d.get(cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return;
        }
    };

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return;
    }

    if !data.repid.is_empty() {
        乐斗记录(d, &data.repid).await;
    }
}

async fn 乐斗记录(d: &DaLeDou, repid: &str) {
    #[derive(Deserialize)]
    struct View {
        result: String,
        msg: String,
        info: Vec<ViewInfo>,
    }

    #[derive(Deserialize)]
    struct ViewInfo {
        url: String,
        desc: String,
    }

    let cmd = format!("cmd=view&kind=2&sub=1&selfuin={}", d.qq());
    let data: View = match d.get(&cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return;
        }
    };

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return;
    }

    for item in &data.info {
        if item.url == repid {
            d.log(TASK, &item.desc);
            return;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{候选排序, 可战好友};

    // 只取带 fight 链接的好友：已乐斗的没有该链接，收徒链接（sfight）不误命中；
    // 等级取 fight 链接前最近的「N级」
    #[test]
    fn test_可战好友() {
        let html = concat!(
            r#"<a href="x&amp;cmd=totalinfo&amp;B_UID=605203924&amp;page=2&amp;type=1&amp;from_pf_list=1">甲</a>135级 华山"#,
            r#"<a href="x&amp;cmd=fight&amp;B_UID=605203924&amp;page=2&amp;type=1">乐斗</a>"#,
            r#"<a href="x&amp;cmd=sfight&amp;B_UID=605203924&amp;page=2">收徒</a><br />"#,
            // 已乐斗：fight 链接被替换成纯文本
            r#"5：乙126级 峨眉已乐斗<a href="x&amp;cmd=sfight&amp;B_UID=1205704482&amp;page=2">收徒</a><br />"#,
            r#"6：丙116级 峨眉<a href="x&amp;cmd=fight&amp;B_UID=571120620&amp;page=3&amp;type=1">乐斗</a>"#,
        );
        assert_eq!(
            可战好友(html, 1),
            vec![("605203924", 2, Some(135)), ("571120620", 3, Some(116))]
        );
    }

    // 链接里没有 page 参数时沿用当前列表页；链接前没有「N级」文本时等级为 None
    #[test]
    fn test_可战好友_缺page时回退() {
        let html = r#"<a href="x&amp;cmd=fight&amp;B_UID=1">乐斗</a>"#;
        assert_eq!(可战好友(html, 4), vec![("1", 4, None)]);
    }

    // 等级差≤20 达标排最前；等级未知居中；超出排最后
    #[test]
    fn test_候选排序() {
        let own = Some(100);
        assert_eq!(候选排序(own, &Some(80)), 0);
        assert_eq!(候选排序(own, &Some(120)), 0);
        assert_eq!(候选排序(own, &Some(100)), 0);
        assert_eq!(候选排序(own, &Some(79)), 2);
        assert_eq!(候选排序(own, &Some(121)), 2);
        assert_eq!(候选排序(own, &None), 1);
        // 自己等级未知时一律按未知处理
        assert_eq!(候选排序(None, &Some(1)), 1);
        assert_eq!(候选排序(None, &None), 1);
    }

    // 非好友列表页面不产生目标
    #[test]
    fn test_可战好友_无链接() {
        assert!(可战好友("<br />今日已乐斗", 1).is_empty());
    }
}

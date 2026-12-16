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
    好友_乐斗(d).await;

    let Some(view_data) = view(d).await else {
        return;
    };

    let Some(visit_data) = self_visit(d).await else {
        return;
    };

    let lilian: u32 = visit_data.baseinfo.lilian.parse().unwrap_or(0);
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

/// 好友乐斗：补足活跃度「乐斗20次」
///
/// 只有好友列表里的 `cmd=fight&B_UID=` 才计入该项，每次固定消耗 10 体力
/// （体力不足时服务端按账号设置自动使用体力药水）。列表里已乐斗的好友
/// 会变成「已乐斗」纯文本、不再带 fight 链接，天然幂等。
///
/// 每打一场就查一次 `cmd=liveness` 的 `fights_20` 标记，达成即停，
/// 避免每天多打、白耗体力
async fn 好友_乐斗(d: &DaLeDou) {
    if 乐斗20次已达成(d).await {
        d.log(TASK, "乐斗20次已达成，跳过好友乐斗");
        return;
    }

    let mut done = 0usize;
    let mut seen = HashSet::new();

    for page in 1..=5u32 {
        let html = match d.get_text(&format!("cmd=friendlist&page={page}&type=1")).await {
            Ok(v) => v,
            Err(e) => {
                d.log(TASK, &format!("{e}"));
                return;
            }
        };

        for (uin, link_page) in 可战好友(&html, page) {
            if done >= 好友乐斗上限 || !seen.insert(uin.to_string()) {
                continue;
            }

            let cmd = format!("cmd=fight&B_UID={uin}&page={link_page}&type=1");
            let html = match d.get_text(&cmd).await {
                Ok(v) => v,
                Err(e) => {
                    d.log(TASK, &format!("{e}"));
                    return;
                }
            };
            done += 1;

            if let Some(text) = between(&html, "你主动与", "。") {
                d.log(TASK, &format!("你主动与{text}。"));
            }

            if html.contains("体力不足") || html.contains("体力值不足") || html.contains("太累") {
                d.log(TASK, &format!("体力不足，好友乐斗完成 {done} 次"));
                return;
            }

            if 乐斗20次已达成(d).await {
                d.log(TASK, &format!("乐斗20次已达成（好友乐斗 {done} 次）"));
                return;
            }
        }
    }

    d.log(TASK, &format!("好友乐斗 {done} 次"));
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

/// 解析好友列表里「还能乐斗」的好友：返回 `(uin, 链接里的 page)`
///
/// 已乐斗的好友不带 `cmd=fight` 链接，因此不会被解析出来；
/// `cmd=sfight`（收徒）以 `s` 开头，不会误命中
fn 可战好友<'a>(html: &'a str, page: u32) -> Vec<(&'a str, u32)> {
    let mut out = Vec::new();
    let mut rest = html;

    while let Some((_, tail)) = rest.split_once("cmd=fight&amp;B_UID=") {
        let digits = leading_number(tail);
        if digits.is_empty() {
            rest = tail;
            continue;
        }

        let after = &tail[digits.len()..];
        let link_page = number_after(after, "page=")
            .and_then(|v| v.parse().ok())
            .unwrap_or(page);
        out.push((digits, link_page));
        rest = after;
    }

    out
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
        let Some(data) = uin_visit(d, &item.uin).await else {
            return;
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
    use super::可战好友;

    // 只取带 fight 链接的好友：已乐斗的没有该链接，收徒链接（sfight）不误命中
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
        assert_eq!(可战好友(html, 1), vec![("605203924", 2), ("571120620", 3)]);
    }

    // 链接里没有 page 参数时沿用当前列表页
    #[test]
    fn test_可战好友_缺page时回退() {
        let html = r#"<a href="x&amp;cmd=fight&amp;B_UID=1">乐斗</a>"#;
        assert_eq!(可战好友(html, 4), vec![("1", 4)]);
    }

    // 非好友列表页面不产生目标
    #[test]
    fn test_可战好友_无链接() {
        assert!(可战好友("<br />今日已乐斗", 1).is_empty());
    }
}

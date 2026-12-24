//! 大乐斗只读查询：调用游戏接口并把原始响应整理为结构化 JSON + 群聊文本
//!
//! 所有函数只做查询，不执行任何任务、领取或修改操作，也不会返回 Cookie。

use std::collections::BTreeMap;
use std::fs;
use std::path::Path;

use reqwest::Client;
use serde_json::{Map, Value, json};

use crate::api::ApiError;
use crate::core::client::DaLeDouClient;
use crate::core::paths::Paths;

const LOCK_RECORD_LABELS: &[(&str, &str)] = &[
    ("ledou", "乐斗记录"),
    ("match", "赛事记录"),
    ("wulin", "武林大会动态"),
    ("ascend", "飞升动态"),
    ("dream", "江湖长梦动态"),
    ("abyss", "深渊之潮动态"),
    ("saved", "已保存录像"),
];

/// 可选的回放来源（`auto` 会按顺序尝试全部来源）
pub const REPLAY_SOURCES: &[&str] = &[
    "auto", "viewother", "wulinrep", "toprep", "ascend", "dream", "abyss", "couple", "knight",
    "throne",
];

const AUTO_REPLAY_CHAIN: &[&str] = &[
    "viewother", "wulinrep", "toprep", "ascend", "dream", "abyss", "couple", "knight", "throne",
];

// ── 参数校验 ──

/// QQ 号：5–12 位纯数字
pub fn is_valid_qq(qq: &str) -> bool {
    (5..=12).contains(&qq.len()) && qq.bytes().all(|b| b.is_ascii_digit())
}

/// 回放 ID：3–160 位，仅允许字母、数字、下划线和连字符
pub fn is_valid_replay_id(id: &str) -> bool {
    (3..=160).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// 武林大会分组/赛场 ID：1–32 位字母数字、下划线或连字符
pub fn is_valid_bracket_id(id: &str) -> bool {
    (1..=32).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

/// 日期参数：严格的 `YYYY-MM-DD`
pub fn is_valid_date(date: &str) -> bool {
    date.len() == 10
        && date.as_bytes()[4] == b'-'
        && date.as_bytes()[7] == b'-'
        && date
            .bytes()
            .enumerate()
            .all(|(i, b)| i == 4 || i == 7 || b.is_ascii_digit())
        && date.parse::<jiff::civil::Date>().is_ok()
}

// ── HTML 实体解码 ──

/// 解码常见 HTML 实体（如 `&#46;`、`&amp;`），用于玩家昵称与描述
pub fn decode_entities(input: &str) -> String {
    if !input.contains('&') {
        return input.to_string();
    }
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(pos) = rest.find('&') {
        out.push_str(&rest[..pos]);
        let tail = &rest[pos..];
        let end = tail
            .char_indices()
            .take(12)
            .find(|(_, c)| *c == ';')
            .map(|(i, _)| i);
        let Some(end) = end else {
            out.push_str(tail);
            return out;
        };
        let entity = &tail[1..end];
        let decoded = match entity {
            "amp" => Some('&'),
            "lt" => Some('<'),
            "gt" => Some('>'),
            "quot" => Some('"'),
            "apos" => Some('\''),
            "nbsp" => Some(' '),
            _ if entity.starts_with("#x") || entity.starts_with("#X") => {
                u32::from_str_radix(&entity[2..], 16).ok().and_then(char::from_u32)
            }
            _ if entity.starts_with('#') => {
                entity[1..].parse::<u32>().ok().and_then(char::from_u32)
            }
            _ => None,
        };
        match decoded {
            Some(c) => {
                out.push(c);
                rest = &tail[end + 1..];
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

// ── 上游调用与错误映射 ──

fn classify_error(err: &anyhow::Error) -> ApiError {
    let msg = err.to_string();
    if msg.contains("Cookie") {
        ApiError::new(
            502,
            "cookie_invalid",
            "账号 Cookie 已失效，请重新执行 dld 登记",
        )
    } else if msg.contains("维护") {
        ApiError::new(503, "maintenance", "大乐斗维护中，请稍后再试")
    } else {
        ApiError::new(502, "upstream_error", format!("上游请求失败：{msg}"))
    }
}

async fn game_call(http: &Client, cookie: &str, cmd: &str) -> Result<Value, ApiError> {
    let client = DaLeDouClient::new(http, cookie);
    client.get(cmd).await.map_err(|e| classify_error(&e))
}

fn result_code(data: &Value) -> String {
    match data.get("result") {
        Some(Value::String(s)) => s.trim().to_string(),
        Some(Value::Number(n)) => n.to_string(),
        _ => String::new(),
    }
}

fn msg_of(data: &Value) -> String {
    data.get("msg")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("")
        .to_string()
}

fn ensure_ok(data: &Value, what: &str) -> Result<(), ApiError> {
    let code = result_code(data);
    if code.is_empty() || code == "0" {
        return Ok(());
    }
    let msg = msg_of(data);
    let message = if msg.is_empty() {
        format!("{what}失败（返回码 {code}）")
    } else {
        format!("{what}失败：{msg}")
    };
    Err(ApiError::new(502, "upstream_error", message))
}

// ── JSON 小工具 ──

fn get_field<'a>(root: &'a Value, path: &[&str]) -> Option<&'a Value> {
    let mut cur = root;
    for key in path {
        cur = cur.get(*key)?;
    }
    Some(cur)
}

fn scalar_string(v: &Value) -> Option<String> {
    match v {
        Value::String(s) => {
            let t = s.trim();
            if t.is_empty() {
                None
            } else {
                Some(t.to_string())
            }
        }
        Value::Number(n) => Some(n.to_string()),
        Value::Bool(b) => Some(b.to_string()),
        _ => None,
    }
}

fn field_string(root: &Value, path: &[&str]) -> Option<String> {
    get_field(root, path).and_then(scalar_string)
}

fn insert_scalar(map: &mut Map<String, Value>, key: &str, value: Option<String>) {
    if let Some(v) = value {
        map.insert(key.to_string(), Value::String(v));
    }
}

fn parse_u64(v: &Value) -> Option<u64> {
    match v {
        Value::Number(n) => n.as_u64(),
        Value::String(s) => s.trim().parse::<u64>().ok(),
        _ => None,
    }
}

fn as_array(v: Option<&Value>) -> &[Value] {
    v.and_then(Value::as_array).map(Vec::as_slice).unwrap_or(&[])
}

fn now_date_string() -> String {
    jiff::ZonedDateTime::now().date().to_string()
}

// ── 玩家资料 ──

pub async fn fetch_profile(http: &Client, cookie: &str, uin: &str) -> Result<Value, ApiError> {
    let cmd = format!("cmd=visit&puin={uin}&kind=1");
    let raw = game_call(http, cookie, &cmd).await?;
    ensure_ok(&raw, "查询资料")?;
    if raw.get("baseinfo").is_none() && raw.get("name").is_none() && raw.get("uin").is_none() {
        let msg = msg_of(&raw);
        let message = if msg.is_empty() {
            "未找到该玩家".to_string()
        } else {
            format!("未找到该玩家：{msg}")
        };
        return Err(ApiError::new(404, "player_not_found", message));
    }
    Ok(build_profile(uin, &raw))
}

fn build_profile(uin: &str, raw: &Value) -> Value {
    let base = raw.get("baseinfo").unwrap_or(&Value::Null);
    let mut s = Map::new();

    let uid = field_string(raw, &["uin"]).unwrap_or_else(|| uin.to_string());
    s.insert("uin".to_string(), Value::String(uid));
    insert_scalar(
        &mut s,
        "name",
        field_string(base, &["name"]).or_else(|| field_string(raw, &["name"])),
    );
    for (key, path) in [
        ("lilian", ["lilian"]),
        ("sex", ["sex"]),
        ("sect", ["sect"]),
        ("server", ["sever"]),
        ("hp", ["hp"]),
        ("strong", ["strong"]),
        ("minjie", ["minjie"]),
        ("speed", ["speed"]),
        ("energy", ["energy"]),
        ("exp", ["exp"]),
        ("maxexp", ["maxexp"]),
        ("beginexp", ["beginexp"]),
        ("title", ["showtitlename"]),
        ("title_id", ["showtitle"]),
    ] {
        insert_scalar(&mut s, key, field_string(base, &path));
    }
    if let Some(sex) = s.get("sex").and_then(Value::as_str) {
        let sex_text = match sex {
            "1" => Some("男"),
            "2" => Some("女"),
            _ => None,
        };
        insert_scalar(&mut s, "sex_text", sex_text.map(str::to_string));
    }

    let partner = field_string(raw, &["marry", "partername"]);
    let partner_uin = field_string(raw, &["marry", "parternuin"]);
    if partner.is_some() || partner_uin.is_some() {
        insert_scalar(&mut s, "partner", partner);
        insert_scalar(&mut s, "partner_uin", partner_uin);
        insert_scalar(
            &mut s,
            "marriage_title",
            field_string(raw, &["marry", "title"]),
        );
    }
    if let Some(shifu) = raw.get("shifu").filter(|v| v.is_object() && !v.as_object().is_some_and(Map::is_empty)) {
        insert_scalar(&mut s, "shifu_name", field_string(shifu, &["name"]));
        insert_scalar(&mut s, "shifu_uin", field_string(shifu, &["uin"]));
    }
    if let Some(tudi) = raw.get("tudi").and_then(Value::as_array) {
        s.insert("tudi_count".to_string(), json!(tudi.len()));
    }
    if let Some(badges) = raw.get("badges").and_then(Value::as_array) {
        s.insert("badge_count".to_string(), json!(badges.len()));
    }

    let summary = Value::Object(s);
    let text = profile_text(&summary);
    json!({
        "uin": uin,
        "summary": summary,
        "profile": raw,
        "text": text,
    })
}

fn summary_str(summary: &Value, key: &str) -> String {
    summary
        .get(key)
        .and_then(scalar_string)
        .unwrap_or_default()
}

fn profile_text(summary: &Value) -> String {
    let name = summary_str(summary, "name");
    let uin = summary_str(summary, "uin");
    let mut lines = Vec::new();
    if name.is_empty() {
        lines.push(format!("【大乐斗资料】QQ {uin}"));
    } else {
        lines.push(format!("【大乐斗资料】{name}（QQ {uin}）"));
    }

    let mut line1 = Vec::new();
    let title = summary_str(summary, "title");
    if !title.is_empty() {
        line1.push(format!("称号：{title}"));
    }
    let sex_text = summary_str(summary, "sex_text");
    let sex = summary_str(summary, "sex");
    if !sex_text.is_empty() {
        line1.push(format!("性别：{sex_text}"));
    } else if !sex.is_empty() {
        line1.push(format!("性别：{sex}"));
    }
    let lilian = summary_str(summary, "lilian");
    if !lilian.is_empty() {
        line1.push(format!("历练：{lilian}"));
    }
    if !line1.is_empty() {
        lines.push(line1.join(" ｜ "));
    }

    let mut line2 = Vec::new();
    for (key, label) in [("hp", "生命"), ("strong", "力量"), ("minjie", "敏捷"), ("speed", "速度")] {
        let v = summary_str(summary, key);
        if !v.is_empty() {
            line2.push(format!("{label}：{v}"));
        }
    }
    if !line2.is_empty() {
        lines.push(line2.join(" ｜ "));
    }

    let mut line3 = Vec::new();
    let exp = summary_str(summary, "exp");
    let maxexp = summary_str(summary, "maxexp");
    if !exp.is_empty() {
        if !maxexp.is_empty() {
            line3.push(format!("经验：{exp}/{maxexp}"));
        } else {
            line3.push(format!("经验：{exp}"));
        }
    }
    let energy = summary_str(summary, "energy");
    if !energy.is_empty() {
        line3.push(format!("体力：{energy}"));
    }
    let sect = summary_str(summary, "sect");
    if !sect.is_empty() {
        line3.push(format!("门派：{sect}"));
    }
    if !line3.is_empty() {
        lines.push(line3.join(" ｜ "));
    }

    let partner = summary_str(summary, "partner");
    let partner_uin = summary_str(summary, "partner_uin");
    if !partner.is_empty() || !partner_uin.is_empty() {
        let mut parts = Vec::new();
        if !partner.is_empty() {
            parts.push(partner);
        }
        if !partner_uin.is_empty() {
            parts.push(format!("QQ {partner_uin}"));
        }
        let mut line = format!("夫妻：{}", parts.join(" "));
        let mt = summary_str(summary, "marriage_title");
        if !mt.is_empty() {
            line.push_str(&format!("（{mt}）"));
        }
        lines.push(line);
    }

    if let Some(n) = summary.get("tudi_count").and_then(Value::as_u64) {
        lines.push(format!("徒弟：{n} 人"));
    }
    if let Some(n) = summary.get("badge_count").and_then(Value::as_u64) {
        lines.push(format!("徽章：{n} 枚"));
    }
    lines.join("\n")
}

// ── 今日活跃度 ──

pub async fn fetch_activity(http: &Client, cookie: &str, qq: &str) -> Result<Value, ApiError> {
    let raw = game_call(http, cookie, "cmd=liveness").await?;
    ensure_ok(&raw, "查询活跃度")?;
    Ok(build_activity(qq, &raw))
}

fn build_activity(qq: &str, raw: &Value) -> Value {
    let liveness_raw = raw.get("liveness").and_then(scalar_string);
    let score_text = liveness_raw
        .as_deref()
        .map(leading_digits)
        .unwrap_or_default();
    let score = score_text.parse::<u64>().ok();

    let mut counters = Map::new();
    if let Some(obj) = raw.as_object() {
        for (key, value) in obj {
            if matches!(key.as_str(), "result" | "msg" | "liveness") {
                continue;
            }
            match value {
                Value::String(s) => {
                    counters.insert(key.clone(), Value::String(s.clone()));
                }
                Value::Number(n) => {
                    counters.insert(key.clone(), Value::Number(n.clone()));
                }
                Value::Bool(b) => {
                    counters.insert(key.clone(), Value::Bool(*b));
                }
                _ => {}
            }
        }
    }

    let mut text = format!("【今日活跃度】QQ {qq}\n");
    if let Some(s) = &liveness_raw {
        let score_display = if score_text.is_empty() { s.clone() } else { score_text.clone() };
        text.push_str(&format!("活跃度：{score_display}（原始：{s}）"));
    } else {
        text.push_str("活跃度：未知");
    }
    if let Some(fights) = counters.get("fights").and_then(scalar_string) {
        text.push_str(&format!("\n乐斗次数：{fights}"));
    }
    let date = now_date_string();
    json!({
        "account": qq,
        "date": date,
        "score": score,
        "score_text": score_text,
        "liveness_raw": liveness_raw,
        "counters": Value::Object(counters),
        "raw": raw,
        "text": text,
    })
}

fn leading_digits(s: &str) -> String {
    s.trim()
        .chars()
        .take_while(char::is_ascii_digit)
        .collect::<String>()
}

// ── 背包 / 材料库存 ──

pub async fn fetch_materials(
    http: &Client,
    cookie: &str,
    qq: &str,
    filter: Option<&str>,
) -> Result<Value, ApiError> {
    let cmd = format!("cmd=view&kind=0&sub=2&type=4&selfuin={qq}");
    let raw = game_call(http, cookie, &cmd).await?;
    ensure_ok(&raw, "查询材料库存")?;
    Ok(build_materials(qq, &raw, filter))
}

fn build_materials(qq: &str, raw: &Value, filter: Option<&str>) -> Value {
    let needle = filter.map(|f| f.trim().to_lowercase()).filter(|f| !f.is_empty());
    let bag = as_array(raw.get("bag"));
    let mut items = Vec::new();
    let mut counts: BTreeMap<String, u64> = BTreeMap::new();
    let mut total_kinds = 0usize;

    for entry in bag {
        let name = match entry.get("name") {
            Some(v) => decode_entities(v.as_str().unwrap_or("").trim()),
            None => String::new(),
        };
        let num = entry.get("num").and_then(parse_u64).unwrap_or(0);
        if num == 0 || name.is_empty() {
            continue;
        }
        let desc = entry
            .get("desc")
            .and_then(Value::as_str)
            .map(|s| decode_entities(s.trim()));
        if let Some(needle) = &needle
            && !name.to_lowercase().contains(needle)
        {
            continue;
        }
        total_kinds += 1;
        *counts.entry(name.clone()).or_insert(0) += num;
        let mut item = Map::new();
        item.insert("name".to_string(), Value::String(name));
        item.insert("num".to_string(), json!(num));
        insert_scalar(&mut item, "id", field_string(entry, &["id"]));
        insert_scalar(&mut item, "desc", desc);
        insert_scalar(&mut item, "storage", field_string(entry, &["storage"]));
        items.push(Value::Object(item));
    }

    let mut counts_json = Map::new();
    for (name, num) in &counts {
        counts_json.insert(name.clone(), json!(num));
    }

    let mut text = format!("【材料库存】QQ {qq}");
    if let Some(f) = filter.map(str::trim).filter(|f| !f.is_empty()) {
        text.push_str(&format!("（筛选：{f}）"));
    }
    if items.is_empty() {
        text.push_str("\n暂无匹配材料");
    } else {
        text.push_str(&format!("\n共 {} 种：", counts.len()));
        for (name, num) in counts.iter().take(15) {
            text.push_str(&format!("\n- {name} × {num}"));
        }
        if counts.len() > 15 {
            text.push_str(&format!("\n…等 {} 种", counts.len()));
        }
    }

    json!({
        "account": qq,
        "filter": filter.map(str::trim).filter(|f| !f.is_empty()),
        "count": total_kinds,
        "items": items,
        "counts": Value::Object(counts_json),
        "text": text,
    })
}

// ── 乐斗记录 / 动态 / 已保存录像 ──

fn record_label(kind: &str) -> Result<&'static str, ApiError> {
    LOCK_RECORD_LABELS
        .iter()
        .find(|(k, _)| *k == kind)
        .map(|(_, label)| *label)
        .ok_or_else(|| {
            ApiError::new(
                400,
                "invalid_param",
                "type 仅支持 ledou、match、wulin、ascend、dream、abyss、saved",
            )
        })
}

pub async fn fetch_records(
    http: &Client,
    cookie: &str,
    account: &str,
    kind: &str,
    limit: usize,
    offset: usize,
) -> Result<Value, ApiError> {
    let _ = record_label(kind)?;
    let cmd = match kind {
        "ledou" => format!("cmd=view&kind=2&sub=1&selfuin={account}"),
        "match" => format!("cmd=view&kind=2&sub=2&selfuin={account}"),
        "wulin" => "cmd=showwulinmsg&type=0".to_string(),
        "ascend" => "cmd=ascendheaven&op=showfeeds".to_string(),
        "dream" => "cmd=jianghudream&op=view_feeds".to_string(),
        "abyss" => "cmd=abyss_tide&op=showfeeds".to_string(),
        "saved" => "cmd=viewlist".to_string(),
        _ => unreachable!("record_label 已校验 kind"),
    };
    let raw = game_call(http, cookie, &cmd).await?;
    ensure_ok(&raw, "查询记录")?;
    Ok(build_records(account, kind, &raw, limit, offset))
}

fn build_records(account: &str, kind: &str, raw: &Value, limit: usize, offset: usize) -> Value {
    let label = record_label(kind).unwrap_or("记录");
    let source = if kind == "saved" {
        as_array(raw.get("list"))
    } else {
        as_array(raw.get("info"))
    };
    let total = source.len();
    let start = offset.min(total);
    let end = (start + limit).min(total);
    let mut items = Vec::new();
    let mut lines = Vec::new();

    for entry in &source[start..end] {
        if kind == "saved" {
            let id = field_string(entry, &["id"]).unwrap_or_default();
            let src_uin = field_string(entry, &["srcuin"]).unwrap_or_default();
            let dst_uin = field_string(entry, &["dstuin"]).unwrap_or_default();
            let src_name = entry
                .get("srcname")
                .and_then(Value::as_str)
                .map(decode_entities)
                .unwrap_or_default();
            let dst_name = entry
                .get("dstname")
                .and_then(Value::as_str)
                .map(decode_entities)
                .unwrap_or_default();
            let win = field_string(entry, &["win"]).unwrap_or_default();
            let src_win = !win.is_empty() && win == src_uin;
            let winner = if src_win { &src_name } else { &dst_name };
            lines.push(format!(
                "{} {} vs {} 胜者：{}",
                field_string(entry, &["time"]).unwrap_or_default(),
                if src_name.is_empty() { &src_uin } else { &src_name },
                if dst_name.is_empty() { &dst_uin } else { &dst_name },
                if winner.is_empty() { "未知" } else { winner.as_str() },
            ));
            let replay_id = if id.is_empty() { None } else { Some(id.clone()) };
            items.push(json!({
                "pos": entry.get("pos").cloned().unwrap_or(Value::Null),
                "id": id,
                "replay_id": replay_id,
                "time": field_string(entry, &["time"]),
                "src_uin": src_uin,
                "src_name": src_name,
                "dst_uin": dst_uin,
                "dst_name": dst_name,
                "win": win,
                "src_win": src_win,
                "playable": !field_string(entry, &["id"]).unwrap_or_default().is_empty(),
            }));
        } else {
            let url = field_string(entry, &["url"]).unwrap_or_default();
            let ta = field_string(entry, &["ta"]).unwrap_or_default();
            let winflag = field_string(entry, &["winflag"]).unwrap_or_default();
            let win = match winflag.as_str() {
                "1" => "胜",
                "2" => "负",
                _ => "",
            };
            let pname = entry
                .get("pname")
                .and_then(Value::as_str)
                .map(decode_entities)
                .unwrap_or_default();
            let desc = entry
                .get("desc")
                .and_then(Value::as_str)
                .map(|s| decode_entities(s.trim()))
                .unwrap_or_default();
            let playable = !url.is_empty() && ta != "0" && ta != "6";
            // 动态类记录的回放 ID 是 url 字段（形如 `<uin>_<ta>_<rep>`），`id` 只是记录 ID
            let replay_id = if playable { Some(url.clone()) } else { None };
            let mut line = format!(
                "{} {}",
                field_string(entry, &["time"]).unwrap_or_default(),
                if pname.is_empty() { "未知玩家".to_string() } else { pname.clone() }
            );
            if !win.is_empty() {
                line.push_str(&format!(" {win}"));
            }
            if !desc.is_empty() {
                line.push(' ');
                line.push_str(&desc);
            }
            lines.push(line);
            items.push(json!({
                "id": field_string(entry, &["id"]),
                "replay_id": replay_id,
                "uin": field_string(entry, &["puin"]),
                "name": pname,
                "faceid": field_string(entry, &["faceid"]),
                "desc": desc,
                "time": field_string(entry, &["time"]),
                "url": url,
                "ta": ta,
                "winflag": winflag,
                "playable": playable,
                "msg": entry.get("msg").and_then(Value::as_str).map(decode_entities),
            }));
        }
    }

    let shown = items.len();
    let mut text = format!("【{label}】QQ {account}\n共 {total} 条");
    if shown > 0 {
        text.push_str(&format!("（显示第 {}–{} 条）", start + 1, end));
    }
    if lines.is_empty() {
        text.push_str("\n暂无记录");
    } else {
        for line in lines.iter().take(10) {
            text.push('\n');
            text.push_str("- ");
            text.push_str(&truncate_chars(line, 80));
        }
        if shown > 10 {
            text.push_str(&format!("\n…其余 {} 条请通过 offset 分页查看", shown - 10));
        }
    }

    json!({
        "account": account,
        "type": kind,
        "total": total,
        "offset": start,
        "limit": limit,
        "count": shown,
        "items": items,
        "text": text,
    })
}

fn truncate_chars(s: &str, max: usize) -> String {
    if s.chars().count() <= max {
        return s.to_string();
    }
    let mut out: String = s.chars().take(max).collect();
    out.push('…');
    out
}

// ── 武林大会 ──

pub async fn fetch_wulin(
    http: &Client,
    cookie: &str,
    op: &str,
    level: Option<&str>,
    id: Option<&str>,
) -> Result<Value, ApiError> {
    match op {
        "groups" => {
            let cmd = match level {
                None | Some("0") => "cmd=showwulin".to_string(),
                Some(l @ ("1" | "5")) => format!("cmd=showwulin&level={l}"),
                Some(_) => {
                    return Err(ApiError::new(
                        400,
                        "invalid_param",
                        "level 仅支持 0、1、5",
                    ));
                }
            };
            let raw = game_call(http, cookie, &cmd).await?;
            ensure_ok(&raw, "查询武林大会")?;
            Ok(build_wulin_groups(&raw))
        }
        "bracket" => {
            let id = id.ok_or_else(|| ApiError::new(400, "invalid_param", "缺少参数 id"))?;
            if !is_valid_bracket_id(id) {
                return Err(ApiError::new(400, "invalid_param", "id 格式不正确"));
            }
            let cmd = format!("cmd=topsixteen&id={id}");
            let raw = game_call(http, cookie, &cmd).await?;
            ensure_ok(&raw, "查询八强赛况")?;
            Ok(build_wulin_bracket(id, &raw))
        }
        _ => Err(ApiError::new(
            400,
            "invalid_param",
            "op 仅支持 groups、bracket",
        )),
    }
}

fn build_wulin_groups(raw: &Value) -> Value {
    let mut groups = Vec::new();
    let mut lines = Vec::new();
    for (idx, entry) in as_array(raw.get("info")).iter().enumerate() {
        let label = if idx == 5 {
            "总冠军".to_string()
        } else {
            format!("赛区 {}", idx + 1)
        };
        let champion = entry
            .get("champion")
            .and_then(Value::as_str)
            .map(decode_entities)
            .unwrap_or_default();
        let now = field_string(entry, &["now"]).unwrap_or_default();
        let max = field_string(entry, &["max"]).unwrap_or_default();
        let champion_display = if champion.is_empty() {
            "未产生".to_string()
        } else {
            champion.clone()
        };
        if max.is_empty() && now.is_empty() && id_string_missing(entry) {
            lines.push(format!("{label}：{champion_display}"));
        } else if max.is_empty() {
            lines.push(format!("{label}：{now}（冠军：{champion_display}）"));
        } else {
            lines.push(format!("{label}：{now}/{max}（冠军：{champion_display}）"));
        }
        groups.push(json!({
            "index": idx,
            "label": label,
            "id": field_string(entry, &["id"]),
            "now": now,
            "max": max,
            "champion": champion,
        }));
    }

    let period = field_string(raw, &["period"]);
    let title = field_string(raw, &["title"]);
    let joinground = field_string(raw, &["joinground"]);
    let mut header = String::from("【武林大会】");
    if let Some(p) = &period {
        header.push_str(&format!("第 {p} 期"));
    }
    if let Some(t) = &title {
        if !period.is_some() {
            header.push(' ');
        }
        header.push_str(&format!(" ｜ {t}"));
    }
    let mut text = header;
    if let Some(j) = &joinground {
        text.push_str(&format!("\n已报名：{j}"));
    }
    for line in &lines {
        text.push('\n');
        text.push_str(line);
    }
    if lines.is_empty() {
        text.push_str("\n暂无分组信息");
    }

    let mut data = Map::new();
    data.insert("op".to_string(), Value::String("groups".to_string()));
    insert_scalar(&mut data, "period", period);
    insert_scalar(&mut data, "title", title);
    insert_scalar(&mut data, "score", field_string(raw, &["score"]));
    insert_scalar(&mut data, "joinground", joinground);
    insert_scalar(&mut data, "apply", field_string(raw, &["apply"]));
    insert_scalar(&mut data, "join", field_string(raw, &["join"]));
    data.insert("groups".to_string(), Value::Array(groups));
    data.insert("text".to_string(), Value::String(text));
    Value::Object(data)
}

fn id_string_missing(entry: &Value) -> bool {
    field_string(entry, &["id"]).is_none()
}

fn build_wulin_bracket(id: &str, raw: &Value) -> Value {
    const ROUNDS: &[&str] = &["8强", "4强", "半决赛", "决赛"];
    let mut stages = Vec::new();
    let mut replays = Vec::new();
    let mut lines = Vec::new();

    for (stage_idx, stage_value) in as_array(raw.get("info")).iter().enumerate() {
        let round = ROUNDS.get(stage_idx).copied().unwrap_or("后续轮次");
        let mut players = Vec::new();
        let mut names = Vec::new();
        for player in stage_value.as_array().map(Vec::as_slice).unwrap_or(&[]) {
            let rep = field_string(player, &["rep"]).unwrap_or_default();
            let name = player
                .get("name")
                .and_then(Value::as_str)
                .map(decode_entities)
                .unwrap_or_default();
            let uin = field_string(player, &["uin"]).unwrap_or_default();
            names.push(if name.is_empty() {
                uin.clone()
            } else {
                name.clone()
            });
            if !rep.is_empty() {
                replays.push(json!({
                    "rep": rep,
                    "name": name,
                    "uin": uin,
                    "round": round,
                }));
            }
            players.push(json!({
                "rep": rep,
                "name": name,
                "uin": uin,
            }));
        }
        if !names.is_empty() {
            lines.push(format!("{round}：{}", names.join("、")));
        }
        stages.push(json!({
            "stage": stage_idx + 1,
            "round": round,
            "players": players,
        }));
    }

    let groundname = field_string(raw, &["groundname"]);
    let mut text = format!("【武林大会八强赛况】{id}");
    if let Some(g) = &groundname {
        text.push_str(&format!("（{g}）"));
    }
    if lines.is_empty() {
        text.push_str("\n暂无对阵信息");
    } else {
        for line in lines {
            text.push('\n');
            text.push_str(&line);
        }
    }
    text.push_str(&format!("\n可回放对局：{} 场", replays.len()));

    let mut data = Map::new();
    data.insert("op".to_string(), Value::String("bracket".to_string()));
    data.insert("id".to_string(), Value::String(id.to_string()));
    insert_scalar(&mut data, "groundname", groundname);
    data.insert("stages".to_string(), Value::Array(stages));
    data.insert("replays".to_string(), Value::Array(replays));
    data.insert("text".to_string(), Value::String(text));
    Value::Object(data)
}

// ── 战斗回放 ──

fn replay_cmd(source: &str, id: &str) -> Option<String> {
    match source {
        "viewother" => Some(format!("cmd=viewother&id={id}")),
        "wulinrep" => Some(format!("cmd=showwulinrep&id={id}")),
        "toprep" => Some(format!("cmd=viewtoprep&id={id}")),
        "ascend" => Some(format!("cmd=ascendheaven&op=view_my_replay&id={id}")),
        "dream" => Some(format!("cmd=jianghudream&op=view_my_replay&id={id}")),
        "abyss" => Some(format!("cmd=abyss_tide&op=view_my_replay&id={id}")),
        "knight" => Some(format!("cmd=knightfight&op=view_replay&id={id}")),
        "throne" => Some(format!("cmd=thronesbattle&op=showreplay&repid={id}")),
        "couple" => Some(format!("cmd=couplefight&subtype=6&id={id}")),
        _ => None,
    }
}

/// `auto` 模式下的来源尝试顺序：回放 ID 通常形如 `<uin>_<ta>_<rep>`，
/// 可按 `ta` 段优先命中对应来源，其余来源作为兜底。
fn auto_chain_for(id: &str) -> Vec<&'static str> {
    let ta = id.split('_').nth(1).unwrap_or("");
    let prefix: &[&'static str] = match ta {
        "4" | "5" => &["wulinrep", "viewother"],
        "38" | "39" => &["ascend", "viewother", "wulinrep"],
        "40" => &["abyss", "viewother", "wulinrep"],
        "34" => &["dream", "viewother", "wulinrep"],
        _ => &[],
    };
    let mut chain: Vec<&'static str> = prefix.to_vec();
    for src in AUTO_REPLAY_CHAIN {
        if !chain.contains(src) {
            chain.push(src);
        }
    }
    chain
}

fn is_busy_reply(code: &str, msg: &str) -> bool {
    code == "-2" || msg.contains("系统繁忙") || msg.contains("繁忙")
}

pub async fn fetch_replay(
    http: &Client,
    cookie: &str,
    id: &str,
    source: &str,
) -> Result<Value, ApiError> {
    if !is_valid_replay_id(id) {
        return Err(ApiError::new(400, "invalid_param", "回放 id 格式不正确"));
    }
    if !REPLAY_SOURCES.contains(&source) {
        return Err(ApiError::new(
            400,
            "invalid_param",
            "type 仅支持 auto、viewother、wulinrep、toprep、ascend、dream、abyss、couple、knight、throne",
        ));
    }

    let chain: Vec<&str> = if source == "auto" {
        auto_chain_for(id)
    } else if source == "viewother" {
        vec!["viewother"]
    } else {
        vec![source, "viewother"]
    };

    let client = DaLeDouClient::new(http, cookie);
    let mut specific_msg: Option<String> = None;
    let mut busy_msg: Option<String> = None;

    for src in chain {
        let Some(cmd) = replay_cmd(src, id) else {
            continue;
        };
        match client.get(&cmd).await {
            Ok(data) => {
                let code = result_code(&data);
                let rep = data.get("string").and_then(Value::as_str).unwrap_or("");
                if (code.is_empty() || code == "0") && !rep.trim().is_empty() {
                    let repid = field_string(&data, &["repid"]).unwrap_or_else(|| id.to_string());
                    let battles = rep.matches("||").count() + 1;
                    let text = format!(
                        "【战斗回放】{repid}\n来源：{src}\n战斗场次：{battles}\n数据长度：{}",
                        rep.chars().count()
                    );
                    return Ok(json!({
                        "id": id,
                        "source": src,
                        "repid": repid,
                        "battles": battles,
                        "string": rep,
                        "text": text,
                    }));
                }
                let msg = msg_of(&data);
                let desc = if msg.is_empty() {
                    format!("{src} 返回码 {code}")
                } else {
                    msg
                };
                if is_busy_reply(&code, &desc) {
                    if busy_msg.is_none() {
                        busy_msg = Some(desc);
                    }
                } else if specific_msg.is_none() {
                    specific_msg = Some(desc);
                }
            }
            Err(err) => {
                let api_err = classify_error(&err);
                if api_err.code == "cookie_invalid" || api_err.code == "maintenance" {
                    return Err(api_err);
                }
                if specific_msg.is_none() {
                    specific_msg = Some(api_err.message);
                }
            }
        }
    }

    let message = match specific_msg.or(busy_msg) {
        Some(msg) => format!("读取回放失败：{msg}"),
        None => "回放不存在或已过期".to_string(),
    };
    Err(ApiError::new(502, "replay_unavailable", message))
}

// ── 任务日志（本地文件） ──

pub fn build_logs(
    paths: &Paths,
    account: &str,
    date: Option<&str>,
    limit: usize,
) -> Result<Value, ApiError> {
    let date = match date {
        Some(d) => {
            if !is_valid_date(d) {
                return Err(ApiError::new(
                    400,
                    "invalid_param",
                    "date 必须为 YYYY-MM-DD 格式的有效日期",
                ));
            }
            d.to_string()
        }
        None => now_date_string(),
    };
    let path = paths
        .logs_dir()
        .join(account)
        .join(format!("{date}.log"));
    let content = match fs::read(&path) {
        Ok(bytes) => String::from_utf8_lossy(&bytes).into_owned(),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => String::new(),
        Err(e) => {
            return Err(ApiError::new(
                500,
                "internal_error",
                format!("读取日志失败：{e}"),
            ));
        }
    };
    let all: Vec<&str> = content
        .lines()
        .map(str::trim_end)
        .filter(|line| !line.trim().is_empty())
        .collect();
    let total = all.len();
    let start = total.saturating_sub(limit);
    let lines: Vec<String> = all[start..].iter().map(|s| (*s).to_string()).collect();

    let mut text = format!("【任务日志】QQ {account} {date}");
    if lines.is_empty() {
        text.push_str("\n暂无日志");
    } else {
        text.push_str(&format!("（共 {total} 条，显示最近 {} 条）", lines.len()));
        for line in &lines {
            text.push('\n');
            text.push_str(line);
        }
    }

    Ok(json!({
        "account": account,
        "date": date,
        "total": total,
        "count": lines.len(),
        "lines": lines,
        "text": text,
    }))
}

/// 供健康检查/测试使用：判断路径是否像日志文件（避免误用）
#[allow(dead_code)]
fn path_exists(path: &Path) -> bool {
    path.exists()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn qq_validation() {
        assert!(is_valid_qq("1364826576"));
        assert!(!is_valid_qq("1234"));
        assert!(!is_valid_qq("1234567890123"));
        assert!(!is_valid_qq("12345a"));
        assert!(!is_valid_qq(""));
        assert!(!is_valid_qq("../12345"));
    }

    #[test]
    fn replay_id_validation() {
        assert!(is_valid_replay_id("1364826576_3_7714891020404298805"));
        assert!(is_valid_replay_id("abc-DEF_123"));
        assert!(!is_valid_replay_id("ab"));
        assert!(!is_valid_replay_id("abc&cmd=x"));
        assert!(!is_valid_replay_id("abc/def"));
        assert!(!is_valid_replay_id(&"a".repeat(161)));
    }

    #[test]
    fn date_validation() {
        assert!(is_valid_date("2026-12-21"));
        assert!(!is_valid_date("2026-13-01"));
        assert!(!is_valid_date("2026-2-1"));
        assert!(!is_valid_date("2026-02-30"));
        assert!(!is_valid_date("../2026-1"));
    }

    #[test]
    fn entity_decoding() {
        assert_eq!(decode_entities("Queenie&#46;"), "Queenie.");
        assert_eq!(decode_entities("A &amp; B &lt;c&gt; &quot;d&quot; &#39;e&#39;"), "A & B <c> \"d\" 'e'");
        assert_eq!(decode_entities("&#x4e2d;&#25991;"), "中文");
        assert_eq!(decode_entities("a & b"), "a & b");
        assert_eq!(decode_entities("&unknown;"), "&unknown;");
        assert_eq!(decode_entities("plain"), "plain");
    }

    #[test]
    fn profile_summary_and_text() {
        let raw = json!({
            "uin": "1364826576",
            "result": "0",
            "baseinfo": {
                "sex": "1",
                "sect": "丐帮",
                "sever": "电信一区",
                "name": "不搭",
                "lilian": "77",
                "exp": "100",
                "maxexp": "200",
                "hp": "2406",
                "strong": "173",
                "minjie": "161",
                "speed": "280",
                "energy": "50",
                "showtitlename": "斗皇"
            },
            "marry": {"partername": "馒头。", "parternuin": "10001", "title": "金婚"},
            "tudi": [{"name": "a"}],
            "badges": [{"name": "b"}, {"name": "c"}],
            "shifu": {}
        });
        let built = build_profile("1364826576", &raw);
        let summary = &built["summary"];
        assert_eq!(summary["name"], "不搭");
        assert_eq!(summary["title"], "斗皇");
        assert_eq!(summary["sex_text"], "男");
        assert_eq!(summary["server"], "电信一区");
        assert_eq!(summary["partner"], "馒头。");
        assert_eq!(summary["marriage_title"], "金婚");
        assert_eq!(summary["tudi_count"], 1);
        assert_eq!(summary["badge_count"], 2);
        assert!(summary.get("shifu_name").is_none());
        let text = built["text"].as_str().unwrap_or("");
        assert!(text.contains("【大乐斗资料】不搭（QQ 1364826576）"));
        assert!(text.contains("称号：斗皇"));
        assert!(text.contains("夫妻：馒头。 QQ 10001（金婚）"));
        assert!(text.contains("徒弟：1 人"));
    }

    #[test]
    fn activity_score_parsing() {
        let raw = json!({
            "result": "0",
            "msg": "OK",
            "liveness": "70/65",
            "facLiveness": "19086/5520",
            "fights": "10",
            "fights_20": "1",
            "tasks": {"a": 1}
        });
        let built = build_activity("1364826576", &raw);
        assert_eq!(built["score"], 70);
        assert_eq!(built["score_text"], "70");
        assert_eq!(built["liveness_raw"], "70/65");
        assert_eq!(built["counters"]["fights"], "10");
        assert_eq!(built["counters"]["fights_20"], "1");
        assert!(built["counters"].get("liveness").is_none());
        assert!(built["counters"].get("result").is_none());
        assert!(built["counters"].get("tasks").is_none());
        assert!(built["text"].as_str().unwrap_or("").contains("活跃度：70"));
    }

    #[test]
    fn materials_filter_and_counts() {
        let raw = json!({
            "result": "0",
            "bag": [
                {"id": "1", "name": "炼气石", "num": "5", "desc": "x"},
                {"id": "2", "name": "炼气石", "num": 3, "desc": "y"},
                {"id": "3", "name": "还魂丹", "num": "2", "desc": "z"},
                {"id": "4", "name": "空材料", "num": "0", "desc": ""},
                {"id": "5", "name": "三彩水晶石", "num": "1", "desc": "用于三魂铭文"}
            ]
        });
        let built = build_materials("1364826576", &raw, None);
        assert_eq!(built["count"], 4);
        assert_eq!(built["counts"]["炼气石"], 8);
        assert_eq!(built["counts"]["还魂丹"], 2);

        let filtered = build_materials("1364826576", &raw, Some("炼气"));
        assert_eq!(filtered["count"], 2);
        assert_eq!(filtered["counts"]["炼气石"], 8);
        assert!(filtered["counts"].get("还魂丹").is_none());

        // 只按名称匹配：描述里含关键词但名称不含的不计入
        let by_desc = build_materials("1364826576", &raw, Some("三魂"));
        assert_eq!(by_desc["count"], 0);

        let none = build_materials("1364826576", &raw, Some("不存在"));
        assert_eq!(none["count"], 0);
        assert!(none["text"].as_str().unwrap_or("").contains("暂无匹配材料"));
    }

    #[test]
    fn records_normalization() {
        let raw = json!({
            "result": "0",
            "info": [
                {"id": "1", "puin": "123", "pname": "Queenie&#46;", "desc": "你赢了", "time": "12-20 10:00", "url": "u1", "ta": "26", "winflag": "1"},
                {"id": "2", "puin": "456", "pname": "B", "desc": "你输了", "time": "12-20 11:00", "url": "", "ta": "0", "winflag": "2"}
            ]
        });
        let built = build_records("1364826576", "ledou", &raw, 1, 0);
        assert_eq!(built["total"], 2);
        assert_eq!(built["count"], 1);
        assert_eq!(built["items"][0]["name"], "Queenie.");
        assert_eq!(built["items"][0]["playable"], true);
        assert_eq!(built["items"][0]["id"], "1");
        assert_eq!(built["items"][0]["replay_id"], "u1");
        assert!(built["text"].as_str().unwrap_or("").contains("【乐斗记录】"));

        let page2 = build_records("1364826576", "ledou", &raw, 10, 1);
        assert_eq!(page2["count"], 1);
        assert_eq!(page2["items"][0]["id"], "2");
        assert_eq!(page2["items"][0]["playable"], false);
        assert!(page2["items"][0]["replay_id"].is_null());
    }

    #[test]
    fn saved_records_normalization() {
        let raw = json!({
            "result": "0",
            "list": [
                {"pos": "1", "id": "r1", "time": "2026-12-03", "srcuin": "111", "srcname": "A", "dstuin": "222", "dstname": "B", "win": "111"}
            ]
        });
        let built = build_records("111", "saved", &raw, 20, 0);
        assert_eq!(built["count"], 1);
        assert_eq!(built["items"][0]["src_win"], true);
        assert_eq!(built["items"][0]["playable"], true);
        assert_eq!(built["items"][0]["replay_id"], "r1");
        assert!(built["text"].as_str().unwrap_or("").contains("胜者：A"));
    }

    #[test]
    fn wulin_groups_normalization() {
        let raw = json!({
            "result": "0",
            "period": "5710",
            "title": "斗皇2级",
            "score": "20757",
            "joinground": "已报80级以下华西赛区",
            "info": [
                {"id": "1", "now": "10", "max": "2048", "champion": ""},
                {"id": "2", "now": "0", "max": "2048", "champion": "A&#46;"}
            ]
        });
        let built = build_wulin_groups(&raw);
        assert_eq!(built["period"], "5710");
        assert_eq!(built["groups"][0]["label"], "赛区 1");
        assert_eq!(built["groups"][1]["champion"], "A.");
        assert!(built["text"].as_str().unwrap_or("").contains("【武林大会】第 5710 期"));
    }

    #[test]
    fn wulin_bracket_normalization() {
        let raw = json!({
            "result": "0",
            "groundname": "华西赛区",
            "info": [
                [{"rep": "r1", "name": "A&#46;", "uin": "1"}, {"rep": "", "name": "B", "uin": "2"}],
                [{"rep": "r2", "name": "A.", "uin": "1"}]
            ]
        });
        let built = build_wulin_bracket("14140105", &raw);
        assert_eq!(built["stages"][0]["round"], "8强");
        assert_eq!(built["stages"][1]["round"], "4强");
        assert_eq!(built["replays"].as_array().map(Vec::len), Some(2));
        assert_eq!(built["replays"][0]["rep"], "r1");
        assert!(built["text"].as_str().unwrap_or("").contains("可回放对局：2 场"));
    }

    #[test]
    fn replay_commands() {
        assert_eq!(replay_cmd("viewother", "abc").as_deref(), Some("cmd=viewother&id=abc"));
        assert_eq!(
            replay_cmd("throne", "abc").as_deref(),
            Some("cmd=thronesbattle&op=showreplay&repid=abc")
        );
        assert_eq!(replay_cmd("nope", "abc"), None);
        assert!(REPLAY_SOURCES.contains(&"auto"));
    }

    #[test]
    fn auto_chain_prefers_ta_source() {
        let chain = auto_chain_for("1364826576_4_123456");
        assert_eq!(chain[0], "wulinrep");
        assert_eq!(chain.len(), AUTO_REPLAY_CHAIN.len());

        let ascend = auto_chain_for("1364826576_39_123456");
        assert_eq!(ascend[0], "ascend");

        let abyss = auto_chain_for("1364826576_40_123456");
        assert_eq!(abyss[0], "abyss");

        let plain = auto_chain_for("1364826576_3_7714891020404298805");
        assert_eq!(plain, AUTO_REPLAY_CHAIN.to_vec());

        assert!(is_busy_reply("-2", "很抱歉，系统繁忙，请稍后再试!"));
        assert!(!is_busy_reply("-1", "很抱歉，你所观看的录像已被回收!"));
    }

    #[test]
    fn logs_reading() {
        let dir = tempfile::tempdir().unwrap();
        let paths = Paths::new_from(dir.path()).unwrap();
        let qq_dir = paths.logs_dir().join("1364826576");
        fs::create_dir_all(&qq_dir).unwrap();
        fs::write(
            qq_dir.join("2026-12-21.log"),
            "10:00:00 | 开始乐斗：完成\n11:00:00 | 开始任务：跳过\n\n",
        )
        .unwrap();

        let built = build_logs(&paths, "1364826576", Some("2026-12-21"), 1).unwrap();
        assert_eq!(built["total"], 2);
        assert_eq!(built["count"], 1);
        assert_eq!(built["lines"][0], "11:00:00 | 开始任务：跳过");
        assert!(built["text"].as_str().unwrap_or("").contains("显示最近 1 条"));

        let missing = build_logs(&paths, "1364826576", Some("2026-12-20"), 50).unwrap();
        assert_eq!(missing["count"], 0);
        assert!(missing["text"].as_str().unwrap_or("").contains("暂无日志"));

        assert!(build_logs(&paths, "1364826576", Some("bad-date"), 50).is_err());
    }
}

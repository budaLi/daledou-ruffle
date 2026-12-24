use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};
use std::sync::atomic::{AtomicBool, Ordering};

use ruffle_core::context::UpdateContext;
use ruffle_core::external::{ExternalInterfaceProvider, Value};
use serde_json::Value as JsonValue;

use crate::custom_event::RuffleEvent;
use crate::{EventSender, PlayerId};

struct PendingReplay {
    token: u64,
    record: JsonValue,
    replay_id: String,
}

struct ReplayState {
    /// True while a replay session is active: the player was (re)built for
    /// replays and dispatches them via `goToFight(record, id, true)`. The
    /// movie itself is an ordinary one — the old `a=replay` flashvar was
    /// removed because it disabled the SWF's result-screen close flow.
    mode: bool,
    /// True once the current replay movie reported `FightReady`.
    ready: bool,
    token: u64,
    pending: Option<PendingReplay>,
}

static REPLAY_STATE: Mutex<ReplayState> = Mutex::new(ReplayState {
    mode: false,
    ready: false,
    token: 0,
    pending: None,
});

/// Outcome of asking the host to play a replay.
pub(crate) struct ReplayDispatch {
    pub token: u64,
    pub record: JsonValue,
    pub replay_id: String,
    /// The player has to be rebuilt fresh before the first replay dispatch.
    pub reload: bool,
    /// The current replay movie is already ready; call `goToFight` right away.
    pub send_now: bool,
}

pub(crate) fn request_replay(record: JsonValue, replay_id: String) -> ReplayDispatch {
    let mut state = REPLAY_STATE.lock().unwrap_or_else(|error| error.into_inner());
    state.token += 1;
    let token = state.token;
    let reload = !state.mode;
    let send_now = state.mode && state.ready;
    if reload {
        state.mode = true;
        state.ready = false;
    }
    if send_now {
        state.pending = None;
    } else {
        state.pending = Some(PendingReplay {
            token,
            record: record.clone(),
            replay_id: replay_id.clone(),
        });
    }
    ReplayDispatch {
        token,
        record,
        replay_id,
        reload,
        send_now,
    }
}

/// Called when the SWF reports `FightReady`; returns any pending replay that
/// should be dispatched to the freshly ready movie.
pub(crate) fn replay_movie_ready() -> Option<(JsonValue, String)> {
    let mut state = REPLAY_STATE.lock().unwrap_or_else(|error| error.into_inner());
    if !state.mode {
        return None;
    }
    state.ready = true;
    state
        .pending
        .take()
        .map(|pending| (pending.record, pending.replay_id))
}

/// Safety net: take the pending replay matching `token` if `FightReady` never came.
pub(crate) fn take_pending_replay(token: u64) -> Option<(JsonValue, String)> {
    let mut state = REPLAY_STATE.lock().unwrap_or_else(|error| error.into_inner());
    match state.pending.take() {
        Some(pending) if pending.token == token => Some((pending.record, pending.replay_id)),
        other => {
            state.pending = other;
            None
        }
    }
}

/// Leave replay mode; returns true when the player should be rebuilt outside
/// of a replay session.
pub(crate) fn exit_replay() -> bool {
    let mut state = REPLAY_STATE.lock().unwrap_or_else(|error| error.into_inner());
    let was_replaying = state.mode;
    state.mode = false;
    state.ready = false;
    state.pending = None;
    state.token += 1;
    was_replaying
}

/// Last known account currency, kept so it can be re-sent every time the SWF
/// reports `FightReady` (the SWF re-creates its waiting UI with an authored
/// placeholder value such as `01213456789`, and nothing else ever updates it).
#[derive(Clone, Default)]
struct CurrencySnapshot {
    doudou: Option<f64>,
    doubi: Option<f64>,
    gooseb: Option<String>,
}

impl CurrencySnapshot {
    fn is_empty(&self) -> bool {
        self.doudou.is_none() && self.doubi.is_none() && self.gooseb.is_none()
    }

    fn dispatch(&self, sender: &EventSender, player_id: PlayerId) {
        if let Some(value) = self.doudou {
            sender.send(RuffleEvent::ExternalCallback {
                player_id,
                name: "setScore".to_string(),
                args: vec![Value::Number(value)],
            });
        }
        if let Some(value) = self.doubi {
            sender.send(RuffleEvent::ExternalCallback {
                player_id,
                name: "setDoubi".to_string(),
                args: vec![Value::Number(value)],
            });
        }
        if let Some(value) = self.gooseb.as_ref() {
            sender.send(RuffleEvent::ExternalCallback {
                player_id,
                name: "setPetCoin".to_string(),
                args: vec![Value::String(value.clone())],
            });
        }
    }
}

pub struct DldExternalInterface {
    cookie: Arc<String>,
    sender: EventSender,
    player_id: PlayerId,
    client: reqwest::Client,
    currency_loaded: Arc<AtomicBool>,
    currency_cache: Arc<Mutex<Option<CurrencySnapshot>>>,
    cookie_overrides: Mutex<BTreeMap<String, String>>,
}

impl DldExternalInterface {
    pub fn new(cookie: String, sender: EventSender, player_id: PlayerId) -> Self {
        Self {
            cookie: Arc::new(cookie),
            sender,
            player_id,
            currency_loaded: Arc::new(AtomicBool::new(false)),
            currency_cache: Arc::new(Mutex::new(None)),
            cookie_overrides: Mutex::new(BTreeMap::new()),
            client: reqwest::Client::builder()
                .user_agent(
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) \
                     AppleWebKit/537.36 (KHTML, like Gecko) \
                     Chrome/144.0.0.0 Safari/537.36",
                )
                .build()
                .expect("DLD HTTP client must build"),
        }
    }

    fn cookie_value(&self, name: &str) -> String {
        if let Some(value) = self
            .cookie_overrides
            .lock()
            .ok()
            .and_then(|values| values.get(name).cloned())
        {
            return value;
        }
        for item in self.cookie.split(';') {
            let item = item.trim();
            if let Some(value) = item.strip_prefix(&format!("{name}=")) {
                return value.to_string();
            }
        }
        String::new()
    }

    fn request_url(&self, method: &str, args: &[Value]) -> Value {
        let Some(Value::String(target)) = args.first() else {
            log::warn!("FlashURLLoader called without a URL");
            return Value::Bool(false);
        };
        let target = normalize_url(target);
        let time = args.get(1).cloned().unwrap_or(Value::Undefined);
        let client = self.client.clone();
        let cookie = self.request_cookie();
        let sender = self.sender.clone();
        let player_id = self.player_id;
        let target_for_log = request_log_label(&target);
        log::info!("{} -> {}", method, target_for_log);

        tokio::spawn(async move {
            let mut request = client
                .get(&target)
                .header("Referer", "https://fight.pet.qq.com/newindex.html")
                .header("Accept", "application/json, text/javascript, */*; q=0.01");
            if !cookie.is_empty() {
                request = request.header("Cookie", cookie);
            }
            let value = match request.send().await {
                Ok(response) => {
                    let status = response.status();
                    match response.bytes().await {
                        Ok(bytes) => {
                            let (text, _, _) = encoding_rs::GBK.decode(&bytes);
                            let text = text.trim().trim_start_matches('\u{feff}');
                            log::info!(
                                "FlashURLLoader {} status={} bytes={}",
                                target_for_log,
                                status,
                                bytes.len()
                            );
                            match serde_json::from_str::<JsonValue>(text) {
                                Ok(json) => json_to_external(json),
                                Err(error) => {
                                    log::warn!(
                                        "FlashURLLoader JSON failed for {}: {}",
                                        target_for_log,
                                        error
                                    );
                                    Value::String(text.to_string())
                                }
                            }
                        }
                        Err(error) => {
                            log::warn!("FlashURLLoader body failed: {}", error);
                            Value::Undefined
                        }
                    }
                }
                Err(error) => {
                    log::warn!("FlashURLLoader request failed: {}", error);
                    Value::Undefined
                }
            };
            sender.send(RuffleEvent::ExternalCallback {
                player_id,
                name: "OnFlashURLLoader".to_string(),
                args: vec![value, time],
            });
        });

        Value::Bool(true)
    }
}

impl ExternalInterfaceProvider for DldExternalInterface {
    fn call_method(
        &self,
        _context: &mut UpdateContext<'_>,
        name: &str,
        args: &[Value],
    ) -> Value {
        match name {
            "getCookie" => match args.first() {
                Some(Value::String(cookie_name)) => match cookie_name.as_str() {
                    "chrometag" => Value::String("1".to_string()),
                    "wherefrom" => Value::String("31".to_string()),
                    "frompage" => Value::String("1".to_string()),
                    _ => Value::String(self.cookie_value(cookie_name)),
                },
                _ => Value::Undefined,
            },
            "setCookie" => {
                if let (Some(Value::String(name)), Some(Value::String(value))) =
                    (args.first(), args.get(1))
                {
                    if let Ok(mut values) = self.cookie_overrides.lock() {
                        values.insert(name.clone(), value.clone());
                    }
                }
                Value::Bool(true)
            }
            "eval" => match args.first() {
                Some(Value::String(expression)) if expression == "window.location.href" => {
                    Value::String(self.page_url())
                }
                Some(Value::String(_)) => {
                    log::warn!("Unsupported ExternalInterface eval expression");
                    Value::Null
                }
                _ => Value::Null,
            },
            "console.log" => Value::Null,
            "swfhand_Obj.weaponpanel" => Value::String("dld-native-weapon-panel".to_string()),
            "swfhand_Obj.weaponshow" | "swfhand_Obj.weaponhide" => Value::Null,
            "setVelocimetry" | "pgvSendClick" => Value::Null,
            "mustdone" => self.open_web_page(
                "mustdone",
                "今日必做",
                "https://fight.pet.qq.com/newindex.html?wherefrom=31",
            ),
            "FightReady" => {
                // The SWF has just rebuilt its waiting UI, which displays the
                // authored placeholder until `setScore` lands. Re-apply the
                // last known values synchronously, then refresh them.
                self.dispatch_cached_currency();
                self.refresh_account_currency();
                if let Some((record, replay_id)) = replay_movie_ready() {
                    self.sender.send(RuffleEvent::HostCallback {
                        name: "goToFight".to_string(),
                        args: vec![
                            json_to_external(record),
                            Value::String(replay_id),
                            // Third arg flags a replay so the SWF uses replay UI and
                            // keeps its own result-screen close flow.
                            Value::Bool(true),
                        ],
                    });
                }
                Value::Null
            }
            "isqzone" => Value::Number(31.0),
            "getVoice" => {
                let voice = self.cookie_value("voice");
                Value::String(if voice.is_empty() {
                    "0".to_string()
                } else {
                    voice
                })
            }
            "setVoice" => {
                if let Some(value) = args.first() {
                    let value = match value {
                        Value::String(value) => value.clone(),
                        Value::Number(value) => value.to_string(),
                        Value::Bool(value) => u8::from(*value).to_string(),
                        _ => String::new(),
                    };
                    if !value.is_empty() {
                        if let Ok(mut values) = self.cookie_overrides.lock() {
                            values.insert("voice".to_string(), value);
                        }
                    }
                }
                Value::Bool(true)
            }
            "openvip" => self.open_web_page(
                "",
                "乐斗达人",
                "https://fight.pet.qq.com/vip.html",
            ),
            "swfhand_Obj.chongdoudou" => self.open_web_page(
                "",
                "兑换月卡",
                "https://fight.pet.qq.com/buydoudou.html",
            ),
            "swfhand_Obj.fightagain" => self.open_web_page(
                "fightagain",
                "再战一次",
                "https://fight.pet.qq.com/newindex.html?wherefrom=31",
            ),
            "fightmsg" => self.open_web_page(
                "fightmsg",
                "战斗结果",
                "https://fight.pet.qq.com/newindex.html?wherefrom=31",
            ),
            "savereplay" => self.open_web_page(
                "savereplay",
                "收藏录像",
                "https://fight.pet.qq.com/newindex.html?wherefrom=31",
            ),
            name if name.starts_with("shop.")
                || name.starts_with("bag.")
                || name.starts_with("jinmai.")
                || name.starts_with("mercenary.")
                || name.starts_with("tower.")
                || name.starts_with("HF.")
                || name == "swfhand_Obj.outflow7" =>
            {
                self.open_web_panel(name, args)
            }
            "FlashURLLoader" => self.request_url(name, args),
            _ => {
                log::info!("ExternalInterface.{} args_count={}", name, args.len());
                Value::Undefined
            }
        }
    }

    fn on_callback_available(&self, name: &str) {
        log::info!("ExternalInterface callback available: {}", name);
    }

    fn get_id(&self) -> Option<String> {
        Some("dld-native-host".to_string())
    }
}

impl DldExternalInterface {
    /// Re-send the last known currency values, if any. Used whenever the SWF
    /// rebuilds its waiting UI, whose text fields start out as authored
    /// placeholders.
    fn dispatch_cached_currency(&self) {
        let snapshot = match self.currency_cache.lock() {
            Ok(cache) => cache.clone(),
            Err(_) => None,
        };
        if let Some(snapshot) = snapshot {
            snapshot.dispatch(&self.sender, self.player_id);
        }
    }

    fn refresh_account_currency(&self) {
        // One in-flight fetch per player at a time; a later FightReady
        // (the SWF restarts its root movie after login etc.) refreshes again.
        if self.currency_loaded.swap(true, Ordering::Relaxed) {
            return;
        }
        let qq = self.cookie_value("newuin");
        if qq.is_empty() {
            self.currency_loaded.store(false, Ordering::Relaxed);
            return;
        }
        let target =
            format!("https://fight.pet.qq.com/cgi-bin/petpk?cmd=visit&puin={qq}&kind=1");
        let client = self.client.clone();
        let cookie = self.request_cookie();
        let sender = self.sender.clone();
        let player_id = self.player_id;
        let currency_loaded = Arc::clone(&self.currency_loaded);
        let currency_cache = Arc::clone(&self.currency_cache);

        tokio::spawn(async move {
            const ATTEMPTS: u32 = 6;
            for attempt in 0..ATTEMPTS {
                let snapshot = {
                    let response = client
                        .get(&target)
                        .header("Referer", "https://fight.pet.qq.com/newindex.html")
                        .header("Accept", "application/json, text/javascript, */*; q=0.01")
                        .header("Cookie", &cookie)
                        .timeout(std::time::Duration::from_secs(15))
                        .send()
                        .await;
                    match response {
                        Ok(response) => match response.bytes().await {
                            Ok(bytes) => {
                                let (text, _, _) = encoding_rs::GBK.decode(&bytes);
                                let snapshot = parse_currency(
                                    text.trim().trim_start_matches('\u{feff}'),
                                );
                                (!snapshot.is_empty()).then_some(snapshot)
                            }
                            Err(_) => None,
                        },
                        Err(_) => None,
                    }
                };
                if let Some(snapshot) = snapshot {
                    snapshot.dispatch(&sender, player_id);
                    if let Ok(mut cache) = currency_cache.lock() {
                        *cache = Some(snapshot);
                    }
                    log::info!(
                        "Account currency callbacks dispatched (attempt {})",
                        attempt + 1
                    );
                    currency_loaded.store(false, Ordering::Relaxed);
                    return;
                }
                if attempt + 1 < ATTEMPTS {
                    let delay_secs = 2u64 << attempt.min(3);
                    log::warn!(
                        "Account currency fetch failed (attempt {}), retrying in {}s",
                        attempt + 1,
                        delay_secs
                    );
                    tokio::time::sleep(std::time::Duration::from_secs(delay_secs)).await;
                }
            }
            log::warn!(
                "Account currency fetch failed after {} attempts",
                ATTEMPTS
            );
            currency_loaded.store(false, Ordering::Relaxed);
        });
    }

    fn open_web_panel(&self, name: &str, args: &[Value]) -> Value {
        let arguments = args
            .iter()
            .map(external_to_js)
            .collect::<Vec<_>>()
            .join(",");
        self.open_web_page(
            &format!("{name}({arguments})"),
            name,
            "https://fight.pet.qq.com/newindex.html?wherefrom=31",
        )
    }

    fn open_web_page(&self, expression: &str, label: &str, page_url: &str) -> Value {
        self.sender.send(RuffleEvent::OpenWebPanel {
            player_id: self.player_id,
            expression: expression.to_string(),
            label: label.to_string(),
            page_url: page_url.to_string(),
        });
        Value::Null
    }

    fn request_cookie(&self) -> String {
        let mut values = BTreeMap::new();
        for item in self.cookie.split(';') {
            let item = item.trim();
            if let Some((name, value)) = item.split_once('=') {
                values.insert(name.to_string(), value.to_string());
            }
        }
        if let Ok(overrides) = self.cookie_overrides.lock() {
            values.extend(overrides.clone());
        }
        for (name, value) in [
            ("chrometag", "1"),
            ("wherefrom", "31"),
            ("frompage", "1"),
        ] {
            values
                .entry(name.to_string())
                .or_insert_with(|| value.to_string());
        }
        values
            .into_iter()
            .map(|(name, value)| format!("{name}={value}"))
            .collect::<Vec<_>>()
            .join("; ")
    }

    fn page_url(&self) -> String {
        let uin = self.cookie_value("newuin");
        if uin.is_empty() {
            "https://fight.pet.qq.com/newindex.html".to_string()
        } else {
            format!("https://fight.pet.qq.com/newindex.html?uin={uin}")
        }
    }
}

fn normalize_url(target: &str) -> String {
    if target.starts_with("//") {
        format!("https:{target}")
    } else if target.starts_with('/') {
        format!("https://fight.pet.qq.com{target}")
    } else {
        target.to_string()
    }
}

fn extract_json_scalar(input: &str, field: &str) -> Option<String> {
    let marker = format!("\"{field}\"");
    let mut offset = input.find(&marker)? + marker.len();
    let rest = &input[offset..];
    offset += rest.find(':')? + 1;
    let mut value = input[offset..].trim_start();
    if let Some(stripped) = value.strip_prefix('"') {
        value = stripped;
    }
    let end = value
        .find(|ch: char| !(ch.is_ascii_digit() || ch == '-' || ch == '.'))
        .unwrap_or(value.len());
    let result = &value[..end];
    (!result.is_empty()).then(|| result.to_string())
}

/// Extract `doudou` / `doubi` / `gooseb` from a `cmd=visit` response. Values are
/// commonly quoted strings (`"doudou":"8"`, `"gooseb":"0.00"`); fall back to
/// a permissive text scan when the payload is not valid JSON.
fn parse_currency(text: &str) -> CurrencySnapshot {
    let mut snapshot = CurrencySnapshot::default();
    if let Ok(json) = serde_json::from_str::<JsonValue>(text) {
        let baseinfo = json
            .get("baseinfo")
            .or_else(|| json.get("info").and_then(|info| info.get(0)).and_then(|first| first.get("baseinfo")));
        if let Some(baseinfo) = baseinfo {
            snapshot.doudou = json_scalar_f64(baseinfo, "doudou");
            snapshot.doubi = json_scalar_f64(baseinfo, "doubi");
            snapshot.gooseb = json_scalar_string(baseinfo, "gooseb");
        }
    }
    if snapshot.is_empty() {
        snapshot.doudou = extract_json_scalar(text, "doudou").and_then(|value| value.parse().ok());
        snapshot.doubi = extract_json_scalar(text, "doubi").and_then(|value| value.parse().ok());
        snapshot.gooseb = extract_json_scalar(text, "gooseb");
    }
    snapshot
}

fn json_scalar_f64(object: &JsonValue, field: &str) -> Option<f64> {
    match object.get(field)? {
        JsonValue::Number(value) => value.as_f64(),
        JsonValue::String(value) => value.trim().parse().ok(),
        _ => None,
    }
}

fn json_scalar_string(object: &JsonValue, field: &str) -> Option<String> {
    match object.get(field)? {
        JsonValue::String(value) => Some(value.trim().to_string()),
        JsonValue::Number(value) => Some(value.to_string()),
        _ => None,
    }
}

fn request_log_label(target: &str) -> String {
    let Ok(url) = reqwest::Url::parse(target) else {
        return "<invalid-url>".to_string();
    };
    let command = url
        .query_pairs()
        .find_map(|(key, value)| (key == "cmd").then(|| value.into_owned()))
        .unwrap_or_default();
    if command.is_empty() {
        url.path().to_string()
    } else {
        format!("{}?cmd={command}", url.path())
    }
}

fn external_to_js(value: &Value) -> String {
    match value {
        Value::Undefined | Value::Null => "null".to_string(),
        Value::Bool(value) => value.to_string(),
        Value::Number(value) if value.is_finite() => value.to_string(),
        Value::Number(_) => "null".to_string(),
        Value::String(value) => serde_json::to_string(value).unwrap_or_else(|_| "\"\"".to_string()),
        Value::List(values) => format!(
            "[{}]",
            values
                .iter()
                .map(external_to_js)
                .collect::<Vec<_>>()
                .join(",")
        ),
        Value::Object(values) => {
            let members = values
                .iter()
                .map(|(key, value)| {
                    let key = serde_json::to_string(key).unwrap_or_else(|_| "\"\"".to_string());
                    format!("{key}:{}", external_to_js(value))
                })
                .collect::<Vec<_>>()
                .join(",");
            format!("{{{members}}}")
        }
    }
}

pub(crate) fn json_to_external(value: JsonValue) -> Value {
    match value {
        JsonValue::Null => Value::Null,
        JsonValue::Bool(value) => Value::Bool(value),
        JsonValue::Number(value) => Value::Number(value.as_f64().unwrap_or_default()),
        JsonValue::String(value) => Value::String(value),
        JsonValue::Array(values) => {
            Value::List(values.into_iter().map(json_to_external).collect())
        }
        JsonValue::Object(values) => Value::Object(
            values
                .into_iter()
                .map(|(key, value)| (key, json_to_external(value)))
                .collect::<BTreeMap<_, _>>(),
        ),
    }
}

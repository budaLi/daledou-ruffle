//! 十二宫
//!
//! 默认请猴王扫荡当前最高场景，可在账号配置「十二宫.id」指定固定场景

use serde::Deserialize;

use crate::dw::daledou::DaLeDou;

const TASK: &str = "十二宫";

pub async fn run(d: &DaLeDou) {
    #[derive(Deserialize)]
    struct Query {
        result: String,
        msg: String,
        left_challenge_times: String,
        max_scene_id: String,
    }

    let data: Query = match d.get("cmd=zodiacdungeon&op=query").await {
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

    if data.left_challenge_times == "1" {
        let configured = d.config().十二宫.id;
        let scene_id = target_scene(configured, &data.max_scene_id);
        if configured != 0 && scene_id != configured.to_string() {
            d.log(
                TASK,
                &format!("配置场景 {configured} 超过当前进度，改扫荡场景 {scene_id}"),
            );
        }
        请猴王扫荡(d, &scene_id).await;
    }
}

/// 目标场景 id：0 表示自动选择最高场景；配置超过当前进度时退回最高场景
fn target_scene(configured: u32, max_scene_id: &str) -> String {
    if configured == 0 {
        return max_scene_id.to_string();
    }

    match max_scene_id.parse::<u32>() {
        Ok(max) if configured > max => max_scene_id.to_string(),
        _ => configured.to_string(),
    }
}

async fn 请猴王扫荡(d: &DaLeDou, scene_id: &str) {
    #[derive(Deserialize)]
    struct Autofight {
        result: String,
        msg: String,
        #[serde(default)]
        records: Vec<String>,
    }

    // 请猴王扫荡
    let cmd = format!("cmd=zodiacdungeon&op=autofight&scene_id={scene_id}");
    let data: Autofight = match d.get(&cmd).await {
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

    for m in data.records.iter().filter(|s| !s.is_empty()) {
        d.log(TASK, m);
    }
}

#[cfg(test)]
mod tests {
    use super::target_scene;

    // 未配置时使用最高场景
    #[test]
    fn test_auto_uses_max_scene() {
        assert_eq!(target_scene(0, "12"), "12");
    }

    // 配置场景在进度内时使用配置值
    #[test]
    fn test_configured_scene_in_range() {
        assert_eq!(target_scene(5, "12"), "5");
    }

    // 配置场景超过当前进度时退回最高场景
    #[test]
    fn test_configured_scene_beyond_progress() {
        assert_eq!(target_scene(30, "12"), "12");
    }

    // 最高场景字段异常时直接使用配置值
    #[test]
    fn test_unparsable_max_scene() {
        assert_eq!(target_scene(5, ""), "5");
    }
}

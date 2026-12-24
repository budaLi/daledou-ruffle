//! 抢地盘
//!
//! 免费攻占、每日奖励
//!
//! 执行时间：每天 6:00–23:59

use jiff::ZonedDateTime;
use serde::Deserialize;

use crate::dw::daledou::DaLeDou;

const TASK: &str = "抢地盘";

pub async fn run(d: &DaLeDou) {
    let hour = ZonedDateTime::now().hour();
    if (0..5).contains(&hour) {
        return;
    }

    #[derive(Deserialize)]
    struct Query {
        result: String,
        msg: String,
    }

    // 我的地盘
    let data: Query = match d.get("cmd=visitmanor").await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return;
        }
    };

    // 你不是领主
    if data.result == "-1" {
        if 免费(d).await {
            攻占(d).await;
        }
        return;
    }

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return;
    }

    每日奖励(d).await;
}

async fn 免费(d: &DaLeDou) -> bool {
    #[derive(Deserialize)]
    struct Record {
        #[serde(default)]
        result: String,
        #[serde(default)]
        msg: String,
        #[serde(default)]
        info: Vec<Info>,
    }

    #[derive(Deserialize)]
    struct Info {
        time: String,
    }

    // 抢地盘记录
    let data: Record = match d.get("cmd=showwulinmsg&type=1").await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return false;
        }
    };

    // 非领主账号的响应可能不带 result，只有记录列表
    if !data.result.is_empty() && data.result != "0" {
        d.log(TASK, &data.msg);
        return false;
    }

    // 获取第一条记录
    let Some(item) = data.info.first() else {
        // 没记录说明有免费次数
        return true;
    };

    // 第一条记录：
    // 非当天格式为 MM/DD/HH/MM 返回true
    // 当天记录格式为 HH/MM 返回false
    item.time.len() != 5
}

#[derive(Deserialize)]
struct Manors {
    id: String,
    #[serde(default)]
    ownername: String,
    /// 领主等级——地盘列表里唯一的"强弱"信号（无战力字段）
    #[serde(default)]
    ownerlevel: String,
}

/// 按领主等级从低到高排序，解析失败的排最后；最弱目标排最前。
fn 排序候选(mut manors: Vec<Manors>) -> Vec<Manors> {
    manors.sort_by(|a, b| {
        let av = a.ownerlevel.trim().parse::<u32>().unwrap_or(u32::MAX);
        let bv = b.ownerlevel.trim().parse::<u32>().unwrap_or(u32::MAX);
        av.cmp(&bv)
    });
    manors
}

async fn 攻占(d: &DaLeDou) {
    #[derive(Deserialize)]
    struct Query {
        #[serde(default)]
        result: String,
        #[serde(default)]
        manors: Vec<Manors>,
    }

    // 遍历各区域收集候选。不再只打无限制区(type=11)——那里的领主 124+ 级，
    // 远低于己方等级，必输；低级区域领主更弱，才有机会赢。
    let mut candidates: Vec<Manors> = Vec::new();
    for zone in 1..=11 {
        let data: Query =
            match d.get(&format!("cmd=recommendmanor&type={zone}")).await {
                Ok(v) => v,
                Err(_) => continue,
            };
        if data.result != "0" {
            continue;
        }
        candidates.extend(data.manors);
    }

    if candidates.is_empty() {
        d.log(TASK, "未找到可攻占的地盘");
        return;
    }

    let candidates = 排序候选(candidates);

    #[derive(Deserialize)]
    struct Response {
        result: String,
        msg: String,
        #[serde(default)]
        repid: String,
    }

    // 依次尝试最弱的至多 3 个目标，被拒则顺延下一个。
    // manorfight 的 type=1 是攻击方式而非区域（原代码对 type=11 的地盘也用 type=1），
    // 区域由 manorid 决定，故此处保持 type=1。
    for item in candidates.iter().take(3) {
        let data: Response = match d
            .get(&format!("cmd=manorfight&type=1&manorid={}", item.id))
            .await
        {
            Ok(v) => v,
            Err(e) => {
                d.log(TASK, &format!("{e}"));
                continue;
            }
        };

        if data.result != "0" {
            d.log(
                TASK,
                &format!(
                    "跳过 {}（等级{}）：{}",
                    item.ownername, item.ownerlevel, data.msg
                ),
            );
            continue;
        }

        d.log(
            TASK,
            &format!("攻占 {}（等级{}）", item.ownername, item.ownerlevel),
        );
        if !data.repid.is_empty() {
            抢地盘记录(d, &data.repid).await;
        }
        return;
    }
}

async fn 抢地盘记录(d: &DaLeDou, repid: &str) {
    #[derive(Deserialize)]
    struct Record {
        #[serde(default)]
        result: String,
        #[serde(default)]
        msg: String,
        #[serde(default)]
        info: Vec<Info>,
    }

    #[derive(Deserialize)]
    struct Info {
        desc: String,
        url: String,
    }

    // 抢地盘记录
    let data: Record = match d.get("cmd=showwulinmsg&type=1").await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return;
        }
    };

    if !data.result.is_empty() && data.result != "0" {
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

async fn 每日奖励(d: &DaLeDou) {
    #[derive(Deserialize)]
    struct Response {
        msg: String,
    }

    // 每日奖励
    let data: Response = match d.get("cmd=get&type=1").await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return;
        }
    };

    d.log(TASK, &data.msg);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn manor(ownerlevel: &str) -> Manors {
        Manors {
            id: ownerlevel.to_string(),
            ownername: String::new(),
            ownerlevel: ownerlevel.to_string(),
        }
    }

    #[test]
    fn test_排序候选_等级升序() {
        let v = 排序候选(vec![manor("124"), manor("23"), manor("77")]);
        let levels: Vec<&str> = v.iter().map(|m| m.ownerlevel.as_str()).collect();
        assert_eq!(levels, vec!["23", "77", "124"]);
    }

    #[test]
    fn test_排序候选_非法等级排最后() {
        let v = 排序候选(vec![manor("x"), manor("50"), manor("")]);
        assert_eq!(v[0].ownerlevel, "50");
        assert_ne!(v[1].ownerlevel, "50");
        assert_ne!(v[2].ownerlevel, "50");
    }
}

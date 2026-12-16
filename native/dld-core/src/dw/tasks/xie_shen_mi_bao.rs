//! 邪神秘宝
//!
//! 高级秘宝和极品秘宝免费抽奖：先查询免费状态，有免费次数时自动领取。
//! 无论是否可领取都记录日志，方便确认任务确实执行过。

use serde::Deserialize;

use crate::dw::daledou::DaLeDou;

const TASK: &str = "邪神秘宝";

pub async fn run(d: &DaLeDou) {
    #[derive(Deserialize, Default)]
    struct IfFree {
        #[serde(rename = "ifFree", default)]
        if_free: String,
    }

    #[derive(Deserialize)]
    struct Query {
        result: String,
        msg: String,
        // 字段缺失时按「不可领取」处理，避免接口结构调整导致整个任务失败
        #[serde(default)]
        advanced: IfFree,
        #[serde(default)]
        extreme: IfFree,
    }

    let data: Query = match d.get("cmd=tenlottery&op=0").await {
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

    let mut claimed = 0;

    // 高级免费
    if data.advanced.if_free == "1" {
        免费抽奖(d, 0, "高级秘宝").await;
        claimed += 1;
    }

    // 极品免费
    if data.extreme.if_free == "1" {
        免费抽奖(d, 1, "极品秘宝").await;
        claimed += 1;
    }

    if claimed == 0 {
        d.log(
            TASK,
            &format!(
                "今日无免费秘宝可领取（高级秘宝 ifFree={}，极品秘宝 ifFree={}）",
                data.advanced.if_free, data.extreme.if_free
            ),
        );
    }
}

async fn 免费抽奖(d: &DaLeDou, t: u8, 名称: &str) {
    #[derive(Deserialize)]
    struct Response {
        msg: String,
    }

    // 免费抽奖
    let cmd = format!("cmd=tenlottery&op=2&type={t}");
    d.log(TASK, &format!("{名称}有免费次数，开始领取"));
    let data: Response = match d.get(&cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{名称}领取失败：{e}"));
            return;
        }
    };

    d.log(TASK, &format!("{名称}：{}", data.msg));
}

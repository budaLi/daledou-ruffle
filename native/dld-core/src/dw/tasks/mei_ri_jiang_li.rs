//! 每日奖励
//!
//! 领取

use serde::Deserialize;

use crate::dw::daledou::DaLeDou;

const TASK: &str = "每日奖励";

pub async fn run(d: &DaLeDou) {
    #[derive(Deserialize)]
    struct Query {
        result: String,
        msg: String,
        login: LiBao,       // 每日礼包
        meridian: LiBao,    // 传功符礼包
        daren: LiBao,       // 达人礼包
        wuzitianshu: LiBao, // 无字天书礼包
    }

    #[derive(Deserialize)]
    struct LiBao {
        status: String,
        key: String,
    }

    let data: Query = match d.get("cmd=dailygift").await {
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

    let mut claimed = false;

    if &data.login.status == "0" {
        领取(d, &data.login.key).await;
        claimed = true;
    }

    if &data.meridian.status == "0" {
        领取(d, &data.meridian.key).await;
        claimed = true;
    }

    if &data.daren.status == "0" {
        领取(d, &data.daren.key).await;
        claimed = true;
    }

    if &data.wuzitianshu.status == "0" {
        领取(d, &data.wuzitianshu.key).await;
        claimed = true;
    }

    // 四个礼包都不可领取时明确记一条，避免任务静默、回复里没有日志
    if !claimed {
        d.log(TASK, "今日无可领取的奖励礼包");
    }
}

async fn 领取(d: &DaLeDou, key: &str) {
    #[derive(Deserialize)]
    struct Response {
        msg: String,
    }

    // 领取
    let cmd = format!("cmd=dailygift&op=draw&key={key}");
    let data: Response = match d.get(&cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("{e}"));
            return;
        }
    };

    d.log(TASK, &data.msg);
}

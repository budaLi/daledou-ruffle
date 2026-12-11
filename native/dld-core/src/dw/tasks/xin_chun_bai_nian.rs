//! 新春拜年
//!
//! 先向好友赠送拜年礼物，再收取拜年回礼

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::common::get;

const TASK: &str = "新春拜年";

pub async fn run(d: &DaLeDou) {
    赠礼(d).await;
    收礼(d).await;
}

/// 向三位好友赠送礼物（固定取前三个入口）
async fn 赠礼(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=147").await else {
        return;
    };
    if !html.contains("op=1") {
        return;
    }

    for index in 0..3 {
        let cmd = format!("cmd=newAct&subtype=147&op=1&index={index}");
        if get(d, TASK, &cmd).await.is_none() {
            return;
        }
    }

    if get(d, TASK, "cmd=newAct&subtype=147&op=2").await.is_none() {
        return;
    }
    d.log(TASK, "已赠礼");
}

/// 收取拜年回礼
async fn 收礼(d: &DaLeDou) {
    let Some(html) = get(d, TASK, "cmd=newAct&subtype=147").await else {
        return;
    };
    if !html.contains("op=3") {
        d.log(TASK, "没有礼物收取");
        return;
    }

    let Some(html) = get(d, TASK, "cmd=newAct&subtype=147&op=3").await else {
        return;
    };
    match 回礼文案(&html) {
        Some(text) => d.log(TASK, text),
        None => d.log(TASK, "没有新的回礼内容"),
    }
}

/// 取「祝您：…<br /><br />内容<br />」中的内容
fn 回礼文案(html: &str) -> Option<&str> {
    let rest = html.split_once("祝您：")?.1;
    let rest = rest.split_once("<br /><br />")?.1;
    rest.split_once("<br />").map(|(text, _)| text)
}

#[cfg(test)]
mod tests {
    use super::回礼文案;

    #[test]
    fn test_回礼文案() {
        assert_eq!(
            回礼文案("祝您：新年快乐<br /><br />获得大力丸*1<br />结束"),
            Some("获得大力丸*1")
        );
        assert_eq!(回礼文案("没有回礼"), None);
    }
}

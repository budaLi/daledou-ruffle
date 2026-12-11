//! 爱的同心结

use serde::{Deserialize, Serialize};

/// 爱的同心结
#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct AiDeTongXinJie {
    /// 赠送同心结的好友 QQ 列表
    #[serde(rename = "QQ")]
    pub qq: Vec<u64>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_qq_list() {
        let config: AiDeTongXinJie = serde_json::from_str(r#"{"QQ": [10001, 10002]}"#).unwrap();
        assert_eq!(config.qq, [10001, 10002]);
    }

    #[test]
    fn test_default_empty() {
        assert!(AiDeTongXinJie::default().qq.is_empty());
    }
}

//! 生肖福卡

use serde::{Deserialize, Serialize};

/// 生肖福卡
#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct ShengXiaoFuKa {
    /// 分享福卡的好友 QQ，未设置时不分享
    #[serde(rename = "QQ")]
    pub qq: Option<u64>,
}

#[cfg(test)]
mod tests {
    use super::*;

    // QQ 字段按大写解析
    #[test]
    fn test_parse_qq() {
        let config: ShengXiaoFuKa = serde_json::from_str(r#"{"QQ": 12345}"#).unwrap();
        assert_eq!(config.qq, Some(12345));
    }

    // 缺省为 None
    #[test]
    fn test_default() {
        assert_eq!(ShengXiaoFuKa::default().qq, None);
    }

    // 序列化字段名保持 QQ
    #[test]
    fn test_serialize_key() {
        let config = ShengXiaoFuKa { qq: Some(1) };
        let value = serde_json::to_value(&config).unwrap();
        assert_eq!(value["QQ"], 1);
    }
}

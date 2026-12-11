//! 十二宫

use serde::{Deserialize, Serialize};

/// 十二宫
#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct ShiErGong {
    /// 目标场景 id，0 表示自动选择当前最高场景
    pub id: u32,
}

#[cfg(test)]
mod tests {
    use super::*;

    // 默认自动选择最高场景
    #[test]
    fn test_default_is_auto() {
        assert_eq!(ShiErGong::default().id, 0);
    }

    // 配置场景 id 可正常解析
    #[test]
    fn test_parse_id() {
        let config: ShiErGong = serde_json::from_str(r#"{"id": 7}"#).unwrap();
        assert_eq!(config.id, 7);
    }
}

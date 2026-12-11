//! 幻境

use serde::{Deserialize, Serialize};

/// 幻境
#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct HuanJing {
    /// 目标阶段 id，0 表示自动选择当前最高可挑战阶段
    pub id: u32,
}

#[cfg(test)]
mod tests {
    use super::*;

    // 默认自动选择最高可挑战阶段
    #[test]
    fn test_default_is_auto() {
        assert_eq!(HuanJing::default().id, 0);
    }

    // 配置阶段 id 可正常解析
    #[test]
    fn test_parse_id() {
        let config: HuanJing = serde_json::from_str(r#"{"id": 3}"#).unwrap();
        assert_eq!(config.id, 3);
    }
}

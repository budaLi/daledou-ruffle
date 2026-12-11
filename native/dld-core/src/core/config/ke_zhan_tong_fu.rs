//! 客栈同福

use serde::{Deserialize, Serialize};

/// 客栈同福
///
/// 页面出现 `献酒` 中的任意文字时执行一次献酒
#[derive(Debug, Deserialize, Serialize)]
#[serde(default)]
pub struct KeZhanTongFu {
    /// 出现即献酒的字符
    pub 献酒: Vec<String>,
}

impl Default for KeZhanTongFu {
    fn default() -> Self {
        Self {
            献酒: vec!["王重阳碎片".to_string(), "王处一碎片".to_string()],
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_default_献酒() {
        let config = KeZhanTongFu::default();
        assert_eq!(config.献酒, ["王重阳碎片", "王处一碎片"]);
    }

    #[test]
    fn test_parse_missing_field() {
        let config: KeZhanTongFu = serde_json::from_str("{}").unwrap();
        assert_eq!(config.献酒.len(), 2);
    }
}

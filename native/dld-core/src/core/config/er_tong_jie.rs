//! 儿童节（疯狂许愿）

use anyhow::{Result, bail};
use serde::{Deserialize, Serialize};

/// 儿童节许愿选项
#[derive(Debug, Deserialize, Serialize)]
#[serde(default)]
pub struct ErTongJie {
    /// 愿望选项，形如 `type=2&sub_type=2`
    pub id: String,
}

impl Default for ErTongJie {
    fn default() -> Self {
        Self {
            id: "type=2&sub_type=2".to_string(),
        }
    }
}

impl ErTongJie {
    pub(crate) fn validate(&self) -> Result<()> {
        if parse_type(&self.id).is_none() {
            bail!("儿童节.id 需形如 type=2&sub_type=2，实际为 {}", self.id);
        }
        Ok(())
    }
}

/// 解析 `type=X&sub_type=Y`，格式不符时返回 `None`
pub fn parse_type(id: &str) -> Option<(u32, u32)> {
    Some((field(id, "type=")?, field(id, "sub_type=")?))
}

fn field(id: &str, key: &str) -> Option<u32> {
    id.split('&')
        .find_map(|part| part.strip_prefix(key).and_then(|v| v.parse().ok()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_type() {
        assert_eq!(parse_type("type=2&sub_type=2"), Some((2, 2)));
        assert_eq!(parse_type("sub_type=3&type=1"), Some((1, 3)));
        assert_eq!(parse_type("type=2"), None);
        assert_eq!(parse_type(""), None);
    }

    #[test]
    fn test_default() {
        let config = ErTongJie::default();
        assert_eq!(parse_type(&config.id), Some((2, 2)));
    }

    #[test]
    fn test_validate() {
        let mut config = ErTongJie::default();
        config.validate().unwrap();
        config.id = "type=abc&sub_type=2".to_string();
        assert!(config.validate().is_err());
    }
}

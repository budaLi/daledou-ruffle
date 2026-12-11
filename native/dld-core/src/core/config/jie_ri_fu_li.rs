//! 节日福利
//!
//! 节日福利、双旦福利、金秋福利、春节福利、多倍福利共用同一结构

use anyhow::{Result, bail};
use serde::{Deserialize, Serialize};

/// 节日福利
#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct JieRiFuLi {
    /// 反向历练
    pub 历练: FuLiLianEnabled,
    /// 斗神塔自动挑战
    pub 斗神塔: DouShenTaCount,
}

impl JieRiFuLi {
    pub(crate) fn validate(&self) -> Result<()> {
        validate_range!("节日福利.斗神塔.count", self.斗神塔.count, 0, 50);
        Ok(())
    }
}

/// 反向历练开关
#[derive(Debug, Deserialize, Serialize)]
#[serde(default)]
pub struct FuLiLianEnabled {
    pub enabled: bool,
}

impl Default for FuLiLianEnabled {
    fn default() -> Self {
        Self { enabled: true }
    }
}

/// 斗神塔自动挑战次数，0 表示不挑战
#[derive(Debug, Deserialize, Serialize)]
#[serde(default)]
pub struct DouShenTaCount {
    pub count: u32,
}

impl Default for DouShenTaCount {
    fn default() -> Self {
        Self { count: 16 }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(json: &str) -> JieRiFuLi {
        serde_json::from_str(json).unwrap()
    }

    // 缺省时反向历练开启、斗神塔 16 次
    #[test]
    fn test_default() {
        let config = JieRiFuLi::default();
        assert!(config.历练.enabled);
        assert_eq!(config.斗神塔.count, 16);
    }

    // 空对象同样使用默认值
    #[test]
    fn test_parse_empty() {
        let config = parse("{}");
        assert!(config.历练.enabled);
        assert_eq!(config.斗神塔.count, 16);
    }

    // 斗神塔次数超上限报错
    #[test]
    fn test_out_of_range() {
        let config = parse(r#"{"斗神塔": {"count": 51}}"#);
        assert!(config.validate().is_err());
    }

    // 关闭反向历练
    #[test]
    fn test_disable_lilian() {
        let config = parse(r#"{"历练": {"enabled": false}}"#);
        assert!(!config.历练.enabled);
        config.validate().unwrap();
    }
}

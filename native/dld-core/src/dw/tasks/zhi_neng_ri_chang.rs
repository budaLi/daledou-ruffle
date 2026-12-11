//! 全部任务（原智能日常调度器）
//!
//! 一键执行全部自动化任务：按「领取 → 乐斗 → 副本 → 帮派 → 活动 → 活跃度」
//! 分阶段调度，先拿收益再消耗次数，最后按活跃度领取宝箱
//!
//! 智能判断：
//! - 读取账号资料，未加入帮派跳过帮派任务，未结婚/未结拜跳过对应玩法，
//!   等级不足 40 级跳过门派邀请赛
//! - Cookie 失效或维护时立即终止，不再继续请求后续任务
//!
//! 注：不按文字版首页入口跳过活动任务。首页链接文案与任务名称并不一一对应，
//! 按名称判断会误判大量已开放活动为未开放，导致「全部任务」只执行一半。

use serde::Deserialize;

use crate::dw::daledou::DaLeDou;
use crate::dw::tasks::{Task, run_task};

const TASK: &str = "全部任务";

/// 摘要日志最多列出的跳过任务数量
const MAX_REPORT: usize = 20;

/// 执行阶段：同阶段内按顺序执行
struct Stage {
    name: &'static str,
    ids: &'static [&'static str],
}

/// 完整执行计划，覆盖除自身和接口盘点外的全部任务
const PLAN: &[Stage] = &[
    Stage {
        name: "领取收益",
        ids: &[
            "mei_ri_jiang_li",
            "deng_lu_you_li",
            "huo_yue_li_bao",
            "zhou_zhou_li_bao",
            "mei_ri_bao_xiang",
            "xie_shen_mi_bao",
            "gua_gua_ka",
            "ren_wu",
            "le_dou_huang_li",
            "ling_qu_tu_di",
            "bei_bao",
            "hui_zhang_zhan_ling",
            "dui_huan_ma",
            "sheng_xiao_fu_ka",
            "xin_chun_deng_lu_li",
            "xin_chun_li_bao",
            "wu_yi_li_bao",
            "wu_yi_yu_ding",
            "shuang_jie_qian_dao",
        ],
    },
    Stage {
        name: "乐斗竞技",
        ids: &[
            "le_dou",
            "li_lian",
            "jing_ji_chang",
            "shi_er_gong",
            "wu_lin",
            "qun_xia",
            "hua_shan_lun_jian",
            "dian_feng_zhi_zhan",
            "quan_min_luan_dou",
            "biao_xing_tian_xia",
            "lve_duo",
            "qiang_di_pan",
            "ti_guan",
            "xu_yuan",
            "fan_xiang_li_lian",
            "jie_ri_fu_li",
            "shuang_dan_fu_li",
            "jin_qiu_fu_li",
            "chun_jie_fu_li",
            "duo_bei_fu_li",
            "tian_mi_fu_qi",
            "bing_xue_qi_yuan",
            "ai_de_tong_xin_jie",
        ],
    },
    Stage {
        name: "副本探索",
        ids: &[
            "huan_jing",
            "men_pai",
            "hui_wu",
            "kuang_dong",
            "hua_juan_mi_zong",
            "shi_jie_shu",
            "xia_ke_dao",
            "qun_xiong_zhu_lu",
            "xia_shi_ke_zhan",
            "jiang_hu_chang_meng",
            "shen_yuan_zhi_chao",
            "shi_kong_yi_ji",
            "long_huang_zhi_jing",
            "fei_sheng",
            "xian_wu_xiu_zhen",
            "zhi_ye_tiao_zhan",
            "dou_jing_tan_mi",
            "cai_dan_shuang",
            "fen_xiang",
            "le_dou_you_ji",
            "jie_bai",
            "xia_lv",
        ],
    },
    Stage {
        name: "帮派",
        ids: &[
            "wo_de_bang_pai",
            "bang_pai_ji_tan",
            "bang_pai_shang_hui",
            "lian_sai",
            "bang_pai_yuan_zheng_jun",
            "meng_xiang_zhi_lv",
            "wu_lin_meng_zhu",
            "wen_ding_tian_xia",
            "ren_wu_pai_qian",
            "men_pai_yao_qing_sai",
        ],
    },
    Stage {
        name: "活动",
        ids: &[
            "tiao_zhan_ling_jiang",
            "qi_hun_fu_mo",
            "ji_yun_pai",
            "wa_wa_ji",
            "kai_xue_ji",
            "ji_li_dui",
            "wan_sheng_jie",
            "le_dou_yi_zhan",
            "shen_mo_zhuan_pan",
            "hao_jie_bao_xiang",
            "hao_li_ti_sheng",
            "xing_yun_jin_dan",
            "yuan_wu_deng_gao",
            "le_dou_cai_dan",
            "xing_yun_zhuan_pan",
            "jin_qiu_hui_kui",
            "dong_ji_hui_kui",
            "da_xia_hui_gui",
            "deng_lu_shang_dian",
            "hao_xia_chu_shi",
            "mi_ji_feng_yin",
            "zhong_qiu_li_he",
            "le_dou_neng_liang",
            "chong_yang_tai_bai_shi_hui",
            "shen_yuan_mi_bao",
            "da_ben_zhong",
            "ke_zhan_tong_fu",
            "xi_cong_tian_jiang",
            "zhou_nian_xun_li",
            "zhou_nian_yu_re",
            "xin_chun_bai_nian",
            "yuan_xiao_jie",
            "zhu_yuan_xiao",
            "yu_ren_jie",
            "er_tong_jie",
            "qing_ming_shang_xiang",
            "duan_wu_you_li",
            "sheng_dan_you_li",
            "hui_yi_lu",
            "shi_liu_zhou_nian_sheng_ri_zhu_fu",
            "chang_an_sheng_hui",
            "chun_lian_da_sai",
            "yu_re_li_bao",
            "xing_pan",
            "xiang_qian",
            "shen_jiang_fang",
            "bing_fa",
            "jing_mai",
            "yuan_wu_ge",
        ],
    },
    Stage {
        name: "活跃度",
        ids: &["jin_ri_huo_yue_du"],
    },
];

/// 需要帮派的玩法
const GUILD_TASKS: &[&str] = &[
    "wo_de_bang_pai",
    "bang_pai_ji_tan",
    "bang_pai_shang_hui",
    "lian_sai",
    "bang_pai_yuan_zheng_jun",
];

pub async fn run(d: &DaLeDou) {
    let profile = fetch_profile(d).await;

    let mut executed = 0usize;
    let mut skipped = Vec::new();
    let mut aborted = false;

    'plan: for stage in PLAN {
        d.log(
            TASK,
            &format!("【{}】共 {} 项", stage.name, stage.ids.len()),
        );

        for &id in stage.ids {
            let Some(task) = Task::from_id(id) else {
                continue;
            };

            if let Some(reason) = skip_reason(profile.as_ref(), id) {
                d.log(TASK, &format!("跳过 {}：{reason}", task.name()));
                skipped.push(format!("{}（{reason}）", task.name()));
                continue;
            }

            d.log(TASK, &format!("开始 {}", task.name()));
            // 计划任务的分发包含自身，box 一层打断 async 递归推导
            Box::pin(run_task(d, &task)).await;
            executed += 1;

            // Cookie 失效或维护时，后续任务必然失败，直接终止
            if d.is_invalid() || d.is_maintenance() {
                d.log(TASK, "账号状态异常，终止后续任务");
                aborted = true;
                break 'plan;
            }
            // 连续连接失败视为网络中断，继续请求只会重复报错
            if d.is_offline() {
                d.log(TASK, "网络连接中断，终止后续任务（未完成的请稍后重跑）");
                aborted = true;
                break 'plan;
            }
        }
    }

    let suffix = if aborted { "，提前终止" } else { "" };
    d.log(
        TASK,
        &format!("执行 {executed} 个任务，跳过 {} 个{suffix}", skipped.len()),
    );
    if !skipped.is_empty() {
        let shown = skipped
            .iter()
            .take(MAX_REPORT)
            .map(String::as_str)
            .collect::<Vec<_>>()
            .join("；");
        d.log(TASK, &format!("跳过明细：{shown}"));
    }
}

#[derive(Deserialize)]
struct Profile {
    result: String,
    msg: String,
    #[serde(default)]
    baseinfo: BaseInfo,
    #[serde(default)]
    marry: Marry,
    #[serde(default)]
    brother: Brother,
}

#[derive(Default, Deserialize)]
struct BaseInfo {
    #[serde(default)]
    lilian: String,
    #[serde(default)]
    factionid: String,
}

#[derive(Default, Deserialize)]
struct Marry {
    #[serde(default)]
    parternuin: String,
}

#[derive(Default, Deserialize)]
struct Brother {
    #[serde(default, rename = "brotherList")]
    brother_list: Vec<BrotherItem>,
}

/// 结拜成员条目，只用于判断列表是否非空
#[derive(Deserialize)]
struct BrotherItem {
    #[serde(default, rename = "brotheruin")]
    _brotheruin: String,
}

impl Profile {
    fn level(&self) -> Option<u32> {
        self.baseinfo.lilian.parse().ok()
    }
}

/// 读取账号资料；失败时返回 None，不做条件跳过
async fn fetch_profile(d: &DaLeDou) -> Option<Profile> {
    let cmd = format!("cmd=visit&puin={}&kind=1", d.qq());
    let data: Profile = match d.get(&cmd).await {
        Ok(v) => v,
        Err(e) => {
            d.log(TASK, &format!("资料获取失败，跳过条件判断：{e}"));
            return None;
        }
    };

    if data.result != "0" {
        d.log(TASK, &data.msg);
        return None;
    }

    Some(data)
}

/// 判断任务当前是否应跳过，返回原因
fn skip_reason(profile: Option<&Profile>, id: &str) -> Option<&'static str> {
    let profile = profile?;

    if GUILD_TASKS.contains(&id) && profile.baseinfo.factionid == "0" {
        return Some("未加入帮派");
    }
    if id == "men_pai_yao_qing_sai" && profile.level().is_some_and(|lv| lv < 40) {
        return Some("等级不足 40 级");
    }
    if id == "xia_lv" && profile.marry.parternuin == "0" {
        return Some("尚未结婚");
    }
    if id == "jie_bai" && profile.brother.brother_list.is_empty() {
        return Some("尚未结拜");
    }

    None
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeSet;

    use super::{GUILD_TASKS, PLAN, Profile, skip_reason};
    use crate::dw::tasks::Task;

    fn profile_json(json: &str) -> Profile {
        serde_json::from_str(json).unwrap()
    }

    // 计划必须覆盖除自身和接口盘点外的所有任务
    #[test]
    fn test_plan_covers_all_tasks() {
        let planned: BTreeSet<&str> = PLAN.iter().flat_map(|s| s.ids.iter().copied()).collect();
        let excluded = ["zhi_neng_ri_chang", "wen_zi_ban_jie_kou"];

        for task in Task::all() {
            if excluded.contains(&task.id()) {
                continue;
            }
            assert!(
                planned.contains(task.id()),
                "任务 {} 未纳入全部任务计划",
                task.name()
            );
        }

        for id in &planned {
            assert!(
                Task::all().iter().any(|task| task.id() == *id),
                "计划中的任务 {id} 不存在"
            );
        }
    }

    // 计划中不允许重复任务，避免重复消耗次数
    #[test]
    fn test_plan_has_no_duplicates() {
        let mut seen = BTreeSet::new();
        for stage in PLAN {
            for id in stage.ids {
                assert!(seen.insert(*id), "任务 {id} 在计划中重复出现");
            }
        }
    }

    // 帮派任务只登记真实存在的 ID
    #[test]
    fn test_guild_task_ids_exist() {
        for id in GUILD_TASKS {
            assert!(
                Task::all().iter().any(|task| task.id() == *id),
                "帮派任务 {id} 不存在"
            );
        }
    }

    // 未加入帮派跳过帮派任务
    #[test]
    fn test_skip_guild_task_without_faction() {
        let profile = profile_json(r#"{"result":"0","msg":"","baseinfo":{"factionid":"0"}}"#);
        assert_eq!(
            skip_reason(Some(&profile), "wo_de_bang_pai"),
            Some("未加入帮派")
        );
        assert_eq!(skip_reason(Some(&profile), "le_dou"), None);
    }

    // 已加入帮派不跳过帮派任务
    #[test]
    fn test_keep_guild_task_with_faction() {
        let profile = profile_json(r#"{"result":"0","msg":"","baseinfo":{"factionid":"123"}}"#);
        assert_eq!(skip_reason(Some(&profile), "wo_de_bang_pai"), None);
    }

    // 等级不足 40 级跳过门派邀请赛
    #[test]
    fn test_skip_invitational_below_level_40() {
        let profile = profile_json(r#"{"result":"0","msg":"","baseinfo":{"lilian":"39"}}"#);
        assert_eq!(
            skip_reason(Some(&profile), "men_pai_yao_qing_sai"),
            Some("等级不足 40 级")
        );

        let profile = profile_json(r#"{"result":"0","msg":"","baseinfo":{"lilian":"40"}}"#);
        assert_eq!(skip_reason(Some(&profile), "men_pai_yao_qing_sai"), None);
    }

    // 等级字段异常时不跳过
    #[test]
    fn test_bad_level_does_not_skip() {
        let profile = profile_json(r#"{"result":"0","msg":"","baseinfo":{"lilian":""}}"#);
        assert_eq!(skip_reason(Some(&profile), "men_pai_yao_qing_sai"), None);
    }

    // 未结婚跳过侠侣，未结拜跳过结拜
    #[test]
    fn test_skip_marry_and_brother_tasks() {
        let profile = profile_json(
            r#"{"result":"0","msg":"","marry":{"parternuin":"0"},"brother":{"brotherList":[]}}"#,
        );
        assert_eq!(skip_reason(Some(&profile), "xia_lv"), Some("尚未结婚"));
        assert_eq!(skip_reason(Some(&profile), "jie_bai"), Some("尚未结拜"));
    }

    // 已婚已结拜不跳过
    #[test]
    fn test_keep_marry_and_brother_tasks() {
        let profile = profile_json(
            r#"{"result":"0","msg":"","marry":{"parternuin":"123"},"brother":{"brotherList":[{"brotheruin":"456"}]}}"#,
        );
        assert_eq!(skip_reason(Some(&profile), "xia_lv"), None);
        assert_eq!(skip_reason(Some(&profile), "jie_bai"), None);
    }
}

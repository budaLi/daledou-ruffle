mod ai_de_tong_xin_jie;
mod bang_pai_ji_tan;
mod bang_pai_shang_hui;
mod bang_pai_yuan_zheng_jun;
mod bei_bao;
mod biao_xing_tian_xia;
mod bing_fa;
mod bing_xue_qi_yuan;
mod cai_dan_shuang;
mod chang_an_sheng_hui;
mod chong_yang_tai_bai_shi_hui;
mod chun_jie_fu_li;
mod chun_lian_da_sai;
mod common;
mod da_ben_zhong;
mod da_xia_hui_gui;
mod deng_lu_shang_dian;
mod deng_lu_you_li;
mod dian_feng_zhi_zhan;
mod dong_ji_hui_kui;
mod dou_jing_tan_mi;
mod duan_wu_you_li;
mod dui_huan_ma;
mod duo_bei_fu_li;
mod er_tong_jie;
mod fan_xiang_li_lian;
mod fei_sheng;
mod fen_xiang;
mod gua_gua_ka;
mod hao_jie_bao_xiang;
mod hao_li_ti_sheng;
mod hao_xia_chu_shi;
mod hua_juan_mi_zong;
mod hua_shan_lun_jian;
mod huan_jing;
mod hui_wu;
mod hui_yi_lu;
mod hui_zhang_zhan_ling;
mod huo_yue_li_bao;
mod ji_li_dui;
mod ji_yun_pai;
mod jiang_hu_chang_meng;
mod jie_bai;
mod jie_ri_fu_li;
mod jin_qiu_fu_li;
mod jin_qiu_hui_kui;
mod jin_ri_huo_yue_du;
mod jing_ji_chang;
mod jing_mai;
mod kai_xue_ji;
mod ke_zhan_tong_fu;
mod kuang_dong;
mod le_dou;
mod le_dou_cai_dan;
mod le_dou_huang_li;
mod le_dou_neng_liang;
mod le_dou_yi_zhan;
mod le_dou_you_ji;
mod li_lian;
mod lian_sai;
mod ling_qu_tu_di;
mod long_huang_zhi_jing;
mod lve_duo;
mod mei_ri_bao_xiang;
mod mei_ri_jiang_li;
mod men_pai;
mod men_pai_yao_qing_sai;
mod meng_xiang_zhi_lv;
mod mi_ji_feng_yin;
mod qi_hun_fu_mo;
mod qiang_di_pan;
mod qing_ming_shang_xiang;
mod quan_min_luan_dou;
mod qun_xia;
mod qun_xiong_zhu_lu;
mod ren_wu;
mod ren_wu_pai_qian;
mod shen_jiang_fang;
mod shen_mo_zhuan_pan;
mod shen_yuan_mi_bao;
mod shen_yuan_zhi_chao;
mod sheng_dan_you_li;
mod sheng_xiao_fu_ka;
mod shi_er_gong;
mod shi_jie_shu;
mod shi_kong_yi_ji;
mod shi_liu_zhou_nian_sheng_ri_zhu_fu;
mod shuang_dan_fu_li;
mod shuang_jie_qian_dao;
mod ti_guan;
mod tian_mi_fu_qi;
mod tiao_zhan_ling_jiang;
mod wa_wa_ji;
mod wan_sheng_jie;
mod wen_ding_tian_xia;
mod wen_zi_ban_jie_kou;
mod wo_de_bang_pai;
mod wu_lin;
mod wu_lin_meng_zhu;
mod wu_yi_li_bao;
mod wu_yi_yu_ding;
mod xi_cong_tian_jiang;
mod xia_ke_dao;
mod xia_lv;
mod xia_shi_ke_zhan;
mod xian_wu_xiu_zhen;
mod xiang_qian;
mod xie_shen_mi_bao;
mod xin_chun_bai_nian;
mod xin_chun_deng_lu_li;
mod xin_chun_li_bao;
mod xing_pan;
mod xing_yun_jin_dan;
mod xing_yun_zhuan_pan;
mod xu_yuan;
mod yu_re_li_bao;
mod yu_ren_jie;
mod yuan_wu_deng_gao;
mod yuan_wu_ge;
mod yuan_xiao_jie;
mod zhi_neng_ri_chang;
mod zhi_ye_tiao_zhan;
mod zhong_qiu_li_he;
mod zhou_nian_xun_li;
mod zhou_nian_yu_re;
mod zhou_zhou_li_bao;
mod zhu_yuan_xiao;

use crate::dw::daledou::DaLeDou;

/// 从「任务名 => 任务模块」列表生成任务枚举、全部任务列表和分发函数
///
/// 新增任务只需在 `tasks!` 调用中加一行，三处登记（枚举变体、
/// `all()` 列表、`run_task` 分发）自动同步，避免漏登记
macro_rules! tasks {
    ($($任务:ident => $模块:ident),* $(,)?) => {
        /// 玩法任务枚举，变体由 tasks! 宏统一登记
        #[derive(Clone, Debug)]
        pub enum Task {
            $($任务),*
        }

        impl Task {
            /// 返回全部任务列表（内部使用）
            pub fn all() -> &'static [Task] {
                &[$(Task::$任务),*]
            }

            /// 稳定任务 ID，与移动端资源键一一对应
            pub fn id(&self) -> &'static str {
                match self {
                    $(Task::$任务 => stringify!($模块),)*
                }
            }

            /// 中文任务名称
            pub fn name(&self) -> &'static str {
                match self {
                    $(Task::$任务 => stringify!($任务),)*
                }
            }

            /// 按稳定 ID 查找任务
            pub fn from_id(id: &str) -> Option<Task> {
                match id {
                    $(stringify!($模块) => Some(Task::$任务),)*
                    _ => None,
                }
            }
        }

        /// 运行单个任务
        pub async fn run_task(d: &DaLeDou, name: &Task) {
            match name {
                $(Task::$任务 => $模块::run(d).await),*
            }
        }
    };
}

tasks! {
    分享 => fen_xiang,
    乐斗 => le_dou,
    武林 => wu_lin,
    结拜 => jie_bai,
    侠侣 => xia_lv,
    群侠 => qun_xia,
    矿洞 => kuang_dong,
    掠夺 => lve_duo,
    踢馆 => ti_guan,
    许愿 => xu_yuan,
    历练 => li_lian,
    幻境 => huan_jing,
    门派 => men_pai,
    会武 => hui_wu,
    背包 => bei_bao,
    竞技场 => jing_ji_chang,
    十二宫 => shi_er_gong,
    抢地盘 => qiang_di_pan,
    侠客岛 => xia_ke_dao,
    元武阁 => yuan_wu_ge,
    世界树 => shi_jie_shu,
    每日奖励 => mei_ri_jiang_li,
    每日宝箱 => mei_ri_bao_xiang,
    邪神秘宝 => xie_shen_mi_bao,
    华山论剑 => hua_shan_lun_jian,
    巅峰之战 => dian_feng_zhi_zhan,
    镖行天下 => biao_xing_tian_xia,
    群雄逐鹿 => qun_xiong_zhu_lu,
    画卷迷踪 => hua_juan_mi_zong,
    任务 => ren_wu,
    帮派祭坛 => bang_pai_ji_tan,
    梦想之旅 => meng_xiang_zhi_lv,
    问鼎天下 => wen_ding_tian_xia,
    帮派商会 => bang_pai_shang_hui,
    武林盟主 => wu_lin_meng_zhu,
    全民乱斗 => quan_min_luan_dou,
    侠士客栈 => xia_shi_ke_zhan,
    江湖长梦 => jiang_hu_chang_meng,
    深渊之潮 => shen_yuan_zhi_chao,
    时空遗迹 => shi_kong_yi_ji,
    龙凰之境 => long_huang_zhi_jing,
    我的帮派 => wo_de_bang_pai,
    门派邀请赛 => men_pai_yao_qing_sai,
    帮派远征军 => bang_pai_yuan_zheng_jun,
    飞升大作战 => fei_sheng,
    今日活跃度 => jin_ri_huo_yue_du,
    帮派黄金联赛 => lian_sai,
    任务派遣中心 => ren_wu_pai_qian,
    领取徒弟经验 => ling_qu_tu_di,
    仙武修真 => xian_wu_xiu_zhen,
    乐斗黄历 => le_dou_huang_li,
    器魂附魔 => qi_hun_fu_mo,
    兑换码 => dui_huan_ma,
    激运牌 => ji_yun_pai,
    猜单双 => cai_dan_shuang,
    娃娃机 => wa_wa_ji,
    开学季 => kai_xue_ji,
    刮刮卡 => gua_gua_ka,
    吉利兑 => ji_li_dui,
    万圣节 => wan_sheng_jie,
    乐斗驿站 => le_dou_yi_zhan,
    神魔转盘 => shen_mo_zhuan_pan,
    登录有礼 => deng_lu_you_li,
    徽章战令 => hui_zhang_zhan_ling,
    职业挑战 => zhi_ye_tiao_zhan,
    挑战领奖 => tiao_zhan_ling_jiang,
    斗境探秘 => dou_jing_tan_mi,
    深渊秘宝 => shen_yuan_mi_bao,
    活跃礼包 => huo_yue_li_bao,
    乐斗游记 => le_dou_you_ji,
    浩劫宝箱 => hao_jie_bao_xiang,
    周周礼包 => zhou_zhou_li_bao,
    好礼提升 => hao_li_ti_sheng,
    幸运金蛋 => xing_yun_jin_dan,
    元武登高 => yuan_wu_deng_gao,
    乐斗菜单 => le_dou_cai_dan,
    幸运转盘 => xing_yun_zhuan_pan,
    金秋回馈 => jin_qiu_hui_kui,
    冬季回馈 => dong_ji_hui_kui,
    大侠回归 => da_xia_hui_gui,
    登录商店 => deng_lu_shang_dian,
    豪侠出世 => hao_xia_chu_shi,
    秘籍封印 => mi_ji_feng_yin,
    中秋礼盒 => zhong_qiu_li_he,
    乐斗能量 => le_dou_neng_liang,
    重阳太白诗会 => chong_yang_tai_bai_shi_hui,
    大笨钟 => da_ben_zhong,
    客栈同福 => ke_zhan_tong_fu,
    喜从天降 => xi_cong_tian_jiang,
    周年巡礼 => zhou_nian_xun_li,
    周年预热 => zhou_nian_yu_re,
    新春拜年 => xin_chun_bai_nian,
    新春礼包 => xin_chun_li_bao,
    新春登录礼 => xin_chun_deng_lu_li,
    元宵节 => yuan_xiao_jie,
    煮元宵 => zhu_yuan_xiao,
    愚人节 => yu_ren_jie,
    儿童节 => er_tong_jie,
    清明上香 => qing_ming_shang_xiang,
    端午有礼 => duan_wu_you_li,
    圣诞有礼 => sheng_dan_you_li,
    双节签到 => shuang_jie_qian_dao,
    回忆录 => hui_yi_lu,
    冰雪企缘 => bing_xue_qi_yuan,
    甜蜜夫妻 => tian_mi_fu_qi,
    五一礼包 => wu_yi_li_bao,
    五一预订 => wu_yi_yu_ding,
    十六周年生日祝福 => shi_liu_zhou_nian_sheng_ri_zhu_fu,
    爱的同心结 => ai_de_tong_xin_jie,
    生肖福卡 => sheng_xiao_fu_ka,
    长安盛会 => chang_an_sheng_hui,
    春联大赛 => chun_lian_da_sai,
    预热礼包 => yu_re_li_bao,
    星盘 => xing_pan,
    镶嵌 => xiang_qian,
    神匠坊 => shen_jiang_fang,
    兵法 => bing_fa,
    经脉 => jing_mai,
    反向历练 => fan_xiang_li_lian,
    节日福利 => jie_ri_fu_li,
    双旦福利 => shuang_dan_fu_li,
    金秋福利 => jin_qiu_fu_li,
    春节福利 => chun_jie_fu_li,
    多倍福利 => duo_bei_fu_li,
    全部任务 => zhi_neng_ri_chang,
    文字版接口 => wen_zi_ban_jie_kou,
}

/// 任务分类，与移动端任务中心的筛选标签一一对应
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Category {
    日常收益,
    个人养成,
    社交互动,
    帮派门派,
    副本挑战,
    节日活动,
    工具其它,
}

impl Category {
    /// 移动端展示顺序
    pub const ALL: [Category; 7] = [
        Category::日常收益,
        Category::个人养成,
        Category::社交互动,
        Category::帮派门派,
        Category::副本挑战,
        Category::节日活动,
        Category::工具其它,
    ];

    /// 展示名称
    pub fn label(self) -> &'static str {
        match self {
            Category::日常收益 => "日常收益",
            Category::个人养成 => "个人养成",
            Category::社交互动 => "社交互动",
            Category::帮派门派 => "帮派门派",
            Category::副本挑战 => "副本挑战",
            Category::节日活动 => "节日活动",
            Category::工具其它 => "工具/其它",
        }
    }
}

impl Task {
    /// 任务分类
    ///
    /// 穷举匹配保证每个任务都有分类，新增任务漏归类时编译失败
    pub fn category(&self) -> Category {
        match self {
            Task::分享
            | Task::乐斗
            | Task::每日奖励
            | Task::每日宝箱
            | Task::邪神秘宝
            | Task::任务
            | Task::今日活跃度
            | Task::任务派遣中心
            | Task::领取徒弟经验
            | Task::乐斗黄历
            | Task::激运牌
            | Task::猜单双
            | Task::娃娃机
            | Task::乐斗驿站
            | Task::神魔转盘
            | Task::登录有礼
            | Task::徽章战令
            | Task::挑战领奖
            | Task::活跃礼包
            | Task::乐斗游记
            | Task::浩劫宝箱
            | Task::周周礼包
            | Task::好礼提升
            | Task::幸运金蛋
            | Task::幸运转盘
            | Task::登录商店 => Category::日常收益,
            Task::许愿
            | Task::历练
            | Task::幻境
            | Task::竞技场
            | Task::十二宫
            | Task::抢地盘
            | Task::世界树
            | Task::梦想之旅
            | Task::仙武修真
            | Task::器魂附魔
            | Task::职业挑战
            | Task::星盘
            | Task::镶嵌
            | Task::神匠坊
            | Task::兵法
            | Task::经脉
            | Task::反向历练 => Category::个人养成,
            Task::武林
            | Task::结拜
            | Task::侠侣
            | Task::群侠
            | Task::掠夺
            | Task::踢馆
            | Task::甜蜜夫妻
            | Task::爱的同心结
            | Task::生肖福卡 => Category::社交互动,
            Task::门派
            | Task::会武
            | Task::帮派祭坛
            | Task::问鼎天下
            | Task::帮派商会
            | Task::武林盟主
            | Task::我的帮派
            | Task::门派邀请赛
            | Task::帮派远征军
            | Task::帮派黄金联赛
            | Task::秘籍封印 => Category::帮派门派,
            Task::矿洞
            | Task::侠客岛
            | Task::元武阁
            | Task::华山论剑
            | Task::巅峰之战
            | Task::镖行天下
            | Task::群雄逐鹿
            | Task::画卷迷踪
            | Task::全民乱斗
            | Task::侠士客栈
            | Task::江湖长梦
            | Task::深渊之潮
            | Task::时空遗迹
            | Task::龙凰之境
            | Task::飞升大作战
            | Task::斗境探秘
            | Task::深渊秘宝 => Category::副本挑战,
            Task::开学季
            | Task::刮刮卡
            | Task::吉利兑
            | Task::万圣节
            | Task::元武登高
            | Task::乐斗菜单
            | Task::金秋回馈
            | Task::冬季回馈
            | Task::大侠回归
            | Task::豪侠出世
            | Task::中秋礼盒
            | Task::乐斗能量
            | Task::重阳太白诗会
            | Task::大笨钟
            | Task::客栈同福
            | Task::喜从天降
            | Task::周年巡礼
            | Task::周年预热
            | Task::新春拜年
            | Task::新春礼包
            | Task::新春登录礼
            | Task::元宵节
            | Task::煮元宵
            | Task::愚人节
            | Task::儿童节
            | Task::清明上香
            | Task::端午有礼
            | Task::圣诞有礼
            | Task::双节签到
            | Task::回忆录
            | Task::冰雪企缘
            | Task::五一礼包
            | Task::五一预订
            | Task::十六周年生日祝福
            | Task::长安盛会
            | Task::春联大赛
            | Task::预热礼包
            | Task::节日福利
            | Task::双旦福利
            | Task::金秋福利
            | Task::春节福利
            | Task::多倍福利 => Category::节日活动,
            Task::背包 | Task::兑换码 | Task::全部任务 | Task::文字版接口 => {
                Category::工具其它
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // 任务列表数量：锁定登记完整性，防止重构时漏任务
    #[test]
    fn test_task_all_count() {
        assert_eq!(Task::all().len(), 126);
    }

    // 每个分类都有任务，且分类覆盖全部任务
    #[test]
    fn test_task_category_coverage() {
        let total: usize = Category::ALL
            .iter()
            .map(|category| {
                let count = Task::all()
                    .iter()
                    .filter(|task| task.category() == *category)
                    .count();
                assert!(count > 0, "分类 {} 下没有任务", category.label());
                count
            })
            .sum();
        assert_eq!(total, Task::all().len());
    }

    // 任务列表不允许重复
    #[test]
    fn test_task_all_no_duplicates() {
        let mut seen = std::collections::HashSet::new();
        for task in Task::all() {
            assert!(seen.insert(format!("{task:?}")), "任务重复登记：{task:?}");
        }
    }
}

extends RefCounted

## Q 宠大乐斗 · 系统商店兑换材料明细（整理自玩家离线表格）
##
## 每个系统一个分类；分类下可再分子类（如天界十二宫的黄金/白银/青铜）。
## 物品写法：
##   "真黄金卷轴"                       —— 只有名字
##   {"name": "潜能果实", "note": "神兽"} —— 名字 + 用途备注
## 备注只做提示，不影响检索。

const GROUPS := [
	{
		"name": "六门会武",
		"alias": "会武",
		"sections": [
			{"title": "", "items": ["真黄金卷轴", "修炼丹", "试炼书"]},
		],
	},
	{
		"name": "帮派粮草",
		"alias": "掠夺",
		"sections": [
			{
				"title": "",
				"items": [
					{"name": "潜能果实", "note": "神兽"},
					{"name": "上古玉髓", "note": "神饰"},
					{"name": "神秘精华", "note": "神装技能"},
					{"name": "灵兽之魂", "note": "神兽生命加成"},
					{"name": "七彩之魂", "note": "神饰生命加成"},
				],
			},
		],
	},
	{
		"name": "帮派踢馆",
		"alias": "踢馆",
		"sections": [
			{
				"title": "",
				"items": [
					{"name": "凤凰羽毛", "note": "神羽"},
					"神秘精华",
					{"name": "天使之魂", "note": "神羽生命加成"},
					"还童卷轴",
					"悟性丹",
				],
			},
		],
	},
	{
		"name": "帮派祭坛",
		"alias": "帮派",
		"sections": [
			{
				"title": "",
				"items": [
					{"name": "帮派战鼓", "note": "指定帮派宣战"},
					{"name": "奥秘元素", "note": "奥义等级"},
					{"name": "四灵魂石", "note": "奥义技能"},
				],
			},
		],
	},
	{
		"name": "门派邀请赛",
		"alias": "门派",
		"sections": [
			{"title": "", "items": ["练气石", "门派强化书", "门派高香", "门派战书", "门派引荐书"]},
		],
	},
	{
		"name": "华山论剑",
		"alias": "荣誉兑换",
		"sections": [
			{"title": "", "items": ["斗神符", "侠士修身录", "侠士手记", "重出江湖令", "钻石"]},
		],
	},
	{
		"name": "飞升大作战",
		"alias": "",
		"sections": [
			{
				"title": "",
				"items": [
					"化境符",
					"玄铁令",
					"问道石",
					"境界丹",
					"修炼玉",
					"熔炉之魂",
					"黄金卷轴",
					"真黄金卷轴",
					"还童天书",
					"奇异的画笔",
					"黄帝内经",
					"易经八卦",
				],
			},
		],
	},
	{
		"name": "竞技场",
		"alias": "竞技",
		"sections": [
			{
				"title": "",
				"items": [
					"神秘精华",
					{"name": "精武之魂", "note": "神兵生命加成"},
					{"name": "守护之魂", "note": "神铠生命加成"},
					{"name": "神兵原石", "note": "神兵"},
					{"name": "软猥金丝", "note": "神铠"},
					"河图洛书",
				],
			},
		],
	},
	{
		"name": "群雄逐鹿",
		"alias": "逐鹿",
		"sections": [
			{
				"title": "",
				"items": [
					"坚固的砥石",
					"染血的羊皮",
					"稳固的磐石",
					"沧桑的兽骨",
					"尖锐的铁器",
					"三彩水晶石",
					"四色补天石",
					"破碎的铠甲",
					"粗壮的牛角",
					"锋利的狼牙",
					"徽章符文石",
					"还童卷轴",
				],
			},
		],
	},
	{
		"name": "武林盟主",
		"alias": "盟主",
		"sections": [
			{"title": "", "items": ["1-3级狂暴石", "1-3级神愈石", "铭刻宝箱", "神装宝箱"]},
		],
	},
	{
		"name": "深渊之潮",
		"alias": "深渊",
		"sections": [
			{
				"title": "深渊黑商",
				"items": [
					{"name": "御魂丹-天", "note": "中型"},
					{"name": "御魂丹-地", "note": "小型投掷"},
					{"name": "御魂丹-命", "note": "大型"},
					"追魂连锁",
				],
			},
			{
				"title": "许愿帮辅",
				"items": [
					{"name": "邪.霸王-天", "note": "不考虑"},
					{"name": "魔.命运枪-天", "note": "不考虑"},
					{"name": "幻.月光炮-天", "note": "不考虑"},
					{"name": "灵.霸天鼠-天", "note": "不考虑"},
					{"name": "气魄、力魄", "note": ""},
					{"name": "精魄、英魄", "note": ""},
					{"name": "中枢、天冲、灵慧", "note": ""},
					"佣兵天赋丹",
					"许愿卡",
					"五星许愿卡碎片",
					"豆油队长碎片",
					"神话制作书",
				],
			},
		],
	},
	{
		"name": "倩影幻境",
		"alias": "幻境",
		"sections": [
			{
				"title": "",
				"items": [
					{"name": "1级翡翠石", "note": "闪避"},
					{"name": "1级玛瑙石", "note": "命中"},
					{"name": "1级迅捷石", "note": "速度"},
					{"name": "1级紫黑玉", "note": "生命"},
					{"name": "1级日耀石", "note": "固定伤害"},
					{"name": "1级月光石", "note": "固定减伤"},
				],
			},
		],
	},
	{
		"name": "江湖长梦",
		"alias": "长梦",
		"sections": [
			{
				"title": "各类资源",
				"items": [
					"侠士修身录",
					"侠士手记",
					"重出江湖令",
					"古玩寻访帖",
					"秘传菜谱",
					"玄铁令",
					"淬火结晶",
					"时之沙",
					"3级万能碎片",
					"黄金卷轴",
					"真黄金卷轴",
					"石中剑",
					"大型武器符文",
					"中型武器符文",
					"小型武器符文",
					"投掷武器符文",
				],
			},
			{
				"title": "侠士碎片",
				"items": [
					"柴承碎片",
					"断亦碎片",
					"燕青碎片",
					"李师师碎片",
					"九品芝麻官碎片",
					"圣诞老鹅碎片",
					"李莫愁碎片",
					"小龙女碎片",
					"李光弼碎片",
					"杜十三碎片",
					"段智兴碎片",
					"黄药师碎片",
				],
			},
		],
	},
	{
		"name": "矿洞",
		"alias": "",
		"sections": [
			{
				"title": "",
				"items": [
					{"name": "奔流气息", "note": "神履"},
					"神秘精华",
					{"name": "流云之魂", "note": "神履生命加成"},
				],
			},
		],
	},
	{
		"name": "天界十二宫",
		"alias": "十二宫",
		"sections": [
			{
				"title": "黄金",
				"items": [
					"生命洗刷刷",
					"力量洗刷刷",
					"敏捷洗刷刷",
					"速度洗刷刷",
					"黄金卷轴",
					"真黄金卷轴",
					"一等武林宝箱",
				],
			},
			{
				"title": "白银",
				"items": [
					"征战书",
					"斗神符",
					"真体力药水",
					"经验木简",
					"阅历卷宗",
					"还童卷轴",
					"悟性丹",
					"还童天书",
					"传功符",
					"易经八卦",
				],
			},
			{
				"title": "青铜",
				"items": ["大力丸", "迅捷珠", "风之息", "活血散", "无字天书", "阅历羊皮卷", "还魂丹", "河图洛书"],
			},
		],
	},
	{
		"name": "银行天下",
		"alias": "银行",
		"sections": [
			{"title": "", "items": ["千年寒铁", "投掷武器符文石", "中型武器符文石", "小型武器符文石", "大型武器符文石"]},
		],
	},
	{
		"name": "问鼎天下",
		"alias": "问鼎",
		"sections": [
			{"title": "", "items": ["突破石", "神魔残卷", "烛龙碎片", "黄鸟碎片", "夔牛碎片", "饕餮碎片"]},
		],
	},
]


static func group_count() -> int:
	return GROUPS.size()


static func item_count() -> int:
	var total := 0
	for group in GROUPS:
		for section in group.get("sections", []):
			total += section.get("items", []).size()
	return total


static func item_name(item: Variant) -> String:
	if item is Dictionary:
		return str(item.get("name", ""))
	return str(item)


static func item_note(item: Variant) -> String:
	if item is Dictionary:
		return str(item.get("note", ""))
	return ""

extends SceneTree

const AccountStoreScript = preload("res://scripts/core/account_store.gd")
const GbkDecoderScript = preload("res://scripts/core/gbk_decoder.gd")
const JsonRepairScript = preload("res://scripts/core/json_repair.gd")
const DailyReportScript = preload("res://scripts/core/daily_report.gd")
const PlayerProfileScript = preload("res://scripts/core/player_profile.gd")
const BattleRecordScript = preload("res://scripts/core/battle_record.gd")
const BattleViewScript = preload("res://scripts/ui/battle_view.gd")

var failures := 0


func _init() -> void:
	_test_cookie_parser()
	_test_gbk_decoder()
	_test_json_repair()
	_test_daily_report_parsing()
	_test_daily_report_timeline()
	_test_task_status()
	_test_player_profile_flatten()
	_test_player_profile_sections()
	_test_battle_record()
	_test_skill_catalog()
	if failures == 0:
		print("全部测试通过")
		quit(0)
	else:
		push_error("%d 项测试失败" % failures)
		quit(1)


func _test_cookie_parser() -> void:
	var store := AccountStoreScript.new()
	var parsed := store.parse_cookie(" openId = abc ; accessToken = token ; newuin = 123456 ; expires=foo ")
	_expect(parsed.ok, "Cookie 应能解析")
	_expect(parsed.qq == "123456", "QQ 应提取为 123456")
	_expect(parsed.cookie == "openId=abc; accessToken=token; newuin=123456", "Cookie 应规范化")

	var missing := store.parse_cookie("openId=abc; newuin=123456")
	_expect(not missing.ok, "缺少 accessToken 应失败")
	var non_numeric := store.parse_cookie("openId=abc; accessToken=token; newuin=abc")
	_expect(not non_numeric.ok, "非数字 newuin 应失败")


func _test_gbk_decoder() -> void:
	# GBK: 中文
	var decoded: String = GbkDecoderScript.decode(PackedByteArray([0xD6, 0xD0, 0xCE, 0xC4]))
	_expect(decoded == "中文", "GBK 应解码为“中文”，实际为“%s”" % decoded)
	var task_message := _from_hex("c3bbd3d0bfc9c1ecc8a1beadd1e9")
	_expect(GbkDecoderScript.decode(task_message) == "没有可领取经验", "常见任务中文应正确解码")
	var ascii: String = GbkDecoderScript.decode(PackedByteArray([0x7B, 0x7D]))
	_expect(ascii == "{}", "ASCII 应原样保留")


func _test_json_repair() -> void:
	_expect(JsonRepairScript.repair('{"a":1,}') == '{"a":1}', "应删除对象尾随逗号")
	_expect(JsonRepairScript.repair('{"a":1,"b":"x,}"}') == '{"a":1,"b":"x,}"}', "不应修改字符串内逗号")
	var first: String = JsonRepairScript.extract_first_object('{"a":1}{"b":2}')
	_expect(first == '{"a":1}', "应提取第一个 JSON 对象")


func _test_daily_report_parsing() -> void:
	var entry := DailyReportScript.parse_log_line("12:34:56 | 斗神塔：挑战成功，获得经验 100")
	_expect(entry.get("task", "") == "斗神塔", "日志任务名应解析正确")
	_expect(str(entry.get("message", "")).contains("获得经验"), "日志正文应解析正确")
	_expect(int(entry.get("seconds", 0)) == 12 * 3600 + 34 * 60 + 56, "日志时间应换算为秒")
	_expect(DailyReportScript.parse_log_line("格式错误").is_empty(), "缺少分隔符的行应忽略")
	_expect(DailyReportScript.parse_log_line("12:00:00 | 无冒号").is_empty(), "缺少中文冒号的行应忽略")

	_expect(DailyReportScript.seconds_of_day("06:30:15") == 23415, "时间换算应正确")
	_expect(DailyReportScript.shift_date("2026-03-01", -1) == "2026-02-28", "跨月日期应正确")
	_expect(DailyReportScript.format_duration(65000) == "1 分 5 秒", "耗时格式化应正确")

	var gains := DailyReportScript.extract_gains("恭喜您获得了门贡*40，炼气石*2，门派强化书*1")
	_expect(int(gains["stats"].get("门贡", 0)) == 40, "门贡应作为数值收益")
	_expect(int(gains["items"].get("炼气石", 0)) == 2, "炼气石应作为物品收益")
	_expect(int(gains["items"].get("门派强化书", 0)) == 1, "同句多个物品应分别提取")

	var prose := DailyReportScript.extract_gains("获得了38点经验值。获得了8点贡献度。")
	_expect(int(prose["stats"].get("经验", 0)) == 38, "点经验值应提取为经验")
	_expect(int(prose["stats"].get("贡献度", 0)) == 8, "点贡献度应提取")

	var cost := DailyReportScript.extract_gains("消耗玄铁令*1")
	_expect(int(cost["costs"].get("玄铁令", 0)) == 1, "消耗应单独统计")
	_expect((cost["items"] as Dictionary).is_empty(), "消耗不应计入物品收益")

	var combined := DailyReportScript.extract_gains("斗灵石-火*3 斗灵石-土*3")
	_expect(int(combined["items"].get("斗灵石-土", 0)) == 3, "带连字符的物品名应完整")

	var treasure := DailyReportScript.extract_gains("偶遇宝藏获得了投掷武器符文石*1")
	_expect(int(treasure["items"].get("投掷武器符文石", 0)) == 1, "宝藏获得前缀应剥掉")
	_expect(not (treasure["items"] as Dictionary).has("偶遇宝藏获得了投掷武器符文石"), "前缀不应残留在物品名里")

	var dotted := DailyReportScript.extract_gains("获得传功符*5.神魔残卷*2")
	_expect(int(dotted["items"].get("传功符", 0)) == 5, "点号分隔后传功符数量应正确")
	_expect(int(dotted["items"].get("神魔残卷", 0)) == 2, "点号分隔后神魔残卷数量应正确")

	var potion := DailyReportScript.extract_gains("获得微型浓缩经验药剂*5")
	_expect(int(potion["items"].get("微型浓缩经验药剂", 0)) == 5, "含经验字样的药剂应算物品")

	_expect(not DailyReportScript.is_issue("历练 -> 未找到相关内容"), "轮询未命中不应算异常")
	_expect(not DailyReportScript.is_issue("战败！获得了矿石*20"), "正常战败不应算异常")
	_expect(DailyReportScript.is_issue("HTTP 请求失败：timeout"), "请求失败应算异常")

	var groups := DailyReportScript.material_progress({"炼气石": 3, "太玄经": 1})
	var alias_found := false
	for group in groups:
		for gain_entry in group.get("gained", []):
			if str(gain_entry.get("name", "")) == "练气石":
				alias_found = true
	_expect(alias_found, "练气石应通过别名匹配日志里的炼气石")

	var entries := [
		{"time": "10:00:00", "seconds": 36000, "task": "斗神塔", "message": "获得经验 10"},
		{"time": "10:00:01", "seconds": 36001, "task": "斗神塔", "message": "挑战失败"},
		{"time": "10:00:02", "seconds": 36002, "task": "汇总", "message": "成功 1 项"},
		{"time": "10:00:03", "seconds": 36003, "task": "系统", "message": "获得奖励"},
	]
	var day := DailyReportScript.load_day("10001", "1999-01-01")
	_expect(int(day.get("entry_count", 0)) == 0, "不存在的日志应返回空数据")
	var derived: Array = DailyReportScript.timeline_rows(entries, [])
	_expect(derived.size() == 1, "无运行记录时应按任务聚合，且忽略汇总/系统")
	var task_rows: Array = []
	_expect(task_rows.is_empty(), "初始任务行为空")


func _test_daily_report_timeline() -> void:
	var entries := [
		{"time": "08:00:00", "seconds": 28800, "task": "任务甲", "message": "获得经验 1"},
		{"time": "08:05:00", "seconds": 29100, "task": "任务甲", "message": "完成"},
		{"time": "09:00:00", "seconds": 32400, "task": "任务乙", "message": "请求失败"},
	]
	var rows: Array = DailyReportScript.timeline_rows(entries, [])
	_expect(rows.size() == 2, "应按任务聚合成两条时间线")
	_expect(int(rows[0].get("start", -1)) == 28800, "首条任务开始时间应正确")
	_expect(int(rows[0].get("end", -1)) == 29100, "首条任务结束时间应正确")
	_expect(not bool(rows[1].get("ok", true)), "含失败日志的任务应标记失败")
	_expect(DailyReportScript.is_issue("执行超时"), "超时应视为异常")

	var runs := [{"start": 100, "end": 200, "task": "原生任务", "ok": true}]
	var picked: Array = DailyReportScript.timeline_rows(entries, runs)
	_expect(picked.size() == 1 and str(picked[0].get("task", "")) == "原生任务", "有运行记录时应优先使用记录")


func _test_task_status() -> void:
	var catalog := [
		{"id": "fen_xiang", "name": "分享"},
		{"id": "le_dou", "name": "乐斗"},
		{"id": "wo_de_bang_pai", "name": "帮派"},
		{"id": "huo_dong_a", "name": "活动甲"},
		{"id": "huo_dong_b", "name": "活动乙"},
		{"id": "wei_pao", "name": "未跑任务"},
		{"id": "zhi_neng_ri_chang", "name": "全部任务"},
		{"id": "wen_zi_ban_jie_kou", "name": "文字版接口"},
	]
	var entries := [
		# 旧版本日志写的是「智能日常」，需要继续兼容
		{"task": "智能日常", "message": "开始 分享"},
		{"task": "分享", "message": "领取成功"},
		{"task": "全部任务", "message": "开始 乐斗"},
		{"task": "乐斗", "message": "战败！获得了矿石*20"},
		{"task": "全部任务", "message": "跳过 帮派：未加入帮派"},
		{"task": "全部任务", "message": "跳过 活动甲：活动入口未开放"},
		{"task": "全部任务", "message": "执行 2 个任务，跳过 2 个"},
		{"task": "全部任务", "message": "跳过明细：帮派（未加入帮派）；活动甲（活动入口未开放）"},
		{"task": "系统", "message": "获得奖励"},
	]
	var runs := [{"task": "未跑任务", "ok": false, "message": "执行超时"}]
	var status: Dictionary = DailyReportScript.task_status(catalog, entries, runs)
	_expect(int(status.get("total", 0)) == 6, "统计应排除全部任务与文字版接口，实际为 %d" % int(status.get("total", 0)))
	_expect(bool(status.get("has_activity", false)), "有日志时应标记为有任务活动")

	var done: Array = status.get("done", [])
	_expect(done.has("分享"), "有成功日志的任务应算已完成")
	_expect(done.has("乐斗"), "正常战败日志不应算失败")

	var failed: Array = status.get("failed", [])
	_expect(failed.size() == 1, "应只有一项失败任务")
	if failed.size() == 1:
		_expect(str(failed[0].get("name", "")) == "未跑任务", "失败任务名应正确")
		_expect(str(failed[0].get("reason", "")) == "执行超时", "失败原因应取自运行记录")

	var skipped: Array = status.get("skipped", [])
	var skipped_reasons := {}
	for row in skipped:
		skipped_reasons[str(row.get("name", ""))] = str(row.get("reason", ""))
	_expect(skipped_reasons.get("帮派", "") == "未加入帮派", "跳过原因应解析正确")
	_expect(skipped_reasons.get("活动甲", "") == "活动入口未开放", "活动未开放原因应解析正确")

	var not_run: Array = status.get("not_run", [])
	_expect(not_run.has("活动乙"), "没有日志的任务应算未运行")

	var empty: Dictionary = DailyReportScript.task_status(catalog, [], [])
	_expect(not bool(empty.get("has_activity", true)), "无日志时不应标记为有任务活动")
	_expect((empty.get("not_run", []) as Array).size() == 6, "无日志时全部任务应为未运行")


func _test_player_profile_flatten() -> void:
	_expect(PlayerProfileScript.query_path(" 12345 ") == "cmd=visit&puin=12345&kind=1", "查询路径应正确")
	_expect(PlayerProfileScript.label_for("lilian") == "历练", "已知字段应翻译为中文")
	_expect(PlayerProfileScript.label_for("unknown_key") == "unknown_key", "未知字段应原样显示")
	_expect(PlayerProfileScript.format_scalar(true) == "是", "布尔值应显示为是")
	_expect(PlayerProfileScript.format_scalar(null) == "—", "空值应显示为短横线")

	var data := {
		"ret": 0,
		"data": {
			"baseinfo": {
				"uin": 12345,
				"name": "测试鹅",
				"level": 60,
				"lilian": 1200,
				"zhandouli": 98765,
			},
			"pets": [
				{"id": 1, "name": "小鹅"},
				{"id": 2, "name": "大鹅"},
			],
		},
	}
	var rows: Array = PlayerProfileScript.flatten(data)
	var headers := 0
	for row in rows:
		if str(row.get("kind", "")) == "header":
			headers += 1
	_expect(headers >= 3, "嵌套结构与数组应展开为标题行")
	_expect(rows.size() >= 10, "应展开全部字段")

	var summary: Dictionary = PlayerProfileScript.summarize(data)
	_expect(str(summary.get("name", "")) == "测试鹅", "概览应找到昵称")
	_expect(str(summary.get("qq", "")) == "12345", "概览应找到 QQ")
	_expect(str(summary.get("level", "")) == "60", "概览应找到等级")

	_expect(PlayerProfileScript.result_warning(data).is_empty(), "返回码 0 不应告警")
	var bad := {"result": -5, "msg": "登录失效"}
	_expect(PlayerProfileScript.result_warning(bad).contains("-5"), "非零返回码应告警")

	var text := PlayerProfileScript.format_text(data)
	_expect(text.contains("--------基本信息--------"), "文本资料应包含板块标题")
	_expect(text.contains("测试鹅(12345)"), "文本资料应包含昵称与 QQ")
	_expect(text.contains("QQ：12345"), "未归类字段应保留在「其他资料」中")


func _test_player_profile_sections() -> void:
	var sample := {
		"uin": "1364826576",
		"goods": "桃木剑,1,3,2,类型:小型  伤害:16-31,效果,0,1|4||4|2||7|1||3|2,187,2;真的好棒,1,5,4,类型:小型  伤害:20-25,效果,0,1|2||4|4||5|2||3|2,172,3",
		"skill": "天生大力,1,描述,永久,1,1,4,力量+25% +2,-1;;,3156,,永久,0,0,0,,-1",
		"insc_info": [{"weapon_id": "2", "attr_list": [{"name": "该武器伤害", "level": "3", "value": "15"}]}],
		"weapon_extra": [{"weapon_id": "1187", "stone": [{"id": 1, "name": "闪耀·幽月II"}]}],
		"baseinfo": {
			"name": "不搭",
			"level": "76",
			"combat": "21126",
			"hp": "2158",
			"hp_add": "生命：基础生命（226）+生命值（1932）+生命%（0）+筋骨（0）",
			"sect": "1001",
			"factionid": "0",
		},
		"status": [{"name": "贡献药水", "times": "352", "desc": ""}],
		"badges": [{"name": "勤劳", "level": "4", "status": "1"}, {"name": "隐藏", "level": "2", "status": "0"}],
	}
	var weapons: Array = PlayerProfileScript.parse_weapons(sample)
	_expect(weapons.size() == 2, "应解析出 2 件武器")
	_expect(str(weapons[0].get("damage", "")) == "16-31", "武器应解析出伤害区间")
	_expect(str(weapons[0].get("insc_level", "")) == "3", "武器应合并刻印等级")
	_expect(str(weapons[0].get("insc_value", "")) == "15", "武器应合并刻印数值")
	_expect("".join(weapons[0].get("slots", PackedStringArray())) == "剑4帅2教1月2", "应解析出专精槽位")
	var stones: PackedStringArray = weapons[0].get("stones", PackedStringArray())
	_expect(stones.size() == 1, "应合并符石")

	var skills: Array = PlayerProfileScript.parse_skills(sample)
	_expect(skills.size() == 1, "空名技能应被过滤")
	_expect(str(skills[0].get("name", "")) == "天生大力", "应解析出技能名")
	_expect(int(skills[0].get("strong", 0)) == 4, "应解析出技能强化等级")

	var sections: Array = PlayerProfileScript.sections(sample)
	_expect(sections.size() >= 4, "应生成基本信息/武器/技能等板块")
	var text := PlayerProfileScript.format_text(sample)
	_expect(text.contains("--------基本信息--------"), "文本应含板块分隔标题")
	_expect(text.contains("226 + 1932 + 0 + 0 = 2158"), "属性应拆分为加法式")
	_expect(text.contains("2112.6"), "战力应保留一位小数")
	_expect(text.contains("峨眉"), "已知门派编号应显示名称")
	_expect(text.contains("[桃木剑][16-31](Lv3)+15"), "武器行应按参考格式拼接")
	_expect(text.contains("[闪耀·幽月II]"), "武器行应显示符石")
	_expect(text.contains("贡献药水(352)"), "状态应显示剩余次数")
	_expect(text.contains("勤劳4"), "徽章应显示名称与等级")
	_expect(not text.contains("隐藏"), "未激活徽章应被过滤")


func _battle_sample() -> String:
	var player1 := "0;测试鹅甲;60;1000;100;50;80;11,22;0;187,28|1,38;10001;0;3,10020|佣兵甲|3|9|卓越|10|73|20;0;4,20010|神功甲|9|1|卓越|3|1|5;0;5"
	var player2 := "1;测试鹅乙;58;900;90;40;70;12;0;187;10002;0;0;0;0;0;2"
	var body := "0,11,0,2,0,0,0,0,0,0,0,0,0,60,0,0,0,0,0,0"
	var act1 := "0,0,0|0|%s|20,20" % body
	var act2 := "1,32,187|0|%s|40,40" % "0,12,0,2,0,0,0,0,0,0,0,0,0,120*1,0,0,0,0,0,0"
	var act3 := "0,81,546|0|%s|60,60" % "0,11,0,2,0,0,0,0,0,0,0,0,0,500,0,0,0,0,0,0"
	return "&type:0;&Bg:1;&Player1:%s;&Player2:%s;&Act:%s;%s;%s;&Win:0;2,1;" % [
		player1, player2, act1, act2, act3,
	]


func _test_battle_record() -> void:
	var battles: Array = BattleRecordScript.parse(_battle_sample())
	_expect(battles.size() == 1, "应解析出 1 场战斗")
	if battles.is_empty():
		return
	var battle: Dictionary = battles[0]
	_expect(int(battle.get("type", -1)) == 0, "战斗类型应解析为 0")
	_expect(int(battle.get("bg", -1)) == 1, "背景编号应解析为 1")
	_expect(int(battle.get("win_side", -1)) == 0, "胜利方应为 P1")
	var score: Array = battle.get("win_score", [])
	_expect(score.size() == 2 and int(score[0]) == 2 and int(score[1]) == 1, "回合比分应为 2:1")

	var p1: Dictionary = battle.get("p1", {})
	_expect(str(p1.get("name", "")) == "测试鹅甲", "P1 昵称应解析正确")
	_expect(int(p1.get("level", 0)) == 60, "P1 等级应解析正确")
	_expect(int(p1.get("hp", 0)) == 1000, "P1 生命应解析正确")
	_expect(int(p1.get("atk", 0)) == 100 and int(p1.get("def", 0)) == 50, "P1 攻防应解析正确")
	_expect(int(p1.get("speed", 0)) == 80, "P1 速度应解析正确")
	_expect(str(p1.get("uin", "")) == "10001", "P1 uin 应解析正确")
	_expect(int(p1.get("outfit", 0)) == 5, "P1 外观编号应解析正确")
	var weapons: Array = p1.get("weapons", [])
	_expect(weapons.size() == 2 and int(weapons[0]) == 11 and int(weapons[1]) == 22, "P1 武器列表应解析正确")
	var skills: Array = p1.get("skills", [])
	_expect(skills.size() == 4 and int(skills[0]) == 187 and int(skills[3]) == 38, "P1 技能分组应拍平")
	var mercs: Array = p1.get("mercenaries", [])
	_expect(mercs.size() == 1 and str(mercs[0].get("name", "")) == "佣兵甲", "P1 佣兵应解析正确")
	var gods: Array = p1.get("gods", [])
	_expect(gods.size() == 1 and str(gods[0].get("name", "")) == "神功甲", "P1 神功应解析正确")

	var p2: Dictionary = battle.get("p2", {})
	_expect(str(p2.get("name", "")) == "测试鹅乙", "P2 昵称应解析正确")
	_expect(int(p2.get("hp", 0)) == 900, "P2 生命应解析正确")

	var actions: Array = battle.get("actions", [])
	_expect(actions.size() == 3, "应解析出 3 条行动")
	if actions.size() != 3:
		return
	_expect(int(actions[0].get("side", -1)) == 0, "第 1 条行动应属于 P1")
	_expect(int(actions[0].get("damage", 0)) == 60, "第 1 条行动伤害应为 60")
	_expect(int(actions[0].get("weapon_id", 0)) == 11, "第 1 条行动武器应为 11")
	_expect(int(actions[0].get("kind", 0)) == 2, "第 1 条行动类型应为 2")
	_expect(int(actions[1].get("flag", 0)) == 32, "第 2 条行动标记应为 32")
	_expect(int(actions[1].get("skill_id", 0)) == 187, "第 2 条行动技能应为 187")
	_expect(int(actions[1].get("damage", 0)) == 120 and int(actions[1].get("crit", 0)) == 1, "暴击伤害与星标应解析正确")
	_expect(int(actions[2].get("flag", 0)) == 81 and int(actions[2].get("skill_id", 0)) == 546, "第 3 条行动应为终结技 546")
	_expect(int(actions[2].get("damage", 0)) == 500, "终结技伤害应为 500")
	var timeline: Array = actions[0].get("timeline", [])
	_expect(timeline.size() == 2 and int(timeline[1]) == 20, "时间轴应解析为百分比")

	_expect(BattleRecordScript.parse("").is_empty(), "空字符串应返回空数组")
	_expect(BattleRecordScript.parse("没有 & 的脏数据").is_empty(), "无头字段的数据应被忽略")
	_expect(BattleRecordScript.parse("&type:0;&Bg:0;").is_empty(), "缺少双方数据应被忽略")


func _test_skill_catalog() -> void:
	var catalog: Dictionary = BattleViewScript.parse_skill_catalog(
		"天生大力,1,描述,永久,1,1,4,x,-1;;迅捷,2,描述,永久,1,1,4,x,-1")
	_expect(catalog.size() == 2, "技能目录应解析出 2 条")
	_expect(str(catalog.get(1, "")) == "天生大力", "技能 1 名称应正确")
	_expect(str(catalog.get(2, "")) == "迅捷", "技能 2 名称应正确")

	var view: Control = BattleViewScript.new()
	view.set_skill_names({187: "烈焰冲撞"})
	_expect(view.skill_label(187) == "烈焰冲撞", "已知技能应显示名称")
	_expect(view.skill_label(546) == "技能 #546", "未知技能应显示编号兜底")
	view.free()


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _from_hex(hex: String) -> PackedByteArray:
	var bytes := PackedByteArray()
	for index in range(0, hex.length(), 2):
		bytes.append(hex.substr(index, 2).hex_to_int())
	return bytes


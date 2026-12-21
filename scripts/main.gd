extends Control

const AccountStoreScript = preload("res://scripts/core/account_store.gd")
const DldClientScript = preload("res://scripts/core/dld_client.gd")
const DldTaskRunnerScript = preload("res://scripts/tasks/task_runner.gd")
const NativeTaskBridgeScript = preload("res://scripts/core/native_task_bridge.gd")
const DailyReportScript = preload("res://scripts/core/daily_report.gd")
const PlayerProfileScript = preload("res://scripts/core/player_profile.gd")
const TimelineViewScript = preload("res://scripts/ui/timeline_view.gd")
const MaterialCatalogScript = preload("res://scripts/core/material_catalog.gd")
const MaterialStockScript = preload("res://scripts/core/material_stock.gd")

## 「全部任务」内部沿用原调度器 ID；它与其他单项任务互斥
const PLANNER_TASK_ID := "zhi_neng_ri_chang"
const DEFAULT_NATIVE_TASK_IDS := [
	PLANNER_TASK_ID,
]

## 单个原生任务的默认等待上限：180 秒
const NATIVE_TASK_TIMEOUT_MS := 180_000
## 全部任务要串行执行全部玩法，按 45 分钟上限等待
const NATIVE_PLANNER_TIMEOUT_MS := 2_700_000
const MAX_LOG_ENTRIES := 2000
## 材料汇总明细视口固定高度：切换分类时明细区高度不变，避免页面下方内容跳动
const MATERIAL_DETAIL_VIEWPORT_HEIGHT := 180.0

## 江湖长梦副本，顺序与原生配置字段一致
const CHANGMENG_COPIES := [
	"柒承的忙碌日常",
	"倚天屠龙归我心",
	"绝世秘籍之争",
	"桃花自古笑春风",
	"战乱襄阳",
	"天涯浪子",
	"全真古墓意难平",
	"南海有岛名侠客",
	"群英拭剑谁为峰",
	"老鹅的圣诞冒险",
]
## 每个副本单日次数上限（与原生 validate 的范围一致）
const CHANGMENG_MAX_LIMIT := 200
## 可手动指定场景的玩法：配置段名 -> 界面显示名
const SCENE_FIELDS := {
	"十二宫": "十二宫场景",
	"幻境": "幻境阶段",
}
## 十二宫场景名称与推荐等级，来源官方 PVEXML-v4.7900.xml（id 即接口 scene_id）
const SCENE_ZODIAC := [
	{"id": 1000, "name": "白羊宫", "level": "50-55"},
	{"id": 1001, "name": "金牛宫", "level": "55-60"},
	{"id": 1002, "name": "双子宫", "level": "60-65"},
	{"id": 1003, "name": "巨蟹宫", "level": "65-70"},
	{"id": 1004, "name": "狮子宫", "level": "70-75"},
	{"id": 1005, "name": "处女宫", "level": "75-80"},
	{"id": 1006, "name": "天秤宫", "level": "80-85"},
	{"id": 1007, "name": "天蝎宫", "level": "85-90"},
	{"id": 1008, "name": "射手宫", "level": "90-95"},
	{"id": 1009, "name": "摩羯宫", "level": "95-100"},
	{"id": 1010, "name": "水瓶宫", "level": "101-110"},
	{"id": 1011, "name": "双鱼宫", "level": "111-120"},
]
## 幻境阶段名称与推荐等级，来源官方 piaomiao-v5.7400.xml（index 即接口 stage_id）
const SCENE_MISTY := [
	{"id": 1, "name": "乐斗村", "level": "50-58"},
	{"id": 2, "name": "林松郊外", "level": "60-68"},
	{"id": 3, "name": "林松城", "level": "70-78"},
	{"id": 4, "name": "东海龙宫", "level": "80-88"},
	{"id": 5, "name": "踏云镇", "level": "90-98"},
	{"id": 6, "name": "摩云山", "level": "100-108"},
	{"id": 7, "name": "洞庭湖", "level": "110-118"},
	{"id": 8, "name": "苍莽山", "level": "120-128"},
	{"id": 9, "name": "玉龙湿地", "level": "130-138"},
	{"id": 10, "name": "玉龙雪山", "level": "140-148"},
	{"id": 11, "name": "狂沙台地", "level": "150-158"},
	{"id": 12, "name": "回声遗迹", "level": "160-168"},
	{"id": 13, "name": "悲叹沙丘", "level": "170-178"},
	{"id": 14, "name": "黄沙漩涡", "level": "180-188"},
	{"id": 15, "name": "炎之洞窟", "level": "190-198"},
	{"id": 16, "name": "程管小镇", "level": "200-208"},
	{"id": 17, "name": "花果山", "level": "210-218"},
	{"id": 18, "name": "藏剑山庄", "level": "220-228"},
	{"id": 19, "name": "桃花剑冢", "level": "230-238"},
	{"id": 20, "name": "鹅王的试炼", "level": "240-248"},
]

## 任务分类标签，顺序与原生 task.category 一致
const TASK_CATEGORIES := [
	"全部",
	"日常收益",
	"个人养成",
	"社交互动",
	"帮派门派",
	"副本挑战",
	"节日活动",
	"工具/其它",
]

## 常用任务设置：字段路径与原生 AccountConfig 一致，写入 config/<QQ>.json
const YI_SHOU_BOSSES := [
	"异兽幼崽", "异兽战士", "异兽将领", "异兽元帅", "异兽母巢",
	"王级异兽幼崽", "王级异兽战士", "王级异兽将领", "王级异兽元帅", "王级异兽母巢",
	"皇级异兽幼崽", "皇级异兽战士", "皇级异兽将领", "皇级异兽元帅", "皇级异兽母巢",
	"帝级异兽幼崽", "帝级异兽战士", "帝级异兽将领", "帝级异兽元帅", "帝级异兽母巢",
]
const TASK_SETTING_GROUPS := [
	{
		"title": "副本与挑战",
		"fields": [
			{"label": "矿洞 · 层数", "path": ["矿洞", "开启副本", "层数"], "type": "enum",
				"options": ["第一层", "第二层", "第三层", "第四层", "第五层"], "default": "第一层"},
			{"label": "矿洞 · 模式", "path": ["矿洞", "开启副本", "模式"], "type": "enum",
				"options": ["简单", "普通", "困难"], "default": "简单"},
			{"label": "时空遗迹 · 异兽洞窟 BOSS", "path": ["时空遗迹", "异兽洞窟", "最多打到哪个BOSS"],
				"type": "enum", "options": YI_SHOU_BOSSES, "default": "王级异兽母巢"},
			{"label": "梦想之旅 · 最多消耗机票", "path": ["梦想之旅", "最多消耗梦幻机票数量"],
				"type": "choice", "default": 3, "options": [
					["0 张（不消耗）", 0], ["1 张", 1], ["2 张", 2],
					["3 张（默认）", 3], ["5 张", 5], ["9 张（上限）", 9]]},
		],
	},
	{
		"title": "社交与门派",
		"fields": [
			{"label": "掠夺 · 目标战力", "path": ["掠夺", "目标战力"],
				"type": "choice", "default": 1000, "options": [
					["1000（默认）", 1000], ["3000", 3000], ["5000", 5000],
					["10000", 10000], ["20000", 20000]]},
			{"label": "掠夺 · 战力增量", "path": ["掠夺", "战力增量"],
				"type": "choice", "default": 0, "options": [
					["0（默认）", 0], ["100", 100], ["200", 200], ["500", 500], ["1000", 1000]]},
			{"label": "竞技场 · 兑换河图洛书", "path": ["竞技场", "兑换河图洛书"],
				"type": "bool", "default": false},
			{"label": "会武 · 兑换真黄金卷轴", "path": ["会武", "兑换真黄金卷轴数量"],
				"type": "choice", "default": 0, "options": [
					["0（不兑换）", 0], ["1", 1], ["2", 2], ["5", 5], ["10", 10]]},
			{"label": "门派 · 付费高香香炉", "path": ["门派", "万年寺", "付费高香香炉"],
				"type": "bool", "default": false},
			{"label": "门派 · 付费同门切磋", "path": ["门派", "八叶堂", "付费同门切磋"],
				"type": "bool", "default": false},
			{"label": "门派邀请赛 · 兑换炼气石", "path": ["门派邀请赛", "兑换", "炼气石"],
				"type": "choice", "default": 0, "options": [
					["0（不兑换）", 0], ["5", 5], ["10", 10], ["20（上限）", 20]]},
			{"label": "门派邀请赛 · 兑换强化书", "path": ["门派邀请赛", "兑换", "门派强化书"],
				"type": "choice", "default": 0, "options": [
					["0（不兑换）", 0], ["5", 5], ["10", 10], ["20（上限）", 20]]},
		],
	},
	{
		"title": "帮派与兑换",
		"fields": [
			{"label": "问鼎天下 · 攻占区域", "path": ["问鼎天下", "攻占区域"], "type": "enum",
				"options": ["东海", "南荒", "西泽", "北寒"], "default": "东海"},
			{"label": "问鼎天下 · 付费攻占", "path": ["问鼎天下", "付费攻占"],
				"type": "bool", "default": false},
			{"label": "问鼎天下 · 兑换碎片", "path": ["问鼎天下", "兑换碎片"],
				"type": "bool", "default": false},
			{"label": "龙凰之境 · 兑换凰髓", "path": ["龙凰之境", "兑换上限", "凰髓"],
				"type": "choice", "default": 100, "options": [
					["0（不兑换）", 0], ["30", 30], ["50", 50], ["100（上限，全兑换）", 100]]},
			{"label": "龙凰之境 · 兑换凰火", "path": ["龙凰之境", "兑换上限", "凰火"],
				"type": "choice", "default": 16, "options": [
					["0（不兑换）", 0], ["4", 4], ["8", 8], ["16（上限，全兑换）", 16]]},
			{"label": "龙凰之境 · 兑换龙玉", "path": ["龙凰之境", "兑换上限", "龙玉"],
				"type": "choice", "default": 100, "options": [
					["0（不兑换）", 0], ["30", 30], ["50", 50], ["100（上限，全兑换）", 100]]},
			{"label": "龙凰之境 · 兑换论武券", "path": ["龙凰之境", "兑换上限", "论武券"],
				"type": "choice", "default": 40, "options": [
					["0（不兑换）", 0], ["10", 10], ["20", 20], ["40（上限，全兑换）", 40]]},
			{"label": "深渊之潮 · 兑换", "path": ["深渊之潮", "深渊秘境", "兑换"],
				"type": "bool", "default": false},
		],
	},
	{
		"title": "节日福利",
		"fields": [
			{"label": "斗神塔 · 自动挑战次数", "path": ["节日福利", "斗神塔", "count"],
				"type": "choice", "default": 16, "options": [
					["0（不挑战）", 0], ["8", 8], ["16（默认）", 16], ["24", 24],
					["32", 32], ["50（上限）", 50]]},
			{"label": "节日福利 · 反向历练", "path": ["节日福利", "历练", "enabled"],
				"type": "bool", "default": true},
		],
	},
]

const COLOR_BG := Color("#04070d")
const COLOR_BG_TOP := Color("#0d1d36")
const COLOR_CARD := Color("#0d1829")
const COLOR_CARD_RAISED := Color("#13243d")
const COLOR_CARD_BORDER := Color("#223a5c")
const COLOR_GOLD := Color("#f0c46a")
const COLOR_GOLD_BRIGHT := Color("#ffd98a")
const COLOR_GOLD_DEEP := Color("#c8912f")
const COLOR_GOLD_INK := Color("#20180a")
const COLOR_TEXT := Color("#f3efe4")
const COLOR_MUTED := Color("#8da2bf")
const COLOR_SUCCESS := Color("#6fe0b4")
const COLOR_ERROR := Color("#ff8089")
const COLOR_WARNING := Color("#ffca74")

const TAB_HOME := 0
const TAB_TASKS := 1
const TAB_REPORT := 2
const TAB_PLAYER := 3
const TAB_LOGS := 4
const NAV_TITLES := ["首页", "任务", "日报", "查人", "日志"]
const ACTIVITY_TARGETS := [80, 100, 115]
const APP_PREFS_PATH := "user://app_prefs.json"

var store := AccountStoreScript.new()
var native_bridge := NativeTaskBridgeScript.new()
var active_qq := ""
var task_checks := {}
var task_selection := {}
var task_catalog: Array = []
var native_mode := false
var busy := false
var task_running := false

var account_name_label: Label
var account_status_label: Label
var avatar_button: Button
var account_menu: PopupMenu
var menu_qqs: PackedStringArray = []
var manual_cookie_box: VBoxContainer
var manual_toggle_button: Button

var cookie_edit: TextEdit
var account_option: OptionButton
var status_label: Label
var log_view: RichTextLabel
var log_scroll: ScrollContainer
var game_button: Button
var replay_button: Button
var run_button: Button
var save_button: Button
var cookie_login_button: Button
var delete_button: Button
var select_daily_button: Button
var clear_tasks_button: Button
var task_search: LineEdit
var task_grid: GridContainer
var task_count_label: Label
var changmeng_panel: VBoxContainer
var changmeng_toggle: Button
var changmeng_summary: Label
var changmeng_status: Label
var changmeng_edits := {}
var changmeng_open := false
var scene_panel: VBoxContainer
var scene_toggle: Button
var scene_summary: Label
var scene_status: Label
var scene_pickers := {}
var scene_open := false
var time_task_panel: VBoxContainer
var time_task_list: VBoxContainer
var time_task_toggle: Button
var time_task_summary: Label
var time_task_open := false
var time_task_timer: Timer
var time_task_remind_button: Button
var time_task_remind_on := true
var time_task_notified_keys := {}
var time_task_notify_date := ""
var time_task_remind_baseline := true
var time_task_perm_asked := false
var task_category_row: HFlowContainer
var task_category_buttons := {}
var task_category_filter := "日常收益"
var settings_overlay: Control
var settings_panel: VBoxContainer
var settings_summary: Label
var settings_status: Label
var settings_controls := {}
var settings_open := false
var main_tabs: TabContainer
var view_logs_button: Button
var log_count_label: Label
var nav_buttons: Array[Button] = []
var log_history: Array[Dictionary] = []

var report_date := ""
var report_date_option: OptionButton
var report_date_label: Label
var report_summary_grid: GridContainer
var report_timeline: Control
var report_timeline_title: Label
var report_daily_box: VBoxContainer
var report_gains_box: VBoxContainer
var report_material_box: VBoxContainer
var report_task_box: VBoxContainer
var report_issue_box: VBoxContainer
var report_date_hint: Label
## 日 / 周 / 月视图，周视图按周一~周日、月视图按自然月汇总
var report_view_mode := "day"
var report_view_buttons := {}
## 日期下拉框当前展开的月份（"YYYY-MM"），空串表示折叠为最近 7 天 + 月份列表
var report_date_scope := ""

var player_input: LineEdit
var player_query_button: Button
var player_copy_button: Button
var player_result_view: RichTextLabel
var player_status_label: Label
var player_busy := false
var last_player_profile: Variant = null
var last_player_uin := ""

var material_detail_box: VBoxContainer
var material_detail_scroll: ScrollContainer
var material_category_buttons: Array[Button] = []
var material_active_index := 0
var material_summary_box: VBoxContainer
var material_refresh_button: Button
var material_stock: Dictionary = {}
var material_stock_dates: Dictionary = {}
var material_stock_day := ""
var material_stock_state := "idle"
var material_stock_error := ""
var material_stock_loading := false
var material_stock_qq := ""
var activity_score := ""
var activity_score_qq := ""
var material_task_box: VBoxContainer
var material_task_toggle: Button
var material_task_detail_open := false
var activity_target := 100


func _ready() -> void:
	_load_app_prefs()
	_load_task_catalog()
	_build_ui()
	_refresh_accounts()
	_append_log("系统", "应用已就绪。Cookie 仅保存在本机应用私有目录。", "info")
	if native_mode:
		_append_log("任务库", "已加载 Android 原生全量任务: %d 项" % task_catalog.size(), "success")
	elif not native_bridge.error.is_empty():
		_append_log("任务库", native_bridge.error + "，使用内置基础任务", "warning")


func _load_task_catalog() -> void:
	if native_bridge.available:
		task_catalog = native_bridge.list_tasks()
	native_mode = not task_catalog.is_empty()
	if not native_mode:
		task_catalog = DldTaskRunnerScript.TASKS.duplicate(true)

	for task in task_catalog:
		var task_id := str(task.get("id", ""))
		if task_id.is_empty():
			continue
		var selected := bool(task.get("default", false))
		if native_mode:
			selected = DEFAULT_NATIVE_TASK_IDS.has(task_id)
		task_selection[task_id] = selected


# ---------------------------------------------------------------- UI helpers

func _panel_style(bg: Color, border: Color, radius: int, border_width := 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	return style


func _style_popup_menu(menu: PopupMenu) -> void:
	var panel := _panel_style(Color(0.051, 0.094, 0.161, 0.98), Color(COLOR_GOLD_DEEP, 0.55), 16)
	panel.content_margin_left = 6
	panel.content_margin_right = 6
	panel.content_margin_top = 6
	panel.content_margin_bottom = 6
	panel.shadow_color = Color(0, 0, 0, 0.55)
	panel.shadow_size = 18
	panel.shadow_offset = Vector2(0, 6)
	menu.add_theme_stylebox_override("panel", panel)

	var hover := _panel_style(Color(COLOR_GOLD, 0.16), Color(COLOR_GOLD, 0.42), 10, 1)
	menu.add_theme_stylebox_override("hover", hover)

	var separator := StyleBoxLine.new()
	separator.color = Color(COLOR_GOLD, 0.28)
	separator.thickness = 1
	menu.add_theme_stylebox_override("separator", separator)

	menu.add_theme_color_override("font_color", COLOR_TEXT)
	menu.add_theme_color_override("font_hover_color", COLOR_GOLD_BRIGHT)
	menu.add_theme_color_override("font_disabled_color", Color(COLOR_MUTED, 0.75))
	menu.add_theme_color_override("font_separator_color", COLOR_GOLD_DEEP)
	menu.add_theme_constant_override("v_separation", 10)
	menu.add_theme_constant_override("item_start_padding", 12)
	menu.add_theme_constant_override("item_end_padding", 12)


## 安卓触屏滚动优化：默认滚动条太细，手指很难按准；
## 加宽滚动条、放大滑块最短长度，并设置死区避免轻点时误滚动
func _apply_touch_scrollbar(scroll: ScrollContainer) -> void:
	scroll.scroll_deadzone = 10
	_style_touch_bar(scroll.get_v_scroll_bar())


func _style_touch_bar(bar: ScrollBar) -> void:
	if bar == null:
		return
	bar.custom_minimum_size = Vector2(26, 0)

	# 轨道：内容边距撑出 26px 宽的触摸区域，绘制时左右各内缩 5px 显得细
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.05)
	track.set_corner_radius_all(10)
	track.content_margin_left = 13
	track.content_margin_right = 13
	track.expand_margin_left = -5
	track.expand_margin_right = -5
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("scroll_focus", track)

	# 滑块：上下内容边距决定最短长度（60px），手指更容易按住拖动
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Color(COLOR_GOLD, 0.55)
	grabber.set_corner_radius_all(8)
	grabber.expand_margin_left = -5
	grabber.expand_margin_right = -5
	grabber.content_margin_top = 30
	grabber.content_margin_bottom = 30
	bar.add_theme_stylebox_override("grabber", grabber)

	var grabber_hl := grabber.duplicate() as StyleBoxFlat
	grabber_hl.bg_color = Color(COLOR_GOLD_BRIGHT, 0.82)
	bar.add_theme_stylebox_override("grabber_highlight", grabber_hl)

	var grabber_pressed := grabber.duplicate() as StyleBoxFlat
	grabber_pressed.bg_color = COLOR_GOLD_BRIGHT
	bar.add_theme_stylebox_override("grabber_pressed", grabber_pressed)


func _card_style(expand := false) -> StyleBoxFlat:
	var style := _panel_style(COLOR_CARD, COLOR_CARD_BORDER, 18, 1)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	return style


func _circle_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(33)
	return style


func _vertical_gradient(top: Color, bottom: Color) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, top)
	gradient.set_color(1, bottom)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 16
	texture.height = 256
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(0, 1)
	return texture


func _spacer(height: float) -> Control:
	var space := Control.new()
	space.custom_minimum_size = Vector2(0, height)
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return space


func _make_button(text: String, height: float, font_size := 18) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, height)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	# 安卓触屏：按钮默认会吞掉拖动事件，手指停在按钮上起手时滚动列表滑不动；
	# PASS 让拖动继续冒泡给外层 ScrollContainer，点击仍由按钮自身正常处理
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.add_theme_font_size_override("font_size", font_size)
	return button


func _apply_gold_button(button: Button) -> void:
	var normal := _panel_style(COLOR_GOLD, COLOR_GOLD_BRIGHT, 15, 0)
	normal.content_margin_left = 18
	normal.content_margin_right = 18
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = COLOR_GOLD_BRIGHT
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = COLOR_GOLD_DEEP
	button.add_theme_stylebox_override("pressed", pressed)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color("#394152")
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", COLOR_GOLD_INK)
	button.add_theme_color_override("font_hover_color", COLOR_GOLD_INK)
	button.add_theme_color_override("font_pressed_color", Color("#161006"))
	button.add_theme_color_override("font_disabled_color", Color("#8a93a6"))


func _apply_outline_button(button: Button) -> void:
	var normal := _panel_style(Color(0.94, 0.77, 0.42, 0.06), Color(0.94, 0.77, 0.42, 0.55), 14, 1)
	normal.content_margin_left = 16
	normal.content_margin_right = 16
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.94, 0.77, 0.42, 0.16)
	hover.border_color = COLOR_GOLD_BRIGHT
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.94, 0.77, 0.42, 0.22)
	button.add_theme_stylebox_override("pressed", pressed)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.border_color = Color(0.55, 0.58, 0.64, 0.4)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", COLOR_GOLD)
	button.add_theme_color_override("font_hover_color", COLOR_GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", COLOR_GOLD_BRIGHT)
	button.add_theme_color_override("font_disabled_color", Color("#7c8495"))


func _apply_card_button(button: Button) -> void:
	var normal := _panel_style(COLOR_CARD_RAISED, COLOR_CARD_BORDER, 16, 1)
	normal.content_margin_top = 12
	normal.content_margin_bottom = 12
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#182c49")
	hover.border_color = COLOR_GOLD_DEEP
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#0f1d31")
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", COLOR_TEXT)
	button.add_theme_color_override("font_hover_color", COLOR_GOLD_BRIGHT)
	button.add_theme_color_override("font_pressed_color", COLOR_GOLD)


func _apply_small_button(button: Button) -> void:
	var normal := _panel_style(Color("#101d30"), Color("#2a4162"), 12, 1)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#17293f")
	hover.border_color = Color("#46648c")
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#0c1626")
	button.add_theme_stylebox_override("pressed", pressed)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color("#111827")
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_color_override("font_color", COLOR_MUTED)
	button.add_theme_color_override("font_hover_color", COLOR_TEXT)
	button.add_theme_color_override("font_pressed_color", COLOR_GOLD)
	button.add_theme_color_override("font_disabled_color", Color("#5c6678"))


func _apply_line_edit(edit: LineEdit) -> void:
	var normal := _panel_style(Color("#0a1322"), Color("#223a5c"), 12, 1)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	edit.add_theme_stylebox_override("normal", normal)
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = COLOR_GOLD_DEEP
	edit.add_theme_stylebox_override("focus", focus)
	edit.add_theme_color_override("font_color", COLOR_TEXT)
	edit.add_theme_color_override("font_placeholder_color", Color("#63748f"))
	edit.add_theme_font_size_override("font_size", 16)


func _apply_text_edit(edit: TextEdit) -> void:
	var normal := _panel_style(Color("#0a1322"), Color("#223a5c"), 12, 1)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	edit.add_theme_stylebox_override("normal", normal)
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = COLOR_GOLD_DEEP
	edit.add_theme_stylebox_override("focus", focus)
	edit.add_theme_color_override("font_color", COLOR_TEXT)
	edit.add_theme_color_override("font_placeholder_color", Color("#63748f"))
	edit.add_theme_font_size_override("font_size", 14)
	edit.add_theme_color_override("caret_color", COLOR_GOLD)


func _apply_option_button(option: OptionButton) -> void:
	# 同 _make_button：允许拖动穿透给首页的 ScrollContainer
	option.mouse_filter = Control.MOUSE_FILTER_PASS
	var normal := _panel_style(Color("#0a1322"), Color("#223a5c"), 12, 1)
	normal.content_margin_left = 14
	normal.content_margin_right = 10
	normal.content_margin_top = 9
	normal.content_margin_bottom = 9
	option.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#101d30")
	hover.border_color = Color("#46648c")
	option.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#0c1626")
	option.add_theme_stylebox_override("pressed", pressed)
	option.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	option.add_theme_color_override("font_color", COLOR_TEXT)
	option.add_theme_color_override("font_hover_color", COLOR_GOLD_BRIGHT)
	option.add_theme_font_size_override("font_size", 15)


func _apply_task_chip_style(chip: Button) -> void:
	var normal := _panel_style(Color("#0d1829"), Color("#223a5c"), 12, 1)
	normal.content_margin_left = 12
	normal.content_margin_right = 10
	normal.content_margin_top = 9
	normal.content_margin_bottom = 9
	chip.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#152437")
	hover.border_color = Color("#3c5a82")
	chip.add_theme_stylebox_override("hover", hover)
	var on := _panel_style(Color("#3a2a0e"), COLOR_GOLD, 12, 1)
	on.content_margin_left = 12
	on.content_margin_right = 10
	on.content_margin_top = 9
	on.content_margin_bottom = 9
	chip.add_theme_stylebox_override("pressed", on)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color("#101826")
	chip.add_theme_stylebox_override("disabled", disabled)
	chip.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	chip.add_theme_color_override("font_color", COLOR_MUTED)
	chip.add_theme_color_override("font_hover_color", COLOR_TEXT)
	chip.add_theme_color_override("font_pressed_color", COLOR_GOLD_BRIGHT)
	chip.add_theme_color_override("font_disabled_color", Color("#515d70"))


func _make_pill(text: String) -> Control:
	var panel := PanelContainer.new()
	# 触屏滚动放行（各处纯展示面板同理）：Godot 4 中 PanelContainer 默认
	# mouse_filter=STOP，会截住手指拖动事件，外层 ScrollContainer 收不到
	# 滑动，只能拖细滚动条。纯展示控件设 PASS 让拖动继续冒泡给滚动容器；
	# 容器内的按钮/输入框是子控件，照常接收各自事件，不受影响。
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var style := _panel_style(Color(0.94, 0.77, 0.42, 0.1), Color(0.94, 0.77, 0.42, 0.32), 10, 1)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", style)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", COLOR_GOLD)
	panel.add_child(label)
	return panel


# ------------------------------------------------------------------- layout

func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = COLOR_BG
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var glow := TextureRect.new()
	glow.texture = _vertical_gradient(COLOR_BG_TOP, COLOR_BG)
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(glow)

	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", 18)
	outer.add_theme_constant_override("margin_right", 18)
	outer.add_theme_constant_override("margin_top", 20)
	outer.add_theme_constant_override("margin_bottom", 0)
	add_child(outer)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	outer.add_child(column)

	main_tabs = TabContainer.new()
	main_tabs.tabs_visible = false
	main_tabs.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	main_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_tabs.tab_changed.connect(_on_tab_changed)
	column.add_child(main_tabs)

	var home_page := _make_page("首页")
	var home_scroll := ScrollContainer.new()
	home_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	home_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_touch_scrollbar(home_scroll)
	home_page.add_child(home_scroll)
	var home_body := VBoxContainer.new()
	home_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_body.add_theme_constant_override("separation", 14)
	home_scroll.add_child(home_body)
	_build_home(home_body)

	var tasks_page := _make_page("任务")
	_build_tasks_page(tasks_page)

	var report_page := _make_page("日报")
	_build_report_page(report_page)

	var player_page := _make_page("查人")
	_build_player_page(player_page)

	var logs_page := _make_page("日志")
	_build_log_page(logs_page)

	column.add_child(_build_bottom_nav())
	_update_nav(0)
	_build_settings_overlay()


func _make_page(page_name: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.name = page_name
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 12)
	main_tabs.add_child(page)
	return page


func _build_material_card(body: VBoxContainer) -> void:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，首页滑动不被卡片截住
	card.add_theme_stylebox_override("panel", _card_style())
	body.add_child(card)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 10)
	card.add_child(inner)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	inner.add_child(head)

	var title := Label.new()
	title.text = "材料汇总"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	head.add_child(title)

	head.add_child(_make_pill("%d 类 · %d 项" % [MaterialCatalogScript.group_count(), MaterialCatalogScript.item_count()]))

	inner.add_child(_make_muted_label("系统商店可兑换材料，按玩法分类，点击分类查看明细。"))
	_build_material_stock_panel(inner)
	_build_material_task_panel(inner)

	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 8)
	chips.add_theme_constant_override("v_separation", 8)
	inner.add_child(chips)

	var group := ButtonGroup.new()
	material_category_buttons.clear()
	for index in range(MaterialCatalogScript.GROUPS.size()):
		var group_data: Dictionary = MaterialCatalogScript.GROUPS[index]
		var chip := Button.new()
		chip.text = str(group_data.get("name", ""))
		chip.focus_mode = Control.FOCUS_NONE
		# 允许手指从分类按钮上起手拖动首页
		chip.mouse_filter = Control.MOUSE_FILTER_PASS
		chip.toggle_mode = true
		chip.button_group = group
		chip.add_theme_font_size_override("font_size", 14)
		_apply_task_chip_style(chip)
		chip.pressed.connect(_on_material_category_pressed.bind(index))
		chips.add_child(chip)
		material_category_buttons.append(chip)

	var detail_panel := PanelContainer.new()
	var detail_style := _panel_style(Color("#0a1322"), Color("#1f3554"), 14, 1)
	detail_style.content_margin_left = 14
	detail_style.content_margin_right = 14
	detail_style.content_margin_top = 12
	detail_style.content_margin_bottom = 12
	detail_panel.add_theme_stylebox_override("panel", detail_style)
	inner.add_child(detail_panel)

	# 固定高度视口 + 内部滚动：无论选中哪个分类，明细区高度恒定，
	# 避免切换分类时材料卡片和下方内容上下跳动
	material_detail_scroll = ScrollContainer.new()
	material_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	material_detail_scroll.custom_minimum_size = Vector2(0, MATERIAL_DETAIL_VIEWPORT_HEIGHT)
	_apply_touch_scrollbar(material_detail_scroll)
	detail_panel.add_child(material_detail_scroll)

	material_detail_box = VBoxContainer.new()
	material_detail_box.add_theme_constant_override("separation", 8)
	material_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	material_detail_scroll.add_child(material_detail_box)

	material_active_index = 0
	if not material_category_buttons.is_empty():
		material_category_buttons[0].set_pressed_no_signal(true)
	_refresh_material_detail()


func _on_material_category_pressed(index: int) -> void:
	if index < 0 or index >= material_category_buttons.size():
		return
	material_active_index = index
	for i in range(material_category_buttons.size()):
		material_category_buttons[i].set_pressed_no_signal(i == index)
	_refresh_material_detail(true)


func _build_material_stock_panel(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，滑动不被卡片截住
	var style := _panel_style(Color("#0a1322"), Color(COLOR_GOLD_DEEP, 0.38), 12, 1)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var title := Label.new()
	title.text = "我的库存"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	head.add_child(title)

	material_refresh_button = _make_button("刷 新", 34, 13)
	material_refresh_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	material_refresh_button.custom_minimum_size = Vector2(76, 34)
	_apply_small_button(material_refresh_button)
	material_refresh_button.pressed.connect(_on_material_refresh_pressed)
	head.add_child(material_refresh_button)

	material_summary_box = VBoxContainer.new()
	material_summary_box.add_theme_constant_override("separation", 6)
	box.add_child(material_summary_box)
	_refresh_material_stock_ui()


func _build_material_task_panel(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，滑动不被卡片截住
	var style := _panel_style(Color("#0a1322"), Color(COLOR_CARD_BORDER, 0.9), 12, 1)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var title := Label.new()
	title.text = "今日任务"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	head.add_child(title)

	material_task_toggle = _make_button("展开明细", 34, 13)
	material_task_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	material_task_toggle.custom_minimum_size = Vector2(92, 34)
	material_task_toggle.visible = false
	_apply_small_button(material_task_toggle)
	material_task_toggle.pressed.connect(_on_material_task_toggle_pressed)
	head.add_child(material_task_toggle)

	material_task_box = VBoxContainer.new()
	material_task_box.add_theme_constant_override("separation", 6)
	box.add_child(material_task_box)
	_refresh_material_task_ui()


func _on_material_task_toggle_pressed() -> void:
	material_task_detail_open = not material_task_detail_open
	_refresh_material_task_ui()


## 依据今日日志与运行记录，汇总每个玩法任务的完成状态
func _refresh_material_task_ui() -> void:
	if material_task_box == null:
		return
	for child in material_task_box.get_children():
		material_task_box.remove_child(child)
		child.queue_free()

	if material_task_toggle != null:
		material_task_toggle.text = "收起明细" if material_task_detail_open else "展开明细"

	if active_qq.is_empty():
		if material_task_toggle != null:
			material_task_toggle.visible = false
		material_task_box.add_child(_make_muted_label("登录账号后显示今日任务执行情况。"))
		return

	var today := DailyReportScript.today_string()
	var entries: Array = DailyReportScript.read_log(active_qq, today)
	_add_activity_score_row(entries)
	var runs: Array = DailyReportScript.load_runs(active_qq, today)
	var status: Dictionary = DailyReportScript.task_status(task_catalog, entries, runs)
	if not bool(status.get("has_activity", false)):
		if material_task_toggle != null:
			material_task_toggle.visible = false
		material_task_box.add_child(_make_muted_label("今日还没有任务记录，执行「全部任务」后会在这里汇总。"))
		return

	if material_task_toggle != null:
		material_task_toggle.visible = true

	var done: Array = status.get("done", [])
	var failed: Array = status.get("failed", [])
	var skipped: Array = status.get("skipped", [])
	var not_run: Array = status.get("not_run", [])
	var total := int(status.get("total", 0))

	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 6)
	material_task_box.add_child(stats)
	stats.add_child(_make_stock_stat(str(done.size()), "已完成", COLOR_SUCCESS))
	stats.add_child(_make_stock_stat(
		str(failed.size()),
		"失败",
		COLOR_ERROR if not failed.is_empty() else COLOR_MUTED
	))
	stats.add_child(_make_stock_stat(str(skipped.size()), "已跳过", COLOR_WARNING))
	stats.add_child(_make_stock_stat(str(not_run.size()), "未运行", COLOR_MUTED))

	var summary := Label.new()
	summary.text = _material_task_summary(done.size(), failed.size(), skipped.size(), not_run.size(), total)
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_font_size_override("font_size", 12)
	summary.add_theme_color_override("font_color", COLOR_TEXT)
	material_task_box.add_child(summary)

	if not failed.is_empty():
		material_task_box.add_child(_make_alert_label("失败：%s" % _join_task_reasons(failed, 8)))
	if not not_run.is_empty():
		material_task_box.add_child(_make_muted_label("未运行：%s（可在任务页单独执行）" % _join_task_names(not_run, 20)))

	if not material_task_detail_open:
		return

	if not not_run.is_empty():
		_add_task_detail_group("未运行", COLOR_MUTED, _join_task_names(not_run, not_run.size()))
	if not failed.is_empty():
		_add_task_detail_group("失败", COLOR_ERROR, _join_task_reasons(failed, failed.size()))
	if not skipped.is_empty():
		_add_task_detail_group("已跳过", COLOR_WARNING, _join_task_reasons(skipped, skipped.size()))
	if not done.is_empty():
		_add_task_detail_group("已完成", COLOR_SUCCESS, _join_task_names(done, done.size()))


func _material_task_summary(
	done_count: int,
	failed_count: int,
	skipped_count: int,
	not_run_count: int,
	total: int
) -> String:
	if not_run_count > 0:
		return "今日已执行 %d/%d 项，还有 %d 项未运行。" % [done_count + failed_count, total, not_run_count]
	if failed_count > 0:
		return "今日任务已执行完（共 %d 项），其中 %d 项失败。" % [total, failed_count]
	if skipped_count > 0:
		return "今日 %d 项任务已全部执行，%d 项因活动未开放或条件不满足跳过。" % [total, skipped_count]
	return "今日 %d 项任务已全部完成。" % total


func _add_task_detail_group(title: String, title_color: Color, body: String) -> void:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", title_color)
	material_task_box.add_child(label)
	material_task_box.add_child(_make_muted_label(body))


func _join_task_names(names: Array, limit: int) -> String:
	var text := ""
	var count := mini(names.size(), limit)
	for i in range(count):
		if i > 0:
			text += "、"
		text += str(names[i])
	if names.size() > count:
		text += " 等 %d 项" % names.size()
	return text


func _join_task_reasons(rows: Array, limit: int) -> String:
	var text := ""
	var count := mini(rows.size(), limit)
	for i in range(count):
		if i > 0:
			text += "、"
		var row: Dictionary = rows[i]
		var reason := str(row.get("reason", ""))
		if reason.is_empty():
			text += str(row.get("name", ""))
		else:
			text += "%s（%s）" % [row.get("name", ""), reason]
	if rows.size() > count:
		text += " 等 %d 项" % rows.size()
	return text


## 今日活跃度：优先使用背包刷新时顺带读取的实时值，失败时回退到今日日志
func _add_activity_score_row(entries: Array) -> void:
	var score := ""
	if activity_score_qq == active_qq and not activity_score.is_empty():
		score = activity_score
	else:
		score = _activity_score_from_entries(entries)
	if score.is_empty():
		return
	var label := Label.new()
	var target_text := "（目标 %d）" % activity_target
	if activity_target == 115:
		target_text = "（目标 115，含斗豆兑换）"
	label.text = "今日活跃度 %s 分%s" % [score, target_text]
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", COLOR_SUCCESS if int(score) >= activity_target else COLOR_TEXT)
	material_task_box.add_child(label)


func _activity_score_from_entries(entries: Array) -> String:
	for index in range(entries.size() - 1, -1, -1):
		var message := str(entries[index].get("message", ""))
		var at := message.find("今日活跃度")
		if at < 0:
			continue
		var score := _leading_digits(message.substr(at + "今日活跃度".length()))
		if not score.is_empty():
			return score
	return ""


func _leading_digits(text: String) -> String:
	var digits := ""
	for ch in text:
		if ch >= "0" and ch <= "9":
			digits += ch
		elif not digits.is_empty():
			break
	return digits


func _on_material_refresh_pressed() -> void:
	_refresh_material_stock(true)


## 账号切换时先显示本机保存的最近一次快照，再联网刷新
func _load_material_stock_cache() -> void:
	material_stock = {}
	material_stock_dates = {}
	material_stock_day = ""
	material_stock_error = ""
	material_stock_qq = ""
	material_stock_state = "idle"
	if active_qq.is_empty():
		return
	material_stock_dates = MaterialStockScript.load_days(active_qq)
	var dates := MaterialStockScript.sorted_dates(material_stock_dates)
	if dates.is_empty():
		return
	material_stock_day = str(dates[dates.size() - 1])
	material_stock = material_stock_dates[material_stock_day]
	material_stock_state = "cached"


func _refresh_material_stock(force := false) -> void:
	if material_stock_loading:
		return
	if active_qq.is_empty():
		material_stock_state = "idle"
		_refresh_material_stock_ui()
		_refresh_material_detail()
		return
	if not force and material_stock_qq == active_qq and material_stock_state == "ready":
		return
	var accounts := store.load_all()
	var cookie := str(accounts.get(active_qq, {}).get("cookie", ""))
	if cookie.is_empty():
		material_stock_state = "error"
		material_stock_error = "当前账号 Cookie 缺失，请重新登录后再刷新。"
		_refresh_material_stock_ui()
		_refresh_material_detail()
		return

	var request_qq := active_qq
	material_stock_loading = true
	material_stock_state = "loading"
	material_stock_error = ""
	_refresh_material_stock_ui()

	var client := DldClientScript.new()
	client.configure(request_qq, cookie)
	client.request_log.connect(_on_client_log)
	add_child(client)
	var response: Dictionary = await client.get_json(MaterialStockScript.query_path(request_qq))
	var liveness_response: Dictionary = await client.get_json("cmd=liveness")
	client.queue_free()
	material_stock_loading = false
	if not is_inside_tree():
		return
	if request_qq != active_qq:
		# 请求期间切换了账号：结果只写入该账号的快照，不覆盖当前账号界面
		if bool(response.get("ok", false)):
			MaterialStockScript.record_snapshot(request_qq, MaterialStockScript.parse_bag_counts(response.get("data", {})))
		return

	var liveness_data: Variant = liveness_response.get("data", {})
	if bool(liveness_response.get("ok", false)) and liveness_data is Dictionary:
		var score := _leading_digits(str(liveness_data.get("liveness", "")))
		if not score.is_empty():
			activity_score = score
			activity_score_qq = request_qq

	var data: Variant = response.get("data", {})
	if not bool(response.get("ok", false)) or not (data is Dictionary):
		material_stock_state = "error"
		material_stock_error = "背包读取失败：%s" % str(response.get("error", "网络错误"))
		_refresh_material_stock_ui()
		_refresh_material_detail()
		return
	var data_dict: Dictionary = data
	var counts := MaterialStockScript.parse_bag_counts(data_dict)
	if not MaterialStockScript.is_ok_response(data_dict) or counts.is_empty():
		material_stock_state = "error"
		var message := str(data_dict.get("msg", "")).strip_edges()
		material_stock_error = "背包接口返回异常：%s" % (message if not message.is_empty() else "没有读到物品数据")
		_refresh_material_stock_ui()
		_refresh_material_detail()
		return

	material_stock = counts
	material_stock_qq = request_qq
	material_stock_day = MaterialStockScript.today_string()
	material_stock_dates = MaterialStockScript.record_snapshot(request_qq, counts)
	material_stock_state = "ready"
	_refresh_material_stock_ui()
	_refresh_material_detail()


func _refresh_material_stock_ui() -> void:
	if material_summary_box == null:
		return
	_refresh_material_task_ui()
	for child in material_summary_box.get_children():
		material_summary_box.remove_child(child)
		child.queue_free()

	if material_refresh_button != null:
		material_refresh_button.disabled = material_stock_loading or active_qq.is_empty()
		material_refresh_button.text = "读取中" if material_stock_loading else "刷 新"

	if active_qq.is_empty():
		material_summary_box.add_child(_make_muted_label("登录账号后自动读取游戏背包，并按天统计材料净增。"))
		return

	if material_stock.is_empty():
		if material_stock_loading:
			material_summary_box.add_child(_make_muted_label("正在读取游戏背包…"))
		elif material_stock_state == "error" and not material_stock_error.is_empty():
			material_summary_box.add_child(_make_alert_label(material_stock_error))
		else:
			material_summary_box.add_child(_make_muted_label("尚未读取库存，点击右上角「刷新」获取。"))
		return

	var prev_day := MaterialStockScript.previous_date(material_stock_dates, material_stock_day)
	var total := MaterialStockScript.total_owned(material_stock)
	var kinds := MaterialStockScript.collected_kinds(material_stock)
	var kind_total := MaterialStockScript.unique_catalog_names().size()

	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 6)
	material_summary_box.add_child(stats)
	stats.add_child(_make_stock_stat(_format_amount(total), "材料总数"))
	stats.add_child(_make_stock_stat("%d/%d" % [kinds, kind_total], "已收集种类"))

	var delta_text := "—"
	var delta_caption := "暂无对比"
	var delta_color := COLOR_MUTED
	if not prev_day.is_empty():
		var delta := total - MaterialStockScript.total_owned(material_stock_dates[prev_day])
		delta_text = ("+%d" % delta) if delta > 0 else str(delta)
		delta_caption = "较 " + _short_date(prev_day)
		if delta > 0:
			delta_color = COLOR_SUCCESS
		elif delta < 0:
			delta_color = COLOR_ERROR
	stats.add_child(_make_stock_stat(delta_text, delta_caption, delta_color))

	var meta := Label.new()
	meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta.add_theme_font_size_override("font_size", 11)
	meta.add_theme_color_override("font_color", Color(COLOR_MUTED, 0.85))
	var day_text := _short_date(material_stock_day) if not material_stock_day.is_empty() else "—"
	if material_stock_loading:
		meta.text = "正在刷新…（当前显示 %s 的记录）" % day_text
	elif material_stock_state == "error":
		meta.text = "刷新失败，当前显示 %s 的记录" % day_text
	elif material_stock_state == "cached":
		meta.text = "上次记录于 %s，点击「刷新」更新" % day_text
	else:
		meta.text = "更新于 %s %s" % [day_text, Time.get_time_string_from_system().substr(0, 5)]
	material_summary_box.add_child(meta)

	var history := MaterialStockScript.recent_history(material_stock_dates, MaterialStockScript.HISTORY_DAYS)
	var pieces: Array = []
	for entry in history:
		if not bool(entry.get("known", false)):
			continue
		var day_delta := int(entry.get("delta", 0))
		pieces.append("%s %s%d" % [
			_short_date(str(entry.get("date", ""))),
			"+" if day_delta > 0 else "",
			day_delta,
		])
	if not pieces.is_empty():
		var history_text := "每日净增："
		for i in range(pieces.size()):
			if i > 0:
				history_text += " · "
			history_text += str(pieces[i])
		var history_label := Label.new()
		history_label.text = history_text
		history_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		history_label.add_theme_font_size_override("font_size", 11)
		history_label.add_theme_color_override("font_color", COLOR_MUTED)
		material_summary_box.add_child(history_label)
	elif material_stock_state == "ready":
		material_summary_box.add_child(_make_muted_label("已记录今日库存，明天起显示每日净增。"))

	if material_stock_state == "error" and not material_stock_error.is_empty():
		material_summary_box.add_child(_make_alert_label(material_stock_error))


func _make_stock_stat(value_text: String, caption: String, value_color := COLOR_TEXT) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 1)

	var value := Label.new()
	value.text = value_text
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size", 20)
	value.add_theme_color_override("font_color", value_color)
	box.add_child(value)

	var label := Label.new()
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", COLOR_MUTED)
	box.add_child(label)
	return box


func _make_alert_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", COLOR_ERROR)
	return label


func _short_date(date: String) -> String:
	if date.length() >= 10:
		return date.substr(5)
	return date


func _format_amount(value: int) -> String:
	var digits := str(absi(value))
	var out := ""
	var count := 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if value < 0 else "") + out


func _refresh_material_detail(reset_scroll := false) -> void:
	if material_detail_box == null:
		return
	# 切换分类时内部滚动回到顶部；库存/账号等其它刷新路径保持当前位置
	if reset_scroll and material_detail_scroll != null:
		material_detail_scroll.scroll_vertical = 0
	for child in material_detail_box.get_children():
		material_detail_box.remove_child(child)
		child.queue_free()

	var group_data: Dictionary = MaterialCatalogScript.GROUPS[material_active_index]
	var sections: Array = group_data.get("sections", [])
	var items: Array = []
	for section in sections:
		items.append_array(section.get("items", []))

	var stock_ready := not material_stock.is_empty()

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	material_detail_box.add_child(head)

	var name_label := Label.new()
	name_label.text = str(group_data.get("name", ""))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 19)
	name_label.add_theme_color_override("font_color", COLOR_GOLD)
	head.add_child(name_label)

	var alias := str(group_data.get("alias", ""))
	if not alias.is_empty():
		var alias_label := Label.new()
		alias_label.text = alias
		alias_label.add_theme_font_size_override("font_size", 12)
		alias_label.add_theme_color_override("font_color", COLOR_MUTED)
		head.add_child(alias_label)

	var count_text := "%d 项" % items.size()
	if stock_ready:
		var owned := MaterialStockScript.items_owned(items, material_stock)
		var stock_total := MaterialStockScript.items_total(items, material_stock)
		count_text = "%d 项 · 已有 %d · 共 %s 个" % [items.size(), owned, _format_amount(stock_total)]
	var count_label := Label.new()
	count_label.text = count_text
	count_label.add_theme_font_size_override("font_size", 12)
	count_label.add_theme_color_override("font_color", COLOR_MUTED)
	head.add_child(count_label)

	for section in sections:
		var section_title := str(section.get("title", ""))
		if not section_title.is_empty():
			var tier := Label.new()
			tier.text = "· " + section_title
			tier.add_theme_font_size_override("font_size", 12)
			tier.add_theme_color_override("font_color", Color(COLOR_GOLD, 0.85))
			material_detail_box.add_child(tier)

		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 8)
		material_detail_box.add_child(flow)
		for item in section.get("items", []):
			flow.add_child(_make_material_chip(item))


func _make_material_chip(item: Variant) -> Control:
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _panel_style(Color(0.94, 0.77, 0.42, 0.05), Color(0.94, 0.77, 0.42, 0.2), 9, 1)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	chip.add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	chip.add_child(box)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	box.add_child(name_row)

	var catalog_name := MaterialCatalogScript.item_name(item)
	var name_label := Label.new()
	name_label.text = catalog_name
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_color_override("font_color", COLOR_TEXT)
	name_row.add_child(name_label)

	var stock_ready := not material_stock.is_empty()
	var prev_day := MaterialStockScript.previous_date(material_stock_dates, material_stock_day) if stock_ready else ""
	if stock_ready:
		var amount := MaterialStockScript.item_count(catalog_name, material_stock)
		var amount_label := Label.new()
		amount_label.text = "×%s" % _format_amount(amount)
		amount_label.add_theme_font_size_override("font_size", 12)
		amount_label.add_theme_color_override("font_color", COLOR_GOLD_BRIGHT if amount > 0 else Color(COLOR_MUTED, 0.5))
		name_row.add_child(amount_label)
		if not prev_day.is_empty():
			var delta := amount - MaterialStockScript.item_count(catalog_name, material_stock_dates[prev_day])
			if delta != 0:
				var delta_label := Label.new()
				delta_label.text = ("+%s" % _format_amount(delta)) if delta > 0 else _format_amount(delta)
				delta_label.add_theme_font_size_override("font_size", 10)
				delta_label.add_theme_color_override("font_color", COLOR_SUCCESS if delta > 0 else COLOR_ERROR)
				name_row.add_child(delta_label)

	var note := MaterialCatalogScript.item_note(item)
	if not note.is_empty():
		var note_label := Label.new()
		note_label.text = note
		note_label.add_theme_font_size_override("font_size", 10)
		note_label.add_theme_color_override("font_color", COLOR_GOLD_DEEP)
		box.add_child(note_label)
	elif stock_ready and catalog_name.contains("、"):
		var matched := MaterialStockScript.resolve_bag_names(catalog_name, material_stock)
		if matched.size() > 1:
			var matched_text := ""
			for i in range(matched.size()):
				if i > 0:
					matched_text += " + "
				matched_text += str(matched[i])
			var matched_label := Label.new()
			matched_label.text = "= " + matched_text
			matched_label.add_theme_font_size_override("font_size", 10)
			matched_label.add_theme_color_override("font_color", COLOR_GOLD_DEEP)
			box.add_child(matched_label)
	return chip


func _build_home(body: VBoxContainer) -> void:
	body.add_child(_spacer(2))

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	body.add_child(header)

	avatar_button = Button.new()
	avatar_button.text = "乐"
	avatar_button.custom_minimum_size = Vector2(66, 66)
	avatar_button.focus_mode = Control.FOCUS_NONE
	# 首页在 ScrollContainer 内，按钮需放行拖动事件，避免手指压在按钮上滑不动
	avatar_button.mouse_filter = Control.MOUSE_FILTER_PASS
	avatar_button.tooltip_text = "点击登录 / 管理账号"
	avatar_button.add_theme_font_size_override("font_size", 28)
	avatar_button.pressed.connect(_on_avatar_pressed)
	header.add_child(avatar_button)
	_update_avatar_style(false)

	var identity := VBoxContainer.new()
	identity.add_theme_constant_override("separation", 4)
	identity.alignment = BoxContainer.ALIGNMENT_CENTER
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(identity)

	account_name_label = Label.new()
	account_name_label.text = "未登录"
	account_name_label.add_theme_font_size_override("font_size", 26)
	account_name_label.add_theme_color_override("font_color", COLOR_TEXT)
	identity.add_child(account_name_label)

	account_status_label = Label.new()
	account_status_label.text = "点击头像或「QQ 一键登录」，直接进入游戏"
	account_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	account_status_label.add_theme_font_size_override("font_size", 13)
	account_status_label.add_theme_color_override("font_color", COLOR_MUTED)
	identity.add_child(account_status_label)

	var hero := PanelContainer.new()
	hero.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，滑动不被卡片截住
	var hero_style := _panel_style(COLOR_CARD, Color("#2a4468"), 22, 1)
	hero_style.content_margin_left = 24
	hero_style.content_margin_right = 24
	hero_style.content_margin_top = 22
	hero_style.content_margin_bottom = 22
	hero.add_theme_stylebox_override("panel", hero_style)
	body.add_child(hero)

	var hero_body := VBoxContainer.new()
	hero_body.add_theme_constant_override("separation", 8)
	hero.add_child(hero_body)

	var kicker := Label.new()
	kicker.text = "Q 宠大乐斗 · 助手入口"
	kicker.add_theme_font_size_override("font_size", 13)
	kicker.add_theme_color_override("font_color", COLOR_GOLD)
	hero_body.add_child(kicker)

	var wordmark := Label.new()
	wordmark.text = "大乐斗"
	wordmark.add_theme_font_size_override("font_size", 54)
	wordmark.add_theme_color_override("font_color", COLOR_TEXT)
	wordmark.add_theme_color_override("font_shadow_color", Color(0.94, 0.76, 0.42, 0.35))
	wordmark.add_theme_constant_override("shadow_offset_x", 0)
	wordmark.add_theme_constant_override("shadow_offset_y", 3)
	hero_body.add_child(wordmark)

	var tagline := Label.new()
	tagline.text = "原生 Ruffle 引擎流畅运行，日常任务与社交面板一站直达。"
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tagline.add_theme_font_size_override("font_size", 14)
	tagline.add_theme_color_override("font_color", COLOR_MUTED)
	hero_body.add_child(tagline)

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 8)
	hero_body.add_child(chip_row)
	chip_row.add_child(_make_pill("任务库 %d 项" % task_catalog.size()))
	chip_row.add_child(_make_pill("原生运行"))
	chip_row.add_child(_make_pill("本机存储"))

	game_button = _make_button("开 始 游 戏", 70, 24)
	_apply_gold_button(game_button)
	game_button.pressed.connect(_on_primary_game_pressed)
	body.add_child(game_button)

	var cta_hint := Label.new()
	cta_hint.text = "已登录时直接进入游戏；未登录将先打开 QQ 登录"
	cta_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cta_hint.add_theme_font_size_override("font_size", 12)
	cta_hint.add_theme_color_override("font_color", COLOR_MUTED)
	body.add_child(cta_hint)

	replay_button = _make_button("战 斗 回 放", 54, 19)
	_apply_outline_button(replay_button)
	replay_button.pressed.connect(_on_open_replay)
	body.add_child(replay_button)

	var replay_hint := Label.new()
	replay_hint.text = "进入游戏后打开「功能 → 战斗回放」，自动缓存记录，点击即可播放"
	replay_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	replay_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	replay_hint.add_theme_font_size_override("font_size", 12)
	replay_hint.add_theme_color_override("font_color", COLOR_MUTED)
	body.add_child(replay_hint)

	_build_material_card(body)

	var account_card := PanelContainer.new()
	account_card.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，滑动不被卡片截住
	account_card.add_theme_stylebox_override("panel", _card_style())
	body.add_child(account_card)

	var account_body := VBoxContainer.new()
	account_body.add_theme_constant_override("separation", 10)
	account_card.add_child(account_body)

	var account_title := Label.new()
	account_title.text = "账号与登录"
	account_title.add_theme_font_size_override("font_size", 20)
	account_title.add_theme_color_override("font_color", COLOR_TEXT)
	account_body.add_child(account_title)

	var account_hint := Label.new()
	account_hint.text = "QQ 网页登录后自动提取 Cookie，仅保存在本机应用私有目录。"
	account_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	account_hint.add_theme_font_size_override("font_size", 13)
	account_hint.add_theme_color_override("font_color", COLOR_MUTED)
	account_body.add_child(account_hint)

	cookie_login_button = _make_button("QQ 一键登录", 54, 19)
	_apply_outline_button(cookie_login_button)
	cookie_login_button.pressed.connect(_on_open_cookie_login)
	account_body.add_child(cookie_login_button)

	var account_row := HBoxContainer.new()
	account_row.add_theme_constant_override("separation", 8)
	account_body.add_child(account_row)

	account_option = OptionButton.new()
	account_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	account_option.item_selected.connect(_on_account_selected)
	_apply_option_button(account_option)
	account_row.add_child(account_option)

	delete_button = _make_button("删除", 46, 15)
	delete_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	delete_button.custom_minimum_size = Vector2(84, 46)
	_apply_small_button(delete_button)
	delete_button.pressed.connect(_on_delete_account)
	account_row.add_child(delete_button)

	manual_toggle_button = Button.new()
	manual_toggle_button.text = "手动输入 Cookie ▾"
	manual_toggle_button.flat = true
	manual_toggle_button.focus_mode = Control.FOCUS_NONE
	manual_toggle_button.mouse_filter = Control.MOUSE_FILTER_PASS
	manual_toggle_button.add_theme_font_size_override("font_size", 14)
	manual_toggle_button.add_theme_color_override("font_color", COLOR_MUTED)
	manual_toggle_button.add_theme_color_override("font_hover_color", COLOR_GOLD)
	manual_toggle_button.pressed.connect(_toggle_manual_cookie)
	account_body.add_child(manual_toggle_button)

	manual_cookie_box = VBoxContainer.new()
	manual_cookie_box.add_theme_constant_override("separation", 8)
	manual_cookie_box.visible = false
	account_body.add_child(manual_cookie_box)

	cookie_edit = TextEdit.new()
	cookie_edit.custom_minimum_size = Vector2(0, 104)
	cookie_edit.placeholder_text = "openId=...; accessToken=...; newuin=123456789"
	cookie_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_apply_text_edit(cookie_edit)
	manual_cookie_box.add_child(cookie_edit)

	save_button = _make_button("保存并校验", 48, 17)
	_apply_outline_button(save_button)
	save_button.pressed.connect(_on_save_and_verify)
	manual_cookie_box.add_child(save_button)

	status_label = Label.new()
	status_label.text = "尚未选择账号"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 13)
	status_label.add_theme_color_override("font_color", COLOR_MUTED)
	account_body.add_child(status_label)

	var footer := Label.new()
	footer.text = "仅供个人学习与账号自用。接口自动化可能违反游戏服务条款，请自行评估账号风险。"
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_theme_font_size_override("font_size", 11)
	footer.add_theme_color_override("font_color", Color("#5f718c"))
	body.add_child(footer)
	body.add_child(_spacer(6))


func _build_tasks_page(body: VBoxContainer) -> void:
	body.add_child(_spacer(2))

	var title_row := HBoxContainer.new()
	body.add_child(title_row)

	var title := Label.new()
	title.text = "任务中心"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	title_row.add_child(title)

	var title_hint := Label.new()
	title_hint.text = "原生任务库" if native_mode else "基础任务"
	title_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_hint.add_theme_font_size_override("font_size", 13)
	title_hint.add_theme_color_override("font_color", COLOR_MUTED)
	title_row.add_child(title_hint)

	var settings_button := _make_button("设置", 34, 13)
	settings_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	settings_button.custom_minimum_size = Vector2(64, 34)
	_apply_small_button(settings_button)
	settings_button.pressed.connect(_open_settings)
	title_row.add_child(settings_button)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 8)
	body.add_child(preset_row)

	select_daily_button = _make_button("全部任务", 44, 15)
	select_daily_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(select_daily_button)
	select_daily_button.pressed.connect(_on_select_daily)
	preset_row.add_child(select_daily_button)

	clear_tasks_button = _make_button("清空", 44, 15)
	clear_tasks_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(clear_tasks_button)
	clear_tasks_button.pressed.connect(_on_clear_tasks)
	preset_row.add_child(clear_tasks_button)

	view_logs_button = _make_button("日志", 44, 15)
	view_logs_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(view_logs_button)
	view_logs_button.pressed.connect(_scroll_to_logs)
	preset_row.add_child(view_logs_button)

	run_button = _make_button("运行选中任务", 60, 20)
	_apply_gold_button(run_button)
	run_button.pressed.connect(_on_run_tasks)
	body.add_child(run_button)

	_build_changmeng_card(body)
	_build_scene_card(body)
	if native_mode:
		_build_time_task_card(body)
	_build_task_category_tabs(body)

	task_search = LineEdit.new()
	task_search.placeholder_text = "搜索任务名称或 ID"
	task_search.clear_button_enabled = true
	task_search.custom_minimum_size = Vector2(0, 48)
	_apply_line_edit(task_search)
	task_search.text_changed.connect(_on_task_search_changed)
	body.add_child(task_search)

	task_count_label = Label.new()
	task_count_label.add_theme_font_size_override("font_size", 13)
	task_count_label.add_theme_color_override("font_color", COLOR_MUTED)
	body.add_child(task_count_label)

	var task_scroll := ScrollContainer.new()
	task_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	task_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	task_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_touch_scrollbar(task_scroll)
	body.add_child(task_scroll)

	task_grid = GridContainer.new()
	task_grid.columns = 2
	task_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	task_grid.add_theme_constant_override("h_separation", 10)
	task_grid.add_theme_constant_override("v_separation", 8)
	task_scroll.add_child(task_grid)
	# 启动时不按分类自动全选：运行范围完全由用户勾选决定，
	# 分类批量选择只在用户主动切换分类标签时发生
	_render_task_checks("")


## 江湖长梦副本每天的次数直接写在 config/<QQ>.json 里，
## 与原生运行时读取的是同一份文件，因此这里用 FileAccess 直接读写。
func _build_changmeng_card(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	var style := _panel_style(Color("#0a1322"), Color(COLOR_CARD_BORDER, 0.9), 12, 1)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var title := Label.new()
	title.text = "江湖长梦 · 副本次数"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	head.add_child(title)

	changmeng_summary = Label.new()
	changmeng_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	changmeng_summary.add_theme_font_size_override("font_size", 12)
	changmeng_summary.add_theme_color_override("font_color", COLOR_MUTED)
	head.add_child(changmeng_summary)

	changmeng_toggle = _make_button("展开", 34, 13)
	changmeng_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	changmeng_toggle.custom_minimum_size = Vector2(76, 34)
	_apply_small_button(changmeng_toggle)
	changmeng_toggle.pressed.connect(_on_changmeng_toggle)
	head.add_child(changmeng_toggle)

	changmeng_panel = VBoxContainer.new()
	changmeng_panel.add_theme_constant_override("separation", 8)
	changmeng_panel.visible = changmeng_open
	box.add_child(changmeng_panel)

	changmeng_panel.add_child(_make_muted_label("每个副本每天最多执行几次，0 表示不执行；香炉不足时按实际数量执行。"))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	changmeng_panel.add_child(grid)

	changmeng_edits.clear()
	for copy_name in CHANGMENG_COPIES:
		var label := Label.new()
		label.text = copy_name
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", COLOR_TEXT)
		grid.add_child(label)

		var edit := LineEdit.new()
		edit.custom_minimum_size = Vector2(88, 44)
		edit.max_length = 3
		edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		edit.select_all_on_focus = true
		_apply_line_edit(edit)
		grid.add_child(edit)
		changmeng_edits[copy_name] = edit

	var save := _make_button("保存副本次数", 46, 16)
	_apply_gold_button(save)
	save.pressed.connect(_on_changmeng_save)
	changmeng_panel.add_child(save)

	changmeng_status = Label.new()
	changmeng_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	changmeng_status.add_theme_font_size_override("font_size", 12)
	changmeng_status.add_theme_color_override("font_color", COLOR_MUTED)
	changmeng_panel.add_child(changmeng_status)

	_refresh_changmeng_ui()
	_refresh_scene_ui()


func _on_changmeng_toggle() -> void:
	changmeng_open = not changmeng_open
	changmeng_panel.visible = changmeng_open
	changmeng_toggle.text = "收起" if changmeng_open else "展开"
	_refresh_changmeng_ui()
	_refresh_scene_ui()


func _account_config_path() -> String:
	return "user://config/%s.json" % active_qq


func _config_to_int(value: Variant) -> int:
	match typeof(value):
		TYPE_INT:
			return int(value)
		TYPE_FLOAT:
			return int(value)
		TYPE_STRING:
			var text := str(value).strip_edges()
			return int(text) if text.is_valid_int() else 0
	return 0


func _load_changmeng_limits() -> Dictionary:
	var limits := {}
	for copy_name in CHANGMENG_COPIES:
		limits[copy_name] = 0
	if active_qq.is_empty():
		return limits

	var path := _account_config_path()
	if not FileAccess.file_exists(path):
		return limits
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return limits
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return limits

	var section: Variant = parsed.get("江湖长梦", {})
	if typeof(section) != TYPE_DICTIONARY:
		return limits
	var copies: Variant = section.get("副本", {})
	if typeof(copies) != TYPE_DICTIONARY:
		return limits

	for copy_name in CHANGMENG_COPIES:
		limits[copy_name] = clampi(_config_to_int(copies.get(copy_name, 0)), 0, CHANGMENG_MAX_LIMIT)
	return limits


func _refresh_changmeng_ui() -> void:
	if changmeng_panel == null:
		return
	var limits := _load_changmeng_limits()
	var enabled_count := 0
	for copy_name in CHANGMENG_COPIES:
		var value := int(limits.get(copy_name, 0))
		if value > 0:
			enabled_count += 1
		var edit: LineEdit = changmeng_edits.get(copy_name)
		if edit != null:
			if not edit.has_focus():
				edit.text = str(value)
			edit.editable = not active_qq.is_empty()
	if changmeng_summary != null:
		if active_qq.is_empty():
			changmeng_summary.text = "请先登录账号"
			changmeng_summary.add_theme_color_override("font_color", COLOR_MUTED)
		elif enabled_count == 0:
			changmeng_summary.text = "未配置"
			changmeng_summary.add_theme_color_override("font_color", COLOR_WARNING)
		else:
			changmeng_summary.text = "%d / %d 已启用" % [enabled_count, CHANGMENG_COPIES.size()]
			changmeng_summary.add_theme_color_override("font_color", COLOR_SUCCESS)


func _set_changmeng_status(text: String, ok: bool) -> void:
	if changmeng_status == null:
		return
	changmeng_status.text = text
	changmeng_status.add_theme_color_override("font_color", COLOR_SUCCESS if ok else COLOR_ERROR)


## JSON 解析后所有数字都是 float，直接写回会变成 3.0，Rust 侧 serde 解析 u32 会报错。
## 因此把整数值的 float 转回 int。
func _config_json_integers(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			var number := float(value)
			if is_equal_approx(number, round(number)):
				return int(number)
			return number
		TYPE_ARRAY:
			var items := []
			for item in value:
				items.append(_config_json_integers(item))
			return items
		TYPE_DICTIONARY:
			var mapped := {}
			for key in value:
				mapped[key] = _config_json_integers(value[key])
			return mapped
	return value


func _on_changmeng_save() -> void:
	if active_qq.is_empty():
		_set_changmeng_status("请先登录 QQ 账号", false)
		return
	if task_running or busy:
		_set_changmeng_status("任务运行中，结束后再保存", false)
		return

	var limits := {}
	for copy_name in CHANGMENG_COPIES:
		var edit: LineEdit = changmeng_edits.get(copy_name)
		var raw := "0" if edit == null else edit.text.strip_edges()
		if raw.is_empty():
			raw = "0"
		if not raw.is_valid_int():
			_set_changmeng_status("「%s」不是有效数字" % copy_name, false)
			return
		var value := int(raw)
		if value < 0 or value > CHANGMENG_MAX_LIMIT:
			_set_changmeng_status("「%s」需在 0~%d 之间" % [copy_name, CHANGMENG_MAX_LIMIT], false)
			return
		limits[copy_name] = value

	var path := _account_config_path()
	var config: Variant = {}
	if FileAccess.file_exists(path):
		var reader := FileAccess.open(path, FileAccess.READ)
		if reader == null:
			_set_changmeng_status("读取配置失败：%s" % error_string(FileAccess.get_open_error()), false)
			return
		config = JSON.parse_string(reader.get_as_text())
		reader.close()
		if typeof(config) != TYPE_DICTIONARY:
			_set_changmeng_status("配置文件格式异常，为避免覆盖已放弃保存", false)
			return

	var section: Variant = config.get("江湖长梦", {})
	if typeof(section) != TYPE_DICTIONARY:
		section = {}
	var copies: Variant = section.get("副本", {})
	if typeof(copies) != TYPE_DICTIONARY:
		copies = {}
	for copy_name in CHANGMENG_COPIES:
		copies[copy_name] = int(limits[copy_name])
	section["副本"] = copies
	config["江湖长梦"] = section

	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("config"):
		dir.make_dir("config")

	var writer := FileAccess.open(path, FileAccess.WRITE)
	if writer == null:
		_set_changmeng_status("写入配置失败：%s" % error_string(FileAccess.get_open_error()), false)
		return
	writer.store_string(JSON.stringify(_config_json_integers(config), "\t", false))
	writer.close()

	_refresh_changmeng_ui()
	_refresh_scene_ui()
	_set_changmeng_status("已保存，下次运行「江湖长梦」时生效", true)
	_append_log("江湖长梦", "副本次数已保存：%d 个副本启用" % limits.values().filter(func(v): return int(v) > 0).size(), "success")


## 十二宫 / 幻境的挑战场景同样写在 config/<QQ>.json 里，
## 与原生运行时读取的是同一份文件；id 为 0 时保持原来自动选择最高进度的行为。
func _build_scene_card(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	var style := _panel_style(Color("#0a1322"), Color(COLOR_CARD_BORDER, 0.9), 12, 1)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var title := Label.new()
	title.text = "十二宫 / 幻境 · 场景选择"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	head.add_child(title)

	scene_summary = Label.new()
	scene_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	scene_summary.add_theme_font_size_override("font_size", 12)
	scene_summary.add_theme_color_override("font_color", COLOR_MUTED)
	head.add_child(scene_summary)

	scene_toggle = _make_button("展开", 34, 13)
	scene_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	scene_toggle.custom_minimum_size = Vector2(76, 34)
	_apply_small_button(scene_toggle)
	scene_toggle.pressed.connect(_on_scene_toggle)
	head.add_child(scene_toggle)

	scene_panel = VBoxContainer.new()
	scene_panel.add_theme_constant_override("separation", 8)
	scene_panel.visible = scene_open
	box.add_child(scene_panel)

	scene_panel.add_child(_make_muted_label("从列表选择要挑战的场景，已按推荐等级从低到高排列。「自动」＝跟随当前最高进度；配置超过进度时会自动退回最高场景。"))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	scene_panel.add_child(grid)

	scene_pickers.clear()
	for section_name in SCENE_FIELDS:
		var label := Label.new()
		label.text = SCENE_FIELDS[section_name]
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", COLOR_TEXT)
		grid.add_child(label)

		var picker := OptionButton.new()
		picker.custom_minimum_size = Vector2(160, 44)
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.clip_text = true
		_apply_option_button(picker)
		grid.add_child(picker)
		scene_pickers[section_name] = picker

	var save := _make_button("保存场景选择", 46, 16)
	_apply_gold_button(save)
	save.pressed.connect(_on_scene_save)
	scene_panel.add_child(save)

	scene_status = Label.new()
	scene_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scene_status.add_theme_font_size_override("font_size", 12)
	scene_status.add_theme_color_override("font_color", COLOR_MUTED)
	scene_panel.add_child(scene_status)

	_refresh_scene_ui()


func _on_scene_toggle() -> void:
	scene_open = not scene_open
	scene_panel.visible = scene_open
	scene_toggle.text = "收起" if scene_open else "展开"
	_refresh_scene_ui()


func _load_scene_ids() -> Dictionary:
	var ids := {}
	for section_name in SCENE_FIELDS:
		ids[section_name] = 0
	if active_qq.is_empty():
		return ids

	var path := _account_config_path()
	if not FileAccess.file_exists(path):
		return ids
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ids
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return ids

	for section_name in SCENE_FIELDS:
		var section: Variant = parsed.get(section_name, {})
		if typeof(section) != TYPE_DICTIONARY:
			continue
		ids[section_name] = maxi(_config_to_int(section.get("id", 0)), 0)
	return ids


## 玩法对应的场景表（已按等级从低到高排列）
func _scene_table(section_name: String) -> Array:
	if section_name == "十二宫":
		return SCENE_ZODIAC
	if section_name == "幻境":
		return SCENE_MISTY
	return []


## 场景 id 对应的显示名称
func _scene_name(section_name: String, scene_id: int) -> String:
	if scene_id <= 0:
		return "自动"
	for row in _scene_table(section_name):
		if int(row["id"]) == scene_id:
			return str(row["name"])
	return "id %d" % scene_id


## 用场景表重建下拉框，并选中已保存的 id
func _fill_scene_picker(section_name: String, picker: OptionButton, scene_id: int) -> void:
	picker.clear()
	picker.add_item("自动 · 当前最高进度", 0)
	for row in _scene_table(section_name):
		picker.add_item("%s · %s级" % [row["name"], row["level"]], int(row["id"]))

	var selected := -1
	for index in picker.item_count:
		if picker.get_item_id(index) == scene_id:
			selected = index
			break
	# 手工改过配置、id 不在场景表里时保留原值，避免保存时被重置
	if selected < 0 and scene_id > 0:
		picker.add_item("自定义 id %d" % scene_id, scene_id)
		selected = picker.item_count - 1
	picker.select(maxi(selected, 0))
	picker.disabled = active_qq.is_empty()


func _refresh_scene_ui() -> void:
	if scene_panel == null:
		return
	var ids := _load_scene_ids()
	var names := PackedStringArray()
	for section_name in SCENE_FIELDS:
		var value := int(ids.get(section_name, 0))
		names.append("%s %s" % [section_name, _scene_name(section_name, value)])
		var picker: OptionButton = scene_pickers.get(section_name)
		if picker != null:
			_fill_scene_picker(section_name, picker, value)
	if scene_summary == null:
		return
	if active_qq.is_empty():
		scene_summary.text = "请先登录账号"
		scene_summary.add_theme_color_override("font_color", COLOR_MUTED)
	else:
		scene_summary.text = " · ".join(names)
		var all_auto := ids.values().all(func(value): return int(value) == 0)
		scene_summary.add_theme_color_override("font_color", COLOR_MUTED if all_auto else COLOR_SUCCESS)


func _set_scene_status(text: String, ok: bool) -> void:
	if scene_status == null:
		return
	scene_status.text = text
	scene_status.add_theme_color_override("font_color", COLOR_SUCCESS if ok else COLOR_ERROR)


func _on_scene_save() -> void:
	if active_qq.is_empty():
		_set_scene_status("请先登录 QQ 账号", false)
		return
	if task_running or busy:
		_set_scene_status("任务运行中，结束后再保存", false)
		return

	var ids := {}
	for section_name in SCENE_FIELDS:
		var picker: OptionButton = scene_pickers.get(section_name)
		var value := 0
		if picker != null:
			value = maxi(picker.get_selected_id(), 0)
		ids[section_name] = value

	var path := _account_config_path()
	var config: Variant = {}
	if FileAccess.file_exists(path):
		var reader := FileAccess.open(path, FileAccess.READ)
		if reader == null:
			_set_scene_status("读取配置失败：%s" % error_string(FileAccess.get_open_error()), false)
			return
		config = JSON.parse_string(reader.get_as_text())
		reader.close()
		if typeof(config) != TYPE_DICTIONARY:
			_set_scene_status("配置文件格式异常，为避免覆盖已放弃保存", false)
			return

	for section_name in SCENE_FIELDS:
		var section: Variant = config.get(section_name, {})
		if typeof(section) != TYPE_DICTIONARY:
			section = {}
		section["id"] = int(ids[section_name])
		config[section_name] = section

	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("config"):
		dir.make_dir("config")

	var writer := FileAccess.open(path, FileAccess.WRITE)
	if writer == null:
		_set_scene_status("写入配置失败：%s" % error_string(FileAccess.get_open_error()), false)
		return
	writer.store_string(JSON.stringify(_config_json_integers(config), "\t", false))
	writer.close()

	_refresh_scene_ui()
	var picked := PackedStringArray()
	for section_name in SCENE_FIELDS:
		picked.append("%s %s" % [section_name, _scene_name(section_name, int(ids[section_name]))])
	_set_scene_status("已保存：%s，下次运行「十二宫」「幻境」时生效" % " · ".join(picked), true)


# ------------------------------------------------------ 限时任务提示

## 限时任务条目，门槛与原生任务源码逐一核对过：
## kind hourly＝每天固定时段；weekday＝仅指定星期（1=周一…7=周日）；
## refresh＝帮派巡礼（深渊之潮内，每天 6:00/18:00 刷新）；longhuang＝龙凰之境按月循环
const TIME_TASK_ENTRIES := [
	{"label": "帮派巡礼", "task_id": "shen_yuan_zhi_chao", "kind": "refresh"},
	{"label": "群侠报名", "task_id": "qun_xia", "kind": "hourly", "from": 21, "to": 22},
	{"label": "飞升报名", "task_id": "fei_sheng", "kind": "hourly", "from": 21, "to": 22},
	{"label": "抢地盘", "task_id": "qiang_di_pan", "kind": "hourly", "from": 6, "to": 23},
	{"label": "职业挑战", "task_id": "zhi_ye_tiao_zhan", "kind": "hourly", "from": 12, "to": 23},
	{"label": "龙凰之境", "task_id": "long_huang_zhi_jing", "kind": "longhuang"},
	{"label": "兵法助威", "task_id": "bing_fa", "kind": "weekday", "day": 4},
	{"label": "兵法冠军奖励", "task_id": "bing_fa", "kind": "weekday", "day": 6},
	{"label": "踢馆排行奖励", "task_id": "ti_guan", "kind": "weekday", "day": 6},
	{"label": "帮战报名", "task_id": "wo_de_bang_pai", "kind": "weekday", "day": 7},
	{"label": "星盘", "task_id": "xing_pan", "kind": "weekday", "day": 4},
	{"label": "镶嵌", "task_id": "xiang_qian", "kind": "weekday", "day": 4},
	{"label": "神匠坊", "task_id": "shen_jiang_fang", "kind": "weekday", "day": 4},
	{"label": "梦想之旅", "task_id": "meng_xiang_zhi_lv", "kind": "weekday", "day": 4},
	{"label": "江湖长梦 · 周四兑换", "task_id": "jiang_hu_chang_meng", "kind": "weekday", "day": 4},
	{"label": "挑战领奖", "task_id": "tiao_zhan_ling_jiang", "kind": "weekday", "day": 4},
	{"label": "回忆录", "task_id": "hui_yi_lu", "kind": "weekday", "day": 4},
	{"label": "兑换码", "task_id": "dui_huan_ma", "kind": "weekday", "day": 4},
	{"label": "生肖福卡", "task_id": "sheng_xiao_fu_ka", "kind": "weekday", "day": 4},
	{"label": "周年巡礼", "task_id": "zhou_nian_xun_li", "kind": "weekday", "day": 4},
]

const WEEKDAY_NAMES := ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]

const TIME_TASK_NOTIFY_PATH := "user://time_task_notify.json"


func _build_time_task_card(parent: VBoxContainer) -> void:
	_load_time_task_notify_state()

	var panel := PanelContainer.new()
	var style := _panel_style(Color("#0a1322"), Color(COLOR_CARD_BORDER, 0.9), 12, 1)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var title := Label.new()
	title.text = "限时任务"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	head.add_child(title)

	time_task_summary = Label.new()
	time_task_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_task_summary.add_theme_font_size_override("font_size", 12)
	time_task_summary.add_theme_color_override("font_color", COLOR_MUTED)
	head.add_child(time_task_summary)

	time_task_remind_button = _make_button("提醒：开", 34, 13)
	time_task_remind_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	time_task_remind_button.custom_minimum_size = Vector2(92, 34)
	_apply_small_button(time_task_remind_button)
	time_task_remind_button.pressed.connect(_on_time_task_remind_toggle)
	head.add_child(time_task_remind_button)
	_update_time_task_remind_button()

	time_task_toggle = _make_button("展开", 34, 13)
	time_task_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	time_task_toggle.custom_minimum_size = Vector2(76, 34)
	_apply_small_button(time_task_toggle)
	time_task_toggle.pressed.connect(_on_time_task_toggle)
	head.add_child(time_task_toggle)

	time_task_panel = VBoxContainer.new()
	time_task_panel.add_theme_constant_override("separation", 6)
	time_task_panel.visible = time_task_open
	box.add_child(time_task_panel)

	time_task_panel.add_child(_make_muted_label("有时限的任务一览，状态每分钟自动更新。绿＝开放中，黄＝等待开放，灰＝今日无窗口。窗口开放时会推送通知栏提醒（应用需保持运行）。"))

	var test_row := HBoxContainer.new()
	test_row.add_theme_constant_override("separation", 8)
	time_task_panel.add_child(test_row)

	var test_button := _make_button("测试提醒", 34, 13)
	test_button.custom_minimum_size = Vector2(110, 34)
	_apply_small_button(test_button)
	test_button.pressed.connect(_on_time_task_test_notify)
	test_row.add_child(test_button)

	var test_hint := Label.new()
	test_hint.text = "点一下试试通知栏效果"
	test_hint.add_theme_font_size_override("font_size", 12)
	test_hint.add_theme_color_override("font_color", COLOR_MUTED)
	test_row.add_child(test_hint)

	time_task_list = VBoxContainer.new()
	time_task_list.add_theme_constant_override("separation", 4)
	time_task_panel.add_child(time_task_list)

	# 每分钟刷新一次状态并检查提醒；折叠时只更新头部摘要，展开时才重建列表
	time_task_timer = Timer.new()
	time_task_timer.wait_time = 60.0
	time_task_timer.autostart = true
	time_task_timer.timeout.connect(_on_time_task_timer)
	add_child(time_task_timer)

	_refresh_time_task_card()
	_check_time_task_reminders()


func _on_time_task_toggle() -> void:
	time_task_open = not time_task_open
	time_task_panel.visible = time_task_open
	time_task_toggle.text = "收起" if time_task_open else "展开"
	if time_task_open:
		_refresh_time_task_card()


func _refresh_time_task_card() -> void:
	if time_task_summary == null:
		return
	var now := Time.get_datetime_dict_from_system()

	var open_count := 0
	for entry in TIME_TASK_ENTRIES:
		if str(_time_task_status(entry, now).get("state", "")) == "open":
			open_count += 1
	if open_count > 0:
		time_task_summary.text = "%d 项开放中" % open_count
		time_task_summary.add_theme_color_override("font_color", COLOR_SUCCESS)
	else:
		time_task_summary.text = "暂无开放窗口"
		time_task_summary.add_theme_color_override("font_color", COLOR_MUTED)

	if not time_task_open:
		return

	for child in time_task_list.get_children():
		child.queue_free()

	# 按状态分组展示：开放中在前，其次等待开放，最后今日无窗口
	var groups := {"open": [], "wait": [], "off": []}
	for entry in TIME_TASK_ENTRIES:
		var status := _time_task_status(entry, now)
		var bucket: Array = groups.get(str(status.get("state", "off")), groups["off"])
		bucket.append([entry, status])
	for state in ["open", "wait", "off"]:
		for pair in groups[state]:
			time_task_list.add_child(_build_time_task_row(pair[0], pair[1]))


func _build_time_task_row(entry: Dictionary, status: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var color := _time_task_state_color(str(status.get("state", "off")))
	var dot := Label.new()
	dot.text = "●"
	dot.add_theme_font_size_override("font_size", 12)
	dot.add_theme_color_override("font_color", color)
	row.add_child(dot)

	var name_label := Label.new()
	name_label.text = str(entry.get("label", ""))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(name_label)

	var status_label := Label.new()
	status_label.text = str(status.get("text", ""))
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.add_theme_color_override("font_color", color)
	row.add_child(status_label)
	return row


## 返回 {"state": "open"|"wait"|"off", "text": "..."}，门槛与原生任务保持一致
func _time_task_status(entry: Dictionary, now: Dictionary) -> Dictionary:
	var kind := str(entry.get("kind", ""))
	var hour := int(now.get("hour", 0))
	var minute := int(now.get("minute", 0))
	var weekday := int(now.get("weekday", 1))
	var day := int(now.get("day", 1))

	if kind == "hourly":
		var from_hour := int(entry.get("from", 0))
		var to_hour := int(entry.get("to", 23))
		if hour >= from_hour and hour <= to_hour:
			return {"state": "open", "text": "开放至 %d:59" % to_hour}
		if hour < from_hour:
			var remain := (from_hour - hour) * 60 - minute
			return {"state": "wait", "text": "%d:00 开放 · 还有 %s" % [from_hour, _format_duration(remain)]}
		return {"state": "off", "text": "明日 %d:00 开放" % from_hour}

	if kind == "weekday":
		var target := int(entry.get("day", 0))
		var day_name := _weekday_name(target)
		if weekday == target:
			return {"state": "open", "text": "今日开放 · %s" % day_name}
		return {"state": "off", "text": "仅%s" % day_name}

	if kind == "refresh":
		# 帮派巡礼每天 6:00/18:00 刷新，当前一轮刷新后领取即可；
		# 0~5 点算「今天 6 点」之前，18 点以后下次刷新是明天 6 点
		var next_hour := 6
		if hour >= 6 and hour < 18:
			next_hour = 18
		elif hour >= 18:
			next_hour = 30
		var remain := (next_hour - hour) * 60 - minute
		return {"state": "open", "text": "下次刷新 %d:00 · 还有 %s" % [next_hour % 24, _format_duration(remain)]}

	if kind == "longhuang":
		if day >= 1 and day <= 3:
			return {"state": "open", "text": "报名期 · 每月 1–3 日"}
		if day >= 4 and day <= 25:
			if hour >= 8 and hour <= 21:
				return {"state": "open", "text": "开放至 21:59"}
			if hour < 8:
				var remain := (8 - hour) * 60 - minute
				return {"state": "wait", "text": "8:00 开放 · 还有 %s" % _format_duration(remain)}
			return {"state": "off", "text": "明日 8:00 开放"}
		if day == 26:
			return {"state": "off", "text": "休息日 · 每月 26 日"}
		return {"state": "open", "text": "奖励兑换期 · 27 日起"}

	return {"state": "off", "text": ""}


func _weekday_name(day: int) -> String:
	if day >= 1 and day <= 7:
		return str(WEEKDAY_NAMES[day])
	return "未知"


func _format_duration(total_minutes: int) -> String:
	var hours := int(total_minutes / 60)
	var minutes := total_minutes % 60
	if hours > 0 and minutes > 0:
		return "%d 小时 %d 分" % [hours, minutes]
	if hours > 0:
		return "%d 小时" % hours
	return "%d 分" % minutes


func _time_task_state_color(state: String) -> Color:
	if state == "open":
		return COLOR_SUCCESS
	if state == "wait":
		return COLOR_WARNING
	return COLOR_MUTED


# ------------------------------------------------------ 限时任务通知栏提醒

func _on_time_task_timer() -> void:
	_refresh_time_task_card()
	_check_time_task_reminders()


func _on_time_task_remind_toggle() -> void:
	time_task_remind_on = not time_task_remind_on
	_update_time_task_remind_button()
	if time_task_remind_on:
		time_task_perm_asked = false
		native_bridge.request_notification_permission()
		# 重新开启后把当前开放窗口汇总成一条通知，而不是逐条轰炸
		time_task_remind_baseline = true
		_check_time_task_reminders()
	else:
		_save_time_task_notify_state()


func _update_time_task_remind_button() -> void:
	if time_task_remind_button == null:
		return
	time_task_remind_button.text = "提醒：开" if time_task_remind_on else "提醒：关"


func _on_time_task_test_notify() -> void:
	if not native_bridge.available:
		_append_log("限时任务", "通知提醒仅在 Android 版可用", "warning")
		return
	if not native_bridge.has_notification_permission():
		time_task_perm_asked = false
		native_bridge.request_notification_permission()
		_append_log("限时任务", "请先允许通知权限，再点一次测试", "warning")
		return
	if native_bridge.notify_time_task("限时任务提醒（测试）", "通知正常！到点窗口开放时会这样提醒你"):
		_append_log("限时任务", "测试通知已发送到通知栏", "success")
	else:
		var reason := native_bridge.error
		_append_log("限时任务", "测试通知发送失败" + ("：" + reason if not reason.is_empty() else ""), "error")


## 检查限时任务提醒：启动/跨天发一条当日汇总，之后每有一个新开放窗口推送一条
func _check_time_task_reminders() -> void:
	if not native_bridge.available or not time_task_remind_on:
		return
	var now := Time.get_datetime_dict_from_system()
	var today := "%04d-%02d-%02d" % [int(now.get("year", 0)), int(now.get("month", 0)), int(now.get("day", 0))]
	if time_task_notify_date != today:
		# 跨天：清空已提醒记录，重新基线并发当日汇总
		time_task_notified_keys = {}
		time_task_notify_date = today
		time_task_remind_baseline = true

	var open_entries: Array = []
	for entry in TIME_TASK_ENTRIES:
		var status := _time_task_status(entry, now)
		if str(status.get("state", "")) != "open":
			continue
		var key := _time_task_window_key(entry, now)
		if key.is_empty():
			continue
		open_entries.append({"key": key, "entry": entry, "status": status})

	if time_task_remind_baseline:
		# 启动时已开放的窗口不逐条推送（由当日汇总覆盖），避免一次性轰炸
		for item in open_entries:
			time_task_notified_keys[str(item.get("key", ""))] = true
		time_task_remind_baseline = false
		var summary_key := "summary|%s" % today
		if not open_entries.is_empty() and not time_task_notified_keys.has(summary_key):
			if _send_time_task_notification("限时任务提醒", _time_task_summary_text(open_entries)):
				time_task_notified_keys[summary_key] = true
		_save_time_task_notify_state()
		return

	for item in open_entries:
		var key := str(item.get("key", ""))
		if time_task_notified_keys.has(key):
			continue
		var label := str(item.get("entry", {}).get("label", "限时任务"))
		var text := str(item.get("status", {}).get("text", ""))
		if _send_time_task_notification(label, "%s\n窗口已开放，记得上线完成" % text):
			time_task_notified_keys[key] = true
	_save_time_task_notify_state()


## 当前开放窗口的唯一键；窗口变化（新一天/开放整点/刷新点）时键随之变化
func _time_task_window_key(entry: Dictionary, now: Dictionary) -> String:
	var kind := str(entry.get("kind", ""))
	var task_id := str(entry.get("task_id", ""))
	var hour := int(now.get("hour", 0))
	var day := int(now.get("day", 0))
	var date := "%04d-%02d-%02d" % [int(now.get("year", 0)), int(now.get("month", 0)), day]

	if kind == "hourly":
		return "%s|%s|%d" % [task_id, date, int(entry.get("from", 0))]

	if kind == "weekday":
		return "%s|%d|%s" % [task_id, int(entry.get("day", 0)), date]

	if kind == "refresh":
		# 帮派巡礼每天 6:00/18:00 刷新，键跟随当前这一轮刷新
		if hour >= 18:
			return "%s|%s|18" % [task_id, date]
		if hour >= 6:
			return "%s|%s|6" % [task_id, date]
		# 凌晨 0–5 点属于前一天 18:00 那一轮
		var yesterday := Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_system()) - 86400)
		var ydate := "%04d-%02d-%02d" % [int(yesterday.get("year", 0)), int(yesterday.get("month", 0)), int(yesterday.get("day", 0))]
		return "%s|%s|18" % [task_id, ydate]

	if kind == "longhuang":
		if day >= 1 and day <= 3:
			return "%s|%s|signup" % [task_id, date]
		if day >= 4 and day <= 25:
			if hour >= 8 and hour <= 21:
				return "%s|%s|day" % [task_id, date]
			return ""
		if day == 26:
			return ""
		return "%s|%s|reward" % [task_id, date]

	return ""


func _time_task_summary_text(open_entries: Array) -> String:
	var lines: PackedStringArray = []
	lines.append("今日 %d 项窗口开放中：" % open_entries.size())
	for item in open_entries:
		lines.append("%s · %s" % [
			str(item.get("entry", {}).get("label", "")),
			str(item.get("status", {}).get("text", "")),
		])
	return "\n".join(lines)


func _send_time_task_notification(title: String, content: String) -> bool:
	if not native_bridge.has_notification_permission():
		if not time_task_perm_asked:
			time_task_perm_asked = true
			native_bridge.request_notification_permission()
		return false
	return native_bridge.notify_time_task(title, content)


func _load_time_task_notify_state() -> void:
	if not FileAccess.file_exists(TIME_TASK_NOTIFY_PATH):
		return
	var file := FileAccess.open(TIME_TASK_NOTIFY_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	time_task_remind_on = bool(parsed.get("enabled", true))
	time_task_notify_date = str(parsed.get("date", ""))
	var keys: Variant = parsed.get("keys", [])
	if typeof(keys) == TYPE_ARRAY:
		for key in keys:
			time_task_notified_keys[str(key)] = true


func _save_time_task_notify_state() -> void:
	var file := FileAccess.open(TIME_TASK_NOTIFY_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"date": time_task_notify_date,
		"enabled": time_task_remind_on,
		"keys": time_task_notified_keys.keys(),
	}))
	file.close()


# ------------------------------------------------------ 任务分类 / 常用设置

## 顶部类别标签：自动换行的筛选按钮，默认停在「日常收益」
## 内置基础任务没有分类字段，此时不显示标签行
func _build_task_category_tabs(parent: VBoxContainer) -> void:
	if not native_mode:
		return

	task_category_row = HFlowContainer.new()
	task_category_row.add_theme_constant_override("h_separation", 6)
	task_category_row.add_theme_constant_override("v_separation", 6)
	parent.add_child(task_category_row)

	var counts := {}
	for task in task_catalog:
		var category := str(task.get("category", ""))
		counts[category] = int(counts.get(category, 0)) + 1

	task_category_buttons.clear()
	for category in TASK_CATEGORIES:
		var chip := Button.new()
		var count: int = task_catalog.size() if category == "全部" else int(counts.get(category, 0))
		chip.text = "%s %d" % [category, count]
		chip.toggle_mode = true
		chip.button_pressed = category == task_category_filter
		chip.focus_mode = Control.FOCUS_NONE
		chip.custom_minimum_size = Vector2(0, 36)
		chip.add_theme_font_size_override("font_size", 13)
		_apply_task_chip_style(chip)
		chip.toggled.connect(_on_task_category_toggled.bind(category))
		task_category_row.add_child(chip)
		task_category_buttons[category] = chip


func _on_task_category_toggled(pressed: bool, category: String) -> void:
	# 再次点击当前标签会触发 unpressed，保持原筛选不变
	if not pressed:
		return
	task_category_filter = category
	for key in task_category_buttons:
		var chip: Button = task_category_buttons[key]
		chip.set_pressed_no_signal(key == category)
	_apply_category_selection(category)
	_render_task_checks(task_search.text if task_search != null else "")


## 用户主动切到某分类标签时，默认全选该类任务
##
## 启动时不再自动全选：勾选必须全部来自用户自己的动作，避免系统
## 批量勾选悄悄混进「运行选中任务」的范围。切换分类时以当前分类为
## 准，清掉其它分类的勾选；切到「全部」则清空全部勾选——「全部」是
## 逐项手工挑选的视图，不保留任何分类批量选择。一键全量仍走顶部
## 「全部任务」按钮。
func _apply_category_selection(category: String) -> void:
	if category == "全部":
		for task in task_catalog:
			task_selection[str(task.get("id", ""))] = false
		return
	var selected_any := false
	for task in task_catalog:
		var task_id := str(task.get("id", ""))
		if task_id == PLANNER_TASK_ID:
			continue
		var in_category := str(task.get("category", "")) == category
		task_selection[task_id] = in_category
		if in_category:
			selected_any = true
	if selected_any:
		# 与「全部任务」互斥
		task_selection[PLANNER_TASK_ID] = false


## 常用任务设置弹层：直接改 config/<QQ>.json，与原生运行时读同一份文件
## 做成全屏浮层，参数列表可滚动，不再挤占任务列表的位置
func _build_settings_overlay() -> void:
	settings_overlay = Control.new()
	settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_overlay.visible = false
	add_child(settings_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(_on_settings_dim_input)
	settings_overlay.add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	settings_overlay.add_child(margin)

	var panel := PanelContainer.new()
	var style := _panel_style(Color("#0a1322"), Color(COLOR_CARD_BORDER, 0.9), 16, 1)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	margin.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)

	var title := Label.new()
	title.text = "任务设置 · 常用参数"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	head.add_child(title)

	settings_summary = Label.new()
	settings_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	settings_summary.add_theme_font_size_override("font_size", 12)
	settings_summary.add_theme_color_override("font_color", COLOR_MUTED)
	head.add_child(settings_summary)

	var close := _make_button("关闭", 34, 13)
	close.custom_minimum_size = Vector2(64, 34)
	_apply_small_button(close)
	close.pressed.connect(_close_settings)
	head.add_child(close)

	box.add_child(_make_muted_label("与原生任务共用本账号配置文件，保存后下次运行生效。下拉选项已标注推荐值和上限，直接选即可。"))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_touch_scrollbar(scroll)
	box.add_child(scroll)

	settings_panel = VBoxContainer.new()
	settings_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_panel.add_theme_constant_override("separation", 12)
	scroll.add_child(settings_panel)

	for group in TASK_SETTING_GROUPS:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 4)
		settings_panel.add_child(gap)
		var group_title := Label.new()
		group_title.text = str(group.get("title", ""))
		group_title.add_theme_font_size_override("font_size", 14)
		group_title.add_theme_color_override("font_color", COLOR_GOLD)
		settings_panel.add_child(group_title)
		for field in group.get("fields", []):
			settings_panel.add_child(_build_setting_row(field))

	var footer := VBoxContainer.new()
	footer.add_theme_constant_override("separation", 6)
	box.add_child(footer)

	var save := _make_button("保存任务设置", 48, 16)
	_apply_gold_button(save)
	save.pressed.connect(_on_settings_save)
	footer.add_child(save)

	settings_status = Label.new()
	settings_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settings_status.add_theme_font_size_override("font_size", 12)
	settings_status.add_theme_color_override("font_color", COLOR_MUTED)
	footer.add_child(settings_status)

	_refresh_settings_ui()


func _open_settings() -> void:
	if settings_overlay == null:
		return
	settings_open = true
	settings_overlay.visible = true
	settings_overlay.move_to_front()
	_set_settings_status("", true)
	_refresh_settings_ui()


func _close_settings() -> void:
	settings_open = false
	if settings_overlay != null:
		settings_overlay.visible = false


func _on_settings_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_close_settings()


func _build_setting_row(field: Dictionary) -> Control:
	# 标签与控件上下两行：窄屏下长标签换行不会再挤压右侧控件，
	# 所有行左边缘与控件宽度保持一致
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 5)

	var label := Label.new()
	label.text = str(field.get("label", ""))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(label)

	var type := str(field.get("type", "int"))
	var control: Control
	if type == "enum":
		var picker := OptionButton.new()
		picker.custom_minimum_size = Vector2(0, 44)
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.clip_text = true
		_apply_option_button(picker)
		for option in field.get("options", []):
			picker.add_item(str(option))
		control = picker
	elif type == "choice":
		var picker := OptionButton.new()
		picker.custom_minimum_size = Vector2(0, 44)
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.clip_text = true
		picker.add_theme_font_size_override("font_size", 13)
		_apply_option_button(picker)
		for option in field.get("options", []):
			picker.add_item(str(option[0]))
			picker.set_item_metadata(picker.item_count - 1, int(option[1]))
		control = picker
	elif type == "bool":
		var toggle := Button.new()
		toggle.toggle_mode = true
		toggle.custom_minimum_size = Vector2(88, 40)
		toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		toggle.focus_mode = Control.FOCUS_NONE
		_apply_task_chip_style(toggle)
		toggle.toggled.connect(_on_setting_bool_toggled.bind(toggle))
		control = toggle
	else:
		var edit := LineEdit.new()
		edit.custom_minimum_size = Vector2(0, 44)
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		edit.tooltip_text = "范围 %d~%d" % [int(field.get("min", 0)), int(field.get("max", 0))]
		_apply_line_edit(edit)
		control = edit

	row.add_child(control)
	settings_controls[str(field.get("label", ""))] = control
	return row


func _on_setting_bool_toggled(pressed: bool, toggle: Button) -> void:
	toggle.text = "开启" if pressed else "关闭"


func _set_settings_status(text: String, ok: bool) -> void:
	if settings_status == null:
		return
	settings_status.text = text
	settings_status.add_theme_color_override("font_color", COLOR_SUCCESS if ok else COLOR_ERROR)


## 读取当前账号配置；未登录返回 null，文件不存在返回空字典
func _load_account_config_dict() -> Variant:
	if active_qq.is_empty():
		return null
	var path := _account_config_path()
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return parsed


func _config_path_get(config: Dictionary, path: Array, default_value: Variant) -> Variant:
	var node: Variant = config
	for key in path:
		if typeof(node) != TYPE_DICTIONARY or not node.has(str(key)):
			return default_value
		node = node[str(key)]
	return node


func _config_path_set(config: Dictionary, path: Array, value: Variant) -> void:
	if path.is_empty():
		return
	var node := config
	for index in range(path.size() - 1):
		var key := str(path[index])
		var next: Variant = node.get(key, {})
		if typeof(next) != TYPE_DICTIONARY:
			next = {}
		node[key] = next
		node = next
	node[str(path[path.size() - 1])] = value


func _config_to_bool(value: Variant) -> bool:
	match typeof(value):
		TYPE_BOOL:
			return bool(value)
		TYPE_INT, TYPE_FLOAT:
			return int(value) != 0
		TYPE_STRING:
			var text := str(value).strip_edges().to_lower()
			return text == "true" or text == "1"
		_:
			return false


## 用配置文件回填控件，并统计与默认值不同的项数
func _refresh_settings_ui() -> void:
	if settings_panel == null:
		return
	var config: Variant = _load_account_config_dict()
	var editable := not active_qq.is_empty()
	var customized := 0
	for group in TASK_SETTING_GROUPS:
		for field in group.get("fields", []):
			var control: Control = settings_controls.get(str(field.get("label", "")))
			if control == null:
				continue
			control.disabled = not editable
			var default_value: Variant = field.get("default", 0)
			var value: Variant = default_value
			if typeof(config) == TYPE_DICTIONARY:
				value = _config_path_get(config, field.get("path", []), default_value)
			var type := str(field.get("type", "int"))
			if type == "enum":
				var picker := control as OptionButton
				var target := str(value)
				picker.select(0)
				for index in picker.item_count:
					if picker.get_item_text(index) == target:
						picker.select(index)
						break
				if target != str(default_value):
					customized += 1
			elif type == "choice":
				var picker := control as OptionButton
				var target := _config_to_int(value)
				# 先清掉上次追加的自定义项，避免重复堆积
				for index in range(picker.item_count - 1, -1, -1):
					if picker.get_item_text(index).begins_with("当前 "):
						picker.remove_item(index)
				var selected := -1
				for index in picker.item_count:
					if int(picker.get_item_metadata(index)) == target:
						selected = index
						break
				if selected < 0:
					picker.add_item("当前 %d（自定义）" % target)
					picker.set_item_metadata(picker.item_count - 1, target)
					selected = picker.item_count - 1
				picker.select(selected)
				if target != _config_to_int(default_value):
					customized += 1
			elif type == "bool":
				var toggle := control as Button
				var enabled := _config_to_bool(value)
				toggle.set_pressed_no_signal(enabled)
				toggle.text = "开启" if enabled else "关闭"
				if enabled != _config_to_bool(default_value):
					customized += 1
			else:
				var edit := control as LineEdit
				var number := _config_to_int(value)
				edit.text = str(number)
				if number != int(default_value):
					customized += 1

	if settings_summary == null:
		return
	if active_qq.is_empty():
		settings_summary.text = "请先登录账号"
		settings_summary.add_theme_color_override("font_color", COLOR_MUTED)
	elif customized == 0:
		settings_summary.text = "默认参数"
		settings_summary.add_theme_color_override("font_color", COLOR_MUTED)
	else:
		settings_summary.text = "已自定义 %d 项" % customized
		settings_summary.add_theme_color_override("font_color", COLOR_SUCCESS)


func _on_settings_save() -> void:
	if active_qq.is_empty():
		_set_settings_status("请先登录 QQ 账号", false)
		return
	if task_running or busy:
		_set_settings_status("任务运行中，结束后再保存", false)
		return

	var path := _account_config_path()
	var config: Variant = {}
	if FileAccess.file_exists(path):
		var reader := FileAccess.open(path, FileAccess.READ)
		if reader == null:
			_set_settings_status("读取配置失败：%s" % error_string(FileAccess.get_open_error()), false)
			return
		config = JSON.parse_string(reader.get_as_text())
		reader.close()
		if typeof(config) != TYPE_DICTIONARY:
			_set_settings_status("配置文件格式异常，为避免覆盖已放弃保存", false)
			return

	for group in TASK_SETTING_GROUPS:
		for field in group.get("fields", []):
			var label_text := str(field.get("label", ""))
			var control: Control = settings_controls.get(label_text)
			if control == null:
				continue
			var path_keys: Array = field.get("path", [])
			var type := str(field.get("type", "int"))
			if type == "enum":
				var picker := control as OptionButton
				if picker.selected < 0:
					continue
				_config_path_set(config, path_keys, picker.get_item_text(picker.selected))
			elif type == "choice":
				var picker := control as OptionButton
				if picker.selected < 0:
					continue
				_config_path_set(config, path_keys, int(picker.get_item_metadata(picker.selected)))
			elif type == "bool":
				_config_path_set(config, path_keys, (control as Button).button_pressed)
			else:
				var raw := (control as LineEdit).text.strip_edges()
				if not raw.is_valid_int():
					_set_settings_status("「%s」不是有效数字" % label_text, false)
					return
				var number := int(raw)
				var min_value := int(field.get("min", 0))
				var max_value := int(field.get("max", 0))
				if number < min_value or number > max_value:
					_set_settings_status("「%s」需在 %d~%d 之间" % [label_text, min_value, max_value], false)
					return
				_config_path_set(config, path_keys, number)

	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("config"):
		dir.make_dir("config")

	var writer := FileAccess.open(path, FileAccess.WRITE)
	if writer == null:
		_set_settings_status("写入配置失败：%s" % error_string(FileAccess.get_open_error()), false)
		return
	writer.store_string(JSON.stringify(_config_json_integers(config), "\t", false))
	writer.close()

	_refresh_settings_ui()
	_set_settings_status("已保存，下次运行对应任务时生效", true)
	_append_log("任务设置", "常用参数已保存到本账号配置", "success")


func _build_log_page(body: VBoxContainer) -> void:
	body.add_child(_spacer(2))

	var title_row := HBoxContainer.new()
	body.add_child(title_row)

	var title := Label.new()
	title.text = "运行日志"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	title_row.add_child(title)

	log_count_label = Label.new()
	log_count_label.text = "0 条"
	log_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	log_count_label.add_theme_color_override("font_color", COLOR_MUTED)
	log_count_label.add_theme_font_size_override("font_size", 13)
	title_row.add_child(log_count_label)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	body.add_child(toolbar)

	var clear_button := _make_button("清空", 42, 14)
	clear_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	clear_button.custom_minimum_size = Vector2(96, 42)
	_apply_small_button(clear_button)
	clear_button.pressed.connect(_clear_logs)
	toolbar.add_child(clear_button)

	var copy_button := _make_button("复制", 42, 14)
	copy_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	copy_button.custom_minimum_size = Vector2(96, 42)
	_apply_small_button(copy_button)
	copy_button.pressed.connect(_copy_logs)
	toolbar.add_child(copy_button)

	var log_panel := PanelContainer.new()
	log_panel.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，日志区可手滑滚动
	var log_style := _panel_style(Color("#080f1b"), Color(0.14, 0.23, 0.36, 1), 16, 1)
	log_style.content_margin_left = 14
	log_style.content_margin_right = 14
	log_style.content_margin_top = 12
	log_style.content_margin_bottom = 12
	log_panel.add_theme_stylebox_override("panel", log_style)
	log_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(log_panel)

	# 日志改用「ScrollContainer 包裹 + fit_content」结构（与查人页一致）：
	# RichTextLabel 自身不响应手指拖动滚动（只认滚轮/滚动条），触屏上
	# 只能拖细滚动条非常难用；外层 ScrollContainer 才能响应滑动。
	log_scroll = ScrollContainer.new()
	log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_touch_scrollbar(log_scroll)
	log_panel.add_child(log_scroll)

	log_view = RichTextLabel.new()
	log_view.bbcode_enabled = false
	log_view.fit_content = true
	log_view.scroll_active = false
	# 关闭文本选择：只用看的日志没必要长按选中（工具栏已有「复制」按钮），
	# 且选中会和手滑滚动互相干扰
	log_view.selection_enabled = false
	log_view.mouse_filter = Control.MOUSE_FILTER_PASS
	log_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_scroll.add_child(log_view)


func _build_report_page(body: VBoxContainer) -> void:
	body.add_child(_spacer(2))

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	body.add_child(title_row)

	var title := Label.new()
	title.text = "每日收益"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	title_row.add_child(title)

	report_date_label = Label.new()
	report_date_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report_date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	report_date_label.add_theme_font_size_override("font_size", 15)
	report_date_label.add_theme_color_override("font_color", COLOR_GOLD)
	title_row.add_child(report_date_label)

	var date_row := HBoxContainer.new()
	date_row.add_theme_constant_override("separation", 8)
	body.add_child(date_row)

	report_date_option = OptionButton.new()
	report_date_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report_date_option.custom_minimum_size = Vector2(0, 40)
	report_date_option.focus_mode = Control.FOCUS_NONE
	_apply_option_button(report_date_option)
	report_date_option.item_selected.connect(_on_report_date_selected)
	date_row.add_child(report_date_option)

	var refresh_button := _make_button("刷新", 40, 14)
	refresh_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(refresh_button)
	refresh_button.pressed.connect(_refresh_report)
	date_row.add_child(refresh_button)

	var view_row := HBoxContainer.new()
	view_row.add_theme_constant_override("separation", 8)
	body.add_child(view_row)
	for mode in [["day", "日"], ["week", "周"], ["month", "月"]]:
		var mode_button := Button.new()
		mode_button.text = str(mode[1])
		mode_button.toggle_mode = true
		mode_button.focus_mode = Control.FOCUS_NONE
		mode_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mode_button.custom_minimum_size = Vector2(0, 38)
		mode_button.add_theme_font_size_override("font_size", 14)
		_apply_task_chip_style(mode_button)
		mode_button.pressed.connect(_on_report_view_mode.bind(str(mode[0])))
		view_row.add_child(mode_button)
		report_view_buttons[str(mode[0])] = mode_button

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_touch_scrollbar(scroll)
	body.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	var timeline_panel := PanelContainer.new()
	timeline_panel.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，日报滑动不被卡片截住
	timeline_panel.add_theme_stylebox_override("panel", _card_style())
	timeline_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(timeline_panel)

	var timeline_box := VBoxContainer.new()
	timeline_box.add_theme_constant_override("separation", 4)
	timeline_panel.add_child(timeline_box)

	report_timeline_title = Label.new()
	report_timeline_title.text = "任务时间线"
	report_timeline_title.add_theme_font_size_override("font_size", 16)
	report_timeline_title.add_theme_color_override("font_color", COLOR_TEXT)
	timeline_box.add_child(report_timeline_title)

	report_timeline = TimelineViewScript.new()
	timeline_box.add_child(report_timeline)

	report_daily_box = VBoxContainer.new()
	report_daily_box.visible = false
	report_daily_box.add_theme_constant_override("separation", 6)
	timeline_box.add_child(report_daily_box)

	report_summary_grid = GridContainer.new()
	report_summary_grid.columns = 2
	report_summary_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report_summary_grid.add_theme_constant_override("h_separation", 10)
	report_summary_grid.add_theme_constant_override("v_separation", 10)
	content.add_child(report_summary_grid)

	report_date_hint = Label.new()
	report_date_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	report_date_hint.add_theme_font_size_override("font_size", 13)
	report_date_hint.add_theme_color_override("font_color", COLOR_MUTED)
	content.add_child(report_date_hint)

	report_gains_box = _make_report_section(content, "收益明细")
	report_material_box = _make_report_section(content, "材料产出")
	report_task_box = _make_report_section(content, "任务产出")
	report_issue_box = _make_report_section(content, "异常记录")


func _make_report_section(parent: VBoxContainer, title_text: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，日报滑动不被卡片截住
	panel.add_theme_stylebox_override("panel", _card_style())
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var title := Label.new()
	title.text = title_text
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	box.add_child(title)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	box.add_child(rows)
	return rows


func _build_player_page(body: VBoxContainer) -> void:
	body.add_child(_spacer(2))

	var title := Label.new()
	title.text = "玩家资料"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	body.add_child(title)

	var hint := Label.new()
	hint.text = "使用当前账号的登录状态，查询任意玩家在文字版的全部公开资料。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", COLOR_MUTED)
	body.add_child(hint)

	var query_row := HBoxContainer.new()
	query_row.add_theme_constant_override("separation", 8)
	body.add_child(query_row)

	player_input = LineEdit.new()
	player_input.placeholder_text = "输入要查询的 QQ 号"
	player_input.custom_minimum_size = Vector2(0, 48)
	player_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_line_edit(player_input)
	player_input.text_submitted.connect(func(_text: String) -> void: _on_player_query())
	query_row.add_child(player_input)

	player_query_button = _make_button("查询", 48, 16)
	player_query_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	player_query_button.custom_minimum_size = Vector2(104, 48)
	_apply_gold_button(player_query_button)
	player_query_button.pressed.connect(_on_player_query)
	query_row.add_child(player_query_button)

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 8)
	body.add_child(action_row)

	player_status_label = Label.new()
	player_status_label.text = "尚未查询"
	player_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	player_status_label.add_theme_font_size_override("font_size", 13)
	player_status_label.add_theme_color_override("font_color", COLOR_MUTED)
	action_row.add_child(player_status_label)

	player_copy_button = _make_button("复制资料", 40, 14)
	player_copy_button.custom_minimum_size = Vector2(110, 40)
	player_copy_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_apply_small_button(player_copy_button)
	player_copy_button.disabled = true
	player_copy_button.pressed.connect(_copy_player_profile)
	action_row.add_child(player_copy_button)

	var result_scroll := ScrollContainer.new()
	result_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	result_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_touch_scrollbar(result_scroll)
	body.add_child(result_scroll)

	var result_panel := PanelContainer.new()
	# 放行拖动：查人资料区整体可手滑滚动。此前只放行了内层 RichTextLabel，
	# 这层 PanelContainer 默认 STOP 仍会把拖动截住，导致只能拖滚动条
	result_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	result_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result_panel.custom_minimum_size = Vector2(0, 220)
	result_panel.add_theme_stylebox_override("panel", _panel_style(Color("#080f1b"), Color(0.14, 0.23, 0.36, 1), 16, 1))
	result_scroll.add_child(result_panel)

	player_result_view = RichTextLabel.new()
	player_result_view.bbcode_enabled = true
	player_result_view.fit_content = true
	player_result_view.scroll_active = false
	# 关闭文本选择：长按/拖动资料文字会触发选中而不是滚动，安卓上很容易误触
	player_result_view.selection_enabled = false
	player_result_view.mouse_filter = Control.MOUSE_FILTER_PASS
	player_result_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_result_view.add_theme_font_size_override("normal_font_size", 15)
	player_result_view.text = "[color=#8da2bf]输入 QQ 号后点击「查询」，资料会显示在这里。[/color]"
	result_panel.add_child(player_result_view)


func _build_bottom_nav() -> Control:
	var bar := PanelContainer.new()
	bar.custom_minimum_size = Vector2(0, 74)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#081120")
	style.border_color = Color("#1d3048")
	style.border_width_top = 1
	style.set_corner_radius_all(18)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	bar.add_theme_stylebox_override("panel", style)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)

	nav_buttons.clear()
	for index in range(NAV_TITLES.size()):
		var button := Button.new()
		button.text = NAV_TITLES[index]
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 16)
		button.pressed.connect(_on_nav_pressed.bind(index))
		row.add_child(button)
		nav_buttons.append(button)
	return bar


func _update_nav(active_index: int) -> void:
	for index in range(nav_buttons.size()):
		var button := nav_buttons[index]
		var active := index == active_index
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color(0.94, 0.77, 0.42, 0.14) if active else Color(0, 0, 0, 0)
		normal.set_corner_radius_all(14)
		normal.content_margin_top = 8
		normal.content_margin_bottom = 8
		var hover := normal.duplicate() as StyleBoxFlat
		if not active:
			hover.bg_color = Color(1, 1, 1, 0.05)
		button.add_theme_stylebox_override("normal", normal)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", normal)
		button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		button.add_theme_color_override("font_color", COLOR_GOLD if active else COLOR_MUTED)
		button.add_theme_color_override("font_hover_color", COLOR_GOLD_BRIGHT if active else COLOR_TEXT)
		button.add_theme_color_override("font_pressed_color", COLOR_GOLD)


# --------------------------------------------------------------- interaction

func _on_tab_changed(index: int) -> void:
	_update_nav(index)
	if index == TAB_REPORT:
		_refresh_report()


func _on_nav_pressed(index: int) -> void:
	main_tabs.current_tab = index


func _scroll_to_logs() -> void:
	main_tabs.current_tab = TAB_LOGS


# ------------------------------------------------------------------- report

func _on_report_date_selected(index: int) -> void:
	if report_date_option == null:
		return
	var meta := str(report_date_option.get_item_metadata(index))
	if meta == "back":
		report_date_scope = ""
		call_deferred("_refresh_report")
		return
	if meta.begins_with("date|"):
		var date := meta.substr(5)
		if date.is_empty():
			return
		report_date = date
		# 月视图里点具体日期，说明想看某一天
		if report_view_mode == "month":
			report_view_mode = "day"
		call_deferred("_refresh_report")
		return
	if meta.begins_with("month|"):
		var month := meta.substr(6)
		if month.length() != 7:
			return
		var today := DailyReportScript.today_string()
		report_date = today if today.begins_with(month) else month + "-01"
		report_view_mode = "month"
		report_date_scope = month
		call_deferred("_refresh_report")


func _on_report_view_mode(mode: String) -> void:
	if report_view_mode == mode:
		_update_report_view_buttons()
		return
	report_view_mode = mode
	_refresh_report()


func _update_report_view_buttons() -> void:
	for mode in report_view_buttons.keys():
		var button: Button = report_view_buttons[mode]
		if is_instance_valid(button):
			button.set_pressed_no_signal(str(mode) == report_view_mode)


## 日期下拉框：最近 7 天逐日列出，更早的按月折叠，点月份再展开该月日期
func _sync_report_date_option(today: String) -> void:
	if report_date_option == null:
		return
	var dates: Array = DailyReportScript.available_dates(active_qq)
	var recent_cutoff := DailyReportScript.shift_date(today, -6)
	if not report_date_scope.is_empty():
		var scope_has_date := false
		for raw_date in dates:
			if str(raw_date).begins_with(report_date_scope + "-"):
				scope_has_date = true
				break
		if not scope_has_date:
			report_date_scope = ""

	report_date_option.clear()
	var selected := -1
	if report_date_scope.is_empty():
		var months: Dictionary = {}
		var month_order: Array = []
		for raw_date in dates:
			var date := str(raw_date)
			if date >= recent_cutoff:
				var date_index := report_date_option.item_count
				report_date_option.add_item(_report_date_text(date, today))
				report_date_option.set_item_metadata(date_index, "date|" + date)
				if date == report_date:
					selected = date_index
			else:
				var month := date.substr(0, 7)
				if not months.has(month):
					months[month] = 0
					month_order.append(month)
				months[month] = int(months[month]) + 1
		for month in month_order:
			report_date_option.add_separator()
			var month_index := report_date_option.item_count
			report_date_option.add_item(
				"%s · %d 天记录 ▶" % [_report_month_text(str(month)), int(months[month])]
			)
			report_date_option.set_item_metadata(month_index, "month|" + str(month))
			if selected < 0 and report_date.begins_with(str(month) + "-"):
				selected = month_index
	else:
		var back_index := report_date_option.item_count
		report_date_option.add_item("◀ 返回最近 7 天")
		report_date_option.set_item_metadata(back_index, "back")
		var summary_index := report_date_option.item_count
		report_date_option.add_item("%s · 整月汇总" % _report_month_text(report_date_scope))
		report_date_option.set_item_metadata(summary_index, "month|" + report_date_scope)
		for raw_date in dates:
			var date := str(raw_date)
			if not date.begins_with(report_date_scope + "-"):
				continue
			var date_index := report_date_option.item_count
			report_date_option.add_item(_report_date_text(date, today))
			report_date_option.set_item_metadata(date_index, "date|" + date)
			if date == report_date:
				selected = date_index
		if report_view_mode == "month" and report_date.begins_with(report_date_scope + "-"):
			selected = summary_index

	if selected < 0 and report_date_option.item_count > 0:
		selected = 0
	if selected >= 0:
		report_date_option.select(selected)


func _report_date_text(date: String, today: String) -> String:
	var text := date.substr(5)
	if date == today:
		return text + " · 今天"
	if date == DailyReportScript.shift_date(today, -1):
		return text + " · 昨天"
	return text + " · " + DailyReportScript.weekday_name(date)


func _report_month_text(month: String) -> String:
	if month.length() < 7:
		return month
	return "%d年%d月" % [int(month.substr(0, 4)), int(month.substr(5, 2))]


func _refresh_report() -> void:
	if report_timeline == null:
		return
	var today := DailyReportScript.today_string()
	if report_date.is_empty():
		report_date = today
	_sync_report_date_option(today)
	_update_report_view_buttons()
	var range_dates := _report_visible_dates(today)
	var start_date := str(range_dates[0])
	var end_date := str(range_dates[range_dates.size() - 1])
	var range_mode := start_date != end_date
	if report_date_label != null:
		report_date_label.text = _report_range_text(today, start_date, end_date)

	if active_qq.is_empty():
		report_timeline.set_runs([])
		report_timeline.visible = not range_mode
		report_daily_box.visible = false
		report_timeline_title.text = "每日概览" if range_mode else "任务时间线"
		_fill_report_summary({}, range_mode)
		_clear_report_rows(report_gains_box, "请先登录账号")
		_clear_report_rows(report_material_box, "登录并运行任务后，这里会按系统列出已获得 / 未获得的材料")
		_clear_report_rows(report_task_box, "登录并运行任务后，这里会按任务汇总产出")
		_clear_report_rows(report_issue_box, "暂无异常记录")
		if report_date_hint != null:
			report_date_hint.text = "日报读取本机任务日志，登录后自动显示。"
		return

	var day: Dictionary
	if range_mode:
		day = DailyReportScript.load_range(active_qq, range_dates)
		report_timeline.visible = false
		report_daily_box.visible = true
		report_timeline_title.text = "每日概览"
		_fill_report_daily_rows(day.daily_rows)
	else:
		day = DailyReportScript.load_day(active_qq, report_date)
		report_timeline.set_runs(day.timeline)
		report_timeline.visible = true
		report_daily_box.visible = false
		report_timeline_title.text = "任务时间线"
		_fill_report_daily_rows([])
	_fill_report_summary(day, range_mode)
	_fill_report_gains(day, range_mode)
	_fill_report_materials(day.material_groups, "区间" if range_mode else "今日")
	_fill_report_tasks(day.task_rows, range_mode, day.get("failed", []), day.get("skipped", []))
	_fill_report_issues(day.issues)
	if report_date_hint != null:
		if int(day.entry_count) == 0 and int(day.run_count) == 0:
			if range_mode:
				report_date_hint.text = "QQ %s 在 %s ~ %s 没有任务日志。" % [active_qq, start_date, end_date]
			else:
				report_date_hint.text = "QQ %s 在 %s 没有任务日志。" % [active_qq, report_date]
		elif range_mode:
			report_date_hint.text = (
				"QQ %s · 执行 %d 天 · 日志 %d 条 · 运行 %d 次 · 材料 %d 种 · 异常 %d 处"
				% [
					active_qq,
					int(day.get("active_days", 0)),
					int(day.entry_count),
					int(day.run_count),
					(day.items as Array).size(),
					(day.issues as Array).size(),
				]
			)
		else:
			report_date_hint.text = (
				"QQ %s · 日志 %d 条 · 运行 %d 次 · 材料 %d 种 · 异常 %d 处"
				% [
					active_qq,
					int(day.entry_count),
					int(day.run_count),
					(day.items as Array).size(),
					(day.issues as Array).size(),
				]
			)


## 当前视图要展示的日期（日视图一天，周视图周一~周日，月视图整个自然月）
func _report_visible_dates(today: String) -> Array:
	var anchor := report_date if not report_date.is_empty() else today
	match report_view_mode:
		"week":
			var week := DailyReportScript.week_range(anchor)
			return DailyReportScript.dates_between(str(week[0]), str(week[1]))
		"month":
			var month := DailyReportScript.month_range(anchor)
			return DailyReportScript.dates_between(str(month[0]), str(month[1]))
		_:
			return [anchor]


func _report_range_text(today: String, start_date: String, end_date: String) -> String:
	if start_date == end_date:
		var text := start_date
		if start_date == today:
			text += " · 今天"
		elif start_date == DailyReportScript.shift_date(today, -1):
			text += " · 昨天"
		return text
	if report_view_mode == "month":
		return _report_month_text(start_date.substr(0, 7))
	return "%s ~ %s" % [start_date.substr(5), end_date.substr(5)]


func _fill_report_daily_rows(rows: Array) -> void:
	if report_daily_box == null:
		return
	for child in report_daily_box.get_children():
		report_daily_box.remove_child(child)
		child.queue_free()
	if rows.is_empty():
		report_daily_box.add_child(_make_muted_label("区间内没有任务日志"))
		return
	for row in rows:
		var date := str(row.get("date", ""))
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)

		var date_label := Label.new()
		date_label.text = "%s %s" % [date.substr(5), DailyReportScript.weekday_name(date)]
		date_label.custom_minimum_size = Vector2(92, 0)
		date_label.add_theme_font_size_override("font_size", 13)
		date_label.add_theme_color_override("font_color", COLOR_GOLD)
		line.add_child(date_label)

		var detail := Label.new()
		detail.text = "%d 条日志 · %d 个任务 · %d 异常 · %s" % [
			int(row.get("entry_count", 0)),
			int(row.get("task_count", 0)),
			int(row.get("issue_count", 0)),
			DailyReportScript.format_duration(int(row.get("duration_ms", 0))),
		]
		detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.add_theme_font_size_override("font_size", 13)
		detail.add_theme_color_override("font_color", COLOR_TEXT)
		line.add_child(detail)
		report_daily_box.add_child(line)


func _fill_report_summary(day: Dictionary, range_mode := false) -> void:
	if report_summary_grid == null:
		return
	for child in report_summary_grid.get_children():
		report_summary_grid.remove_child(child)
		child.queue_free()
	var has_data := not day.is_empty()
	if range_mode:
		report_summary_grid.add_child(_make_stat_card(
			("%d 天" % int(day.get("active_days", 0))) if has_data else "—",
			"执行天数",
			COLOR_TEXT
		))
		report_summary_grid.add_child(_make_stat_card(
			("%d 项" % (day.get("done", []) as Array).size()) if has_data else "—",
			"完成任务",
			COLOR_SUCCESS
		))
		report_summary_grid.add_child(_make_stat_card(
			("%d 项" % (day.get("failed", []) as Array).size()) if has_data else "—",
			"失败任务",
			COLOR_ERROR
		))
		report_summary_grid.add_child(_make_stat_card(
			("%d 处" % (day.get("issues", []) as Array).size()) if has_data else "—",
			"异常",
			COLOR_ERROR
		))
		report_summary_grid.add_child(_make_stat_card(
			("%d 种" % (day.get("items", []) as Array).size()) if has_data else "—",
			"战利品",
			COLOR_GOLD
		))
		report_summary_grid.add_child(_make_stat_card(
			DailyReportScript.format_duration(int(day.get("duration_ms", 0))) if has_data else "—",
			"任务用时",
			COLOR_SUCCESS
		))
		return
	report_summary_grid.add_child(_make_stat_card(
		str(int(day.get("task_count", 0))) if has_data else "—",
		"有记录的任务",
		COLOR_TEXT
	))
	report_summary_grid.add_child(_make_stat_card(
		("%d 种" % (day.get("items", []) as Array).size()) if has_data else "—",
		"战利品",
		COLOR_GOLD
	))
	report_summary_grid.add_child(_make_stat_card(
		("%d 处" % (day.get("issues", []) as Array).size()) if has_data else "—",
		"异常",
		COLOR_ERROR
	))
	report_summary_grid.add_child(_make_stat_card(
		DailyReportScript.format_duration(int(day.get("duration_ms", 0))) if has_data else "—",
		"任务用时",
		COLOR_SUCCESS
	))


func _make_stat_card(value_text: String, caption: String, color: Color) -> Control:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS  # 放行拖动，日报滑动不被卡片截住
	var style := _panel_style(COLOR_CARD_RAISED, COLOR_CARD_BORDER, 16, 1)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var value_label := Label.new()
	value_label.text = value_text
	value_label.add_theme_font_size_override("font_size", 24)
	value_label.add_theme_color_override("font_color", color)
	box.add_child(value_label)

	var caption_label := Label.new()
	caption_label.text = caption
	caption_label.add_theme_font_size_override("font_size", 12)
	caption_label.add_theme_color_override("font_color", COLOR_MUTED)
	box.add_child(caption_label)
	return panel


func _clear_report_rows(box: VBoxContainer, empty_text: String) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	box.add_child(_make_muted_label(empty_text))


func _make_report_subtitle(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(COLOR_GOLD, 0.85))
	return label


func _make_gain_chip(name: String, amount: int, is_stat: bool) -> Control:
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _panel_style(Color(0.94, 0.77, 0.42, 0.05), Color(0.94, 0.77, 0.42, 0.2), 9, 1)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	chip.add_theme_stylebox_override("panel", style)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	chip.add_child(row)

	var name_label := Label.new()
	name_label.text = name
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(name_label)

	var amount_label := Label.new()
	if is_stat:
		amount_label.text = "+%s" % _format_amount(amount)
		amount_label.add_theme_color_override("font_color", COLOR_SUCCESS)
	else:
		amount_label.text = "×%s" % _format_amount(amount)
		amount_label.add_theme_color_override("font_color", COLOR_GOLD_BRIGHT)
	amount_label.add_theme_font_size_override("font_size", 12)
	row.add_child(amount_label)
	return chip


func _fill_report_gains(day: Dictionary, range_mode := false) -> void:
	if report_gains_box == null:
		return
	for child in report_gains_box.get_children():
		report_gains_box.remove_child(child)
		child.queue_free()

	var stats: Array = day.get("stats", [])
	var items: Array = day.get("items", [])
	var costs: Array = day.get("costs", [])
	if stats.is_empty() and items.is_empty() and costs.is_empty():
		report_gains_box.add_child(_make_muted_label(
			"区间内没有识别到收益记录" if range_mode else "这一天没有识别到收益记录"
		))
		return

	if not stats.is_empty():
		report_gains_box.add_child(_make_report_subtitle("数值收益"))
		var stat_flow := HFlowContainer.new()
		stat_flow.add_theme_constant_override("h_separation", 8)
		stat_flow.add_theme_constant_override("v_separation", 8)
		report_gains_box.add_child(stat_flow)
		for row_data in stats:
			stat_flow.add_child(_make_gain_chip(str(row_data.get("name", "")), int(row_data.get("count", 0)), true))

	if not items.is_empty():
		report_gains_box.add_child(_make_report_subtitle("物品收益 · %d 种" % items.size()))
		var item_flow := HFlowContainer.new()
		item_flow.add_theme_constant_override("h_separation", 8)
		item_flow.add_theme_constant_override("v_separation", 8)
		report_gains_box.add_child(item_flow)
		for row_data in items:
			item_flow.add_child(_make_gain_chip(str(row_data.get("name", "")), int(row_data.get("count", 0)), false))

	if not costs.is_empty():
		var parts: PackedStringArray = []
		for row_data in costs:
			parts.append("%s ×%s" % [str(row_data.get("name", "")), _format_amount(int(row_data.get("count", 0)))])
		report_gains_box.add_child(_make_muted_label("消耗：" + "、".join(parts)))


func _fill_report_materials(groups: Array, scope_word := "今日") -> void:
	if report_material_box == null:
		return
	for child in report_material_box.get_children():
		report_material_box.remove_child(child)
		child.queue_free()
	if groups.is_empty():
		report_material_box.add_child(_make_muted_label("%s没有识别到材料收益" % scope_word))
		return

	var covered := 0
	# 同一种材料会出现在多个玩法的目录里（侠士修身录…），按名字去重统计
	var gained_names := {}
	var missing_names := {}
	var untouched: PackedStringArray = []
	for group in groups:
		var gained: Array = group.get("gained", [])
		var missing: Array = group.get("missing", [])
		for entry in gained:
			gained_names[str(entry.get("name", ""))] = true
		for missing_name in missing:
			missing_names[str(missing_name)] = true
		if gained.is_empty():
			untouched.append(str(group.get("name", "")))
		else:
			covered += 1
	for missing_name in missing_names.keys():
		if gained_names.has(missing_name):
			missing_names.erase(missing_name)

	report_material_box.add_child(_make_muted_label(
		"%s收获 %d 种材料，覆盖 %d/%d 个系统；%d 种未获得"
		% [scope_word, gained_names.size(), covered, groups.size(), missing_names.size()]
	))

	for group in groups:
		var gained: Array = group.get("gained", [])
		if gained.is_empty():
			continue
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		report_material_box.add_child(head)

		var name_label := Label.new()
		name_label.text = str(group.get("name", ""))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.add_theme_font_size_override("font_size", 14)
		name_label.add_theme_color_override("font_color", COLOR_GOLD)
		head.add_child(name_label)

		var ratio_label := Label.new()
		ratio_label.text = "%d/%d" % [gained.size(), int(group.get("total", 0))]
		ratio_label.add_theme_font_size_override("font_size", 12)
		ratio_label.add_theme_color_override("font_color", COLOR_MUTED)
		head.add_child(ratio_label)

		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 8)
		report_material_box.add_child(flow)
		for entry in gained:
			var chip := _make_gain_chip(str(entry.get("name", "")), int(entry.get("amount", 0)), false)
			flow.add_child(chip)

		var missing: Array = group.get("missing", [])
		if not missing.is_empty():
			report_material_box.add_child(_make_muted_label(
				"未获得：" + "、".join(PackedStringArray(missing))
			))

	if not untouched.is_empty():
		report_material_box.add_child(_make_muted_label(
			"%s未涉及：" % scope_word + "、".join(untouched)
		))


func _fill_report_tasks(rows: Array, range_mode := false, failed: Array = [], skipped: Array = []) -> void:
	if report_task_box == null:
		return
	for child in report_task_box.get_children():
		report_task_box.remove_child(child)
		child.queue_free()
	if range_mode and not failed.is_empty():
		report_task_box.add_child(_make_alert_label("失败任务：" + _join_task_reasons(failed, 8)))
	if range_mode and not skipped.is_empty():
		report_task_box.add_child(_make_muted_label("跳过任务：" + _join_task_reasons(skipped, 8)))
	if rows.is_empty():
		report_task_box.add_child(_make_muted_label(
			"区间内没有任务产出记录" if range_mode else "这一天没有任务产出记录"
		))
		return
	for row_data in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var name_label := Label.new()
		name_label.text = str(row_data.get("task", ""))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_label.add_theme_font_size_override("font_size", 14)
		name_label.add_theme_color_override("font_color", COLOR_TEXT)
		row.add_child(name_label)

		var detail_label := Label.new()
		if range_mode:
			detail_label.text = "%d 天 · %d 条日志" % [
				int(row_data.get("days", 0)),
				int(row_data.get("entries", 0)),
			]
		else:
			detail_label.text = "%d 条日志 · %d 种材料" % [
				int(row_data.get("entries", 0)),
				int(row_data.get("items", 0)),
			]
		detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		detail_label.add_theme_font_size_override("font_size", 12)
		detail_label.add_theme_color_override("font_color", COLOR_MUTED)
		row.add_child(detail_label)

		report_task_box.add_child(row)


func _fill_report_issues(issues: Array) -> void:
	if report_issue_box == null:
		return
	for child in report_issue_box.get_children():
		report_issue_box.remove_child(child)
		child.queue_free()
	if issues.is_empty():
		report_issue_box.add_child(_make_muted_label("暂无异常记录"))
		return
	var limit := mini(issues.size(), 60)
	for index in range(limit):
		var issue: Dictionary = issues[index]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var time_label := Label.new()
		# 日视图显示 HH:MM:SS；区间汇总显示 MM-DD
		var time_text := str(issue.get("time", ""))
		if time_text.is_empty():
			time_text = str(issue.get("date", "")).substr(5)
		time_label.text = time_text
		time_label.custom_minimum_size = Vector2(64, 0)
		time_label.add_theme_font_size_override("font_size", 12)
		time_label.add_theme_color_override("font_color", COLOR_MUTED)
		row.add_child(time_label)

		var count := int(issue.get("count", 1))
		var message_label := Label.new()
		var message_text := "%s：%s" % [
			str(issue.get("task", "")),
			str(issue.get("message", "")),
		]
		if count > 1:
			message_text += "  ×%d" % count
		message_label.text = message_text
		message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		message_label.add_theme_font_size_override("font_size", 13)
		message_label.add_theme_color_override("font_color", COLOR_ERROR)
		row.add_child(message_label)

		report_issue_box.add_child(row)
	if issues.size() > limit:
		report_issue_box.add_child(_make_muted_label("还有 %d 条异常未列出…" % (issues.size() - limit)))


func _make_muted_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", COLOR_MUTED)
	return label


# ------------------------------------------------------------------- player

func _on_player_query() -> void:
	if player_busy or player_input == null:
		return
	var uin := player_input.text.strip_edges()
	if uin.is_empty():
		_set_player_status("请输入要查询的 QQ 号", "warning")
		return
	if not uin.is_valid_int():
		_set_player_status("QQ 号只能包含数字", "warning")
		return
	if active_qq.is_empty():
		_set_player_status("请先登录一个账号，查询会复用该账号的 Cookie", "warning")
		return
	var accounts := store.load_all()
	if not accounts.has(active_qq):
		_set_player_status("当前账号记录不存在，请重新登录", "error")
		return
	var cookie := str(accounts[active_qq].get("cookie", ""))
	if cookie.is_empty():
		_set_player_status("当前账号 Cookie 为空，请重新登录", "error")
		return

	player_busy = true
	player_query_button.disabled = true
	player_copy_button.disabled = true
	_set_player_status("正在查询 QQ %s …" % uin, "info")
	player_result_view.text = "[color=#8da2bf]正在读取 QQ %s 的资料…[/color]" % uin

	var client := DldClientScript.new()
	client.configure(active_qq, cookie)
	client.request_log.connect(_on_client_log)
	add_child(client)
	var response: Dictionary = await client.get_json(PlayerProfileScript.query_path(uin))
	client.queue_free()
	player_busy = false
	if player_query_button != null:
		player_query_button.disabled = false

	if not bool(response.get("ok", false)):
		var error_text := str(response.get("error", "查询失败"))
		_set_player_status("查询失败：%s" % error_text, "error")
		player_result_view.text = "[color=#ff8089]%s[/color]" % _bb_escape(error_text)
		return

	var data: Variant = response.get("data", {})
	last_player_profile = data
	last_player_uin = uin
	if player_copy_button != null:
		player_copy_button.disabled = false
	_render_player_profile(uin, data)


func _render_player_profile(uin: String, data: Variant) -> void:
	if player_result_view == null:
		return
	var warning := PlayerProfileScript.result_warning(data)
	var sections := PlayerProfileScript.sections(data)
	if sections.is_empty():
		_render_player_profile_flat(uin, data)
		if not warning.is_empty():
			player_result_view.text = "[color=#ffca74]%s[/color]\n\n%s" % [_bb_escape(warning), player_result_view.text]
		return
	var lines := PackedStringArray()
	if not warning.is_empty():
		lines.append("[color=#ffca74]%s[/color]" % _bb_escape(warning))
	for section in sections:
		var rows: Array = section.get("rows", [])
		lines.append("")
		lines.append(
			"[color=#3d5574]────────[/color][color=#f0c46a]　%s　[/color][color=#3d5574]────────[/color]"
			% _bb_escape(str(section.get("title", "")))
		)
		for row in rows:
			lines.append(_profile_row_bbcode(row))
	player_result_view.text = "\n".join(lines).strip_edges()
	_set_player_status("查询完成：QQ %s，%d 个板块" % [uin, sections.size()], "success")


## visit 接口结构异常时退回旧的平铺展示，保证仍有内容
func _render_player_profile_flat(uin: String, data: Variant) -> void:
	var rows := PlayerProfileScript.flatten(data)
	var summary := PlayerProfileScript.summarize(data)
	var lines := PackedStringArray()
	var name_text := str(summary.get("name", "—"))
	lines.append("[font_size=22][color=#f0c46a]%s[/color][/font_size]" % _bb_escape(name_text))
	lines.append(
		"[color=#8da2bf]QQ %s · 等级 %s · 历练 %s · 战力 %s · 门派 %s[/color]"
		% [
			_bb_escape(uin),
			_bb_escape(str(summary.get("level", "—"))),
			_bb_escape(str(summary.get("lilian", "—"))),
			_bb_escape(str(summary.get("power", "—"))),
			_bb_escape(str(summary.get("faction", "—"))),
		]
	)
	lines.append("")
	for row in rows:
		var depth := int(row.get("depth", 0))
		var indent := "　".repeat(depth)
		if str(row.get("kind", "")) == "header":
			lines.append("%s[color=#f0c46a]▸ %s[/color]" % [indent, _bb_escape(str(row.get("text", "")))])
		else:
			var label := str(row.get("label", ""))
			var value_text := _bb_escape(str(row.get("value", "")))
			if label.is_empty():
				lines.append(indent + value_text)
			else:
				lines.append("%s[color=#8da2bf]%s[/color]  %s" % [indent, _bb_escape(label), value_text])
	player_result_view.text = "\n".join(lines)
	_set_player_status("查询完成：QQ %s，共 %d 项资料" % [uin, rows.size()], "success")


func _profile_span_bbcode(span: Dictionary) -> String:
	var text := _bb_escape(str(span.get("text", "")))
	match str(span.get("tone", "main")):
		"name":
			return "[font_size=22][color=#f6d27f]%s[/color][/font_size]" % text
		"gold":
			return "[color=#f0c46a]%s[/color]" % text
		"weapon":
			return "[color=#9fd6a8]%s[/color]" % text
		"stone":
			return "[color=#7fb6ff]%s[/color]" % text
		"muted":
			return "[color=#8da2bf]%s[/color]" % text
		"pink":
			return "[color=#ef9bb5]%s[/color]" % text
		_:
			return "[color=#dfe8f5]%s[/color]" % text


func _profile_row_bbcode(row: Dictionary) -> String:
	var out := ""
	for span in row.get("spans", []):
		out += _profile_span_bbcode(span)
	return out


func _copy_player_profile() -> void:
	if last_player_profile == null:
		return
	var text := "QQ %s\n%s" % [last_player_uin, PlayerProfileScript.format_text(last_player_profile)]
	DisplayServer.clipboard_set(text)
	_set_player_status("QQ %s 的资料已复制到剪贴板" % last_player_uin, "success")


func _set_player_status(text: String, level: String) -> void:
	if player_status_label == null:
		return
	player_status_label.text = text
	match level:
		"success":
			player_status_label.add_theme_color_override("font_color", COLOR_SUCCESS)
		"warning":
			player_status_label.add_theme_color_override("font_color", COLOR_WARNING)
		"error":
			player_status_label.add_theme_color_override("font_color", COLOR_ERROR)
		_:
			player_status_label.add_theme_color_override("font_color", COLOR_MUTED)


func _bb_escape(text: String) -> String:
	return text.replace("[", "[lb]")


func _on_avatar_pressed() -> void:
	_show_account_menu()


func _show_account_menu() -> void:
	if account_menu == null:
		account_menu = PopupMenu.new()
		account_menu.add_theme_font_size_override("font_size", 17)
		_style_popup_menu(account_menu)
		add_child(account_menu)
		account_menu.id_pressed.connect(_on_account_menu_pressed)

	account_menu.clear()
	menu_qqs = PackedStringArray()
	var accounts := store.load_all()
	var qqs := accounts.keys()
	qqs.sort()
	if qqs.is_empty():
		account_menu.add_item("尚未登录账号", 0)
		account_menu.set_item_disabled(0, true)
	else:
		for qq in qqs:
			var item_index := account_menu.item_count
			account_menu.add_item("切换至 QQ %s" % qq, item_index)
			menu_qqs.append(str(qq))
			if str(qq) == active_qq:
				account_menu.set_item_checked(item_index, true)
	account_menu.add_separator()
	account_menu.add_item("QQ 一键登录 / 重新登录", 900)
	if not qqs.is_empty():
		account_menu.add_item("校验当前账号", 903)
		account_menu.add_item("删除当前账号", 901)
	account_menu.add_item("手动输入 Cookie", 902)

	var anchor := avatar_button.get_global_rect()
	account_menu.reset_size()
	var content_size := account_menu.get_contents_minimum_size()
	var popup_pos := Vector2i(int(anchor.position.x), int(anchor.end.y) + 8)
	account_menu.popup(Rect2i(popup_pos, Vector2i(maxi(int(content_size.x), 260), 0)))


func _on_account_menu_pressed(id: int) -> void:
	if id == 900:
		_on_open_cookie_login()
	elif id == 901:
		_on_delete_account()
	elif id == 902:
		main_tabs.current_tab = TAB_HOME
		manual_cookie_box.visible = true
		manual_toggle_button.text = "收起手动输入 ▴"
	elif id == 903:
		_on_save_and_verify()
	elif id >= 0 and id < menu_qqs.size():
		var qq: String = menu_qqs[id]
		for index in range(account_option.item_count):
			if str(account_option.get_item_metadata(index)) == qq:
				account_option.select(index)
				_on_account_selected(index)
				break
		main_tabs.current_tab = TAB_HOME


func _toggle_manual_cookie() -> void:
	manual_cookie_box.visible = not manual_cookie_box.visible
	manual_toggle_button.text = "收起手动输入 ▴" if manual_cookie_box.visible else "手动输入 Cookie ▾"


func _on_primary_game_pressed() -> void:
	if active_qq.is_empty():
		_on_open_cookie_login()
		return
	_on_open_native_ruffle()


# ---------------------------------------------------------------- task lists

func _render_task_checks(filter: String) -> void:
	for child in task_grid.get_children():
		task_grid.remove_child(child)
		child.queue_free()
	task_checks.clear()

	var normalized := filter.strip_edges().to_lower()
	# 「全部任务」固定排在最前，其余任务保持原生顺序
	var ordered: Array = []
	for task in task_catalog:
		if str(task.get("id", "")) == PLANNER_TASK_ID:
			ordered.append(task)
	for task in task_catalog:
		if str(task.get("id", "")) != PLANNER_TASK_ID:
			ordered.append(task)
	for task in ordered:
		var task_id := str(task.get("id", ""))
		var task_name := str(task.get("name", task_id))
		# 搜索优先于分类筛选：搜索词非空时跨全部分类匹配，避免在
		# 当前标签下搜不到其它分类的任务；搜索为空时才按分类标签筛选。
		# 「全部任务」是跨分类的总入口，只在「全部」标签下显示，
		# 避免每个分类都重复出现
		var searching := not normalized.is_empty()
		if native_mode and not searching and task_category_filter != "全部":
			if task_id == PLANNER_TASK_ID:
				continue
			if str(task.get("category", "")) != task_category_filter:
				continue
		if searching:
			if not task_name.to_lower().contains(normalized) and not task_id.to_lower().contains(normalized):
				continue
		var chip := Button.new()
		chip.text = task_name
		chip.tooltip_text = str(task.get("description", task_id))
		chip.toggle_mode = true
		chip.button_pressed = bool(task_selection.get(task_id, false))
		chip.clip_text = true
		chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
		chip.focus_mode = Control.FOCUS_NONE
		# 放行拖动事件：从任务按钮上起手也能滑动任务列表；
		# 拖动时手指会移出按钮，松开不会误触切换
		chip.mouse_filter = Control.MOUSE_FILTER_PASS
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.custom_minimum_size = Vector2(0, 46)
		chip.add_theme_font_size_override("font_size", 15)
		_apply_task_chip_style(chip)
		chip.toggled.connect(_on_task_toggled.bind(task_id))
		task_grid.add_child(chip)
		task_checks[task_id] = chip

	_refresh_task_count_label()


## 计数条：「显示 X / 总数 · 已选 Y」；当 Y 里包含被当前分类标签或
## 搜索词滤掉、眼前看不到的已选任务时，追加隐藏数量提示，
## 保证「运行范围」对用户透明，不会出现看不见的勾选混进执行
func _refresh_task_count_label() -> void:
	if task_count_label == null:
		return
	var visible_selected := 0
	for chip in task_checks.values():
		if chip.button_pressed:
			visible_selected += 1
	var selected_total := _selected_task_ids().size()
	var text := "显示 %d / %d 项 · 已选 %d 项" % [
		task_checks.size(),
		task_catalog.size(),
		selected_total,
	]
	if selected_total > visible_selected:
		text += "（另有 %d 项被筛选隐藏）" % (selected_total - visible_selected)
	task_count_label.text = text


## 「全部任务」与单项任务互斥，避免二者叠加重复执行
func _on_task_toggled(pressed: bool, task_id: String) -> void:
	task_selection[task_id] = pressed
	if pressed:
		if task_id == PLANNER_TASK_ID:
			for task in task_catalog:
				var other_id := str(task.get("id", ""))
				if other_id == PLANNER_TASK_ID:
					continue
				task_selection[other_id] = false
				var chip: Button = task_checks.get(other_id)
				if chip != null:
					chip.set_pressed_no_signal(false)
		elif bool(task_selection.get(PLANNER_TASK_ID, false)):
			task_selection[PLANNER_TASK_ID] = false
			var planner_chip: Button = task_checks.get(PLANNER_TASK_ID)
			if planner_chip != null:
				planner_chip.set_pressed_no_signal(false)
	_refresh_task_count_label()


func _on_task_search_changed(text: String) -> void:
	_render_task_checks(text)


# ------------------------------------------------------------------ account

func _refresh_accounts(preferred_qq := "") -> void:
	var accounts := store.load_all()
	var qqs := accounts.keys()
	qqs.sort()

	account_option.clear()
	if qqs.is_empty():
		account_option.add_item("尚未导入账号")
		account_option.disabled = true
		delete_button.disabled = true
		active_qq = ""
		_set_status("尚未导入账号", "muted")
		_update_account_header("", 0)
		_update_avatar_style(false)
		_load_material_stock_cache()
		_refresh_material_stock_ui()
		_refresh_material_detail()
		_refresh_material_task_ui()
		_refresh_changmeng_ui()
		_refresh_scene_ui()
		_refresh_settings_ui()
		return

	account_option.disabled = false
	delete_button.disabled = false
	var selected_index := 0
	for index in range(qqs.size()):
		var qq: String = qqs[index]
		account_option.add_item("QQ %s" % qq)
		account_option.set_item_metadata(index, qq)
		if qq == preferred_qq or (preferred_qq.is_empty() and qq == active_qq):
			selected_index = index

	account_option.select(selected_index)
	active_qq = str(account_option.get_item_metadata(selected_index))
	_set_status("当前账号: QQ %s" % active_qq, "success")
	_update_account_header(active_qq, qqs.size())
	_update_avatar_style(true)
	_refresh_report()
	_load_material_stock_cache()
	_refresh_material_stock_ui()
	_refresh_material_detail()
	_refresh_material_stock()
	_refresh_material_task_ui()
	_refresh_changmeng_ui()
	_refresh_scene_ui()
	_refresh_settings_ui()


func _update_account_header(qq: String, count: int) -> void:
	if account_name_label == null:
		return
	if qq.is_empty():
		account_name_label.text = "未登录"
		account_status_label.text = "点击头像或「QQ 一键登录」，直接进入游戏"
	else:
		account_name_label.text = "QQ %s" % qq
		account_status_label.text = "已保存 · 共 %d 个账号 · 点击头像管理" % count


func _update_avatar_style(logged_in: bool) -> void:
	if avatar_button == null:
		return
	var normal := _circle_style(COLOR_GOLD if logged_in else Color("#16243a"), COLOR_GOLD_BRIGHT if logged_in else Color("#3a5378"))
	avatar_button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = COLOR_GOLD_BRIGHT if logged_in else Color("#1e314c")
	avatar_button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = COLOR_GOLD_DEEP if logged_in else Color("#101c2e")
	avatar_button.add_theme_stylebox_override("pressed", pressed)
	avatar_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	avatar_button.add_theme_color_override("font_color", COLOR_GOLD_INK if logged_in else COLOR_GOLD)
	avatar_button.add_theme_color_override("font_hover_color", COLOR_GOLD_INK if logged_in else COLOR_GOLD_BRIGHT)


func _on_account_selected(index: int) -> void:
	active_qq = str(account_option.get_item_metadata(index))
	_update_account_header(active_qq, account_option.item_count)
	_update_avatar_style(true)
	_set_status("当前账号: QQ %s" % active_qq, "success")
	if cookie_edit != null:
		cookie_edit.text = ""
	_refresh_report()
	_load_material_stock_cache()
	_refresh_material_stock_ui()
	_refresh_material_detail()
	_refresh_material_stock()
	_refresh_material_task_ui()
	_refresh_changmeng_ui()
	_refresh_scene_ui()
	_refresh_settings_ui()


func _on_open_cookie_login() -> void:
	if busy:
		return
	if not native_bridge.available:
		_set_status("自动登录仅支持 Android 版本", "error")
		return
	if not native_bridge.open_cookie_login():
		_set_status("网页登录窗口打开失败", "error")
		return

	_set_busy(true)
	_set_status("请在网页完成 QQ 登录，Cookie 会自动提取", "info")
	while true:
		await get_tree().create_timer(0.4).timeout
		var result := native_bridge.poll_cookie_login()
		if result == "CANCELLED":
			_set_busy(false)
			_set_status("已关闭网页登录，未获取 Cookie", "warning")
			return
		if result.begins_with("COOKIE:"):
			cookie_edit.text = result.trim_prefix("COOKIE:")
			_set_busy(false)
			_set_status("Cookie 已获取，正在保存并校验", "success")
			await _on_save_and_verify()
			return


func _on_save_and_verify() -> void:
	if busy:
		return
	if cookie_edit.text.strip_edges().is_empty():
		if active_qq.is_empty():
			_set_status("请先粘贴 Cookie", "error")
			return
		var saved_accounts := store.load_all()
		if not saved_accounts.has(active_qq):
			_set_status("账号记录不存在，请重新导入", "error")
			return
		var saved_cookie := str(saved_accounts[active_qq].get("cookie", ""))
		_append_log("账号", "校验已保存账号 QQ %s" % active_qq, "info")
		await _verify_saved_account(active_qq, saved_cookie)
		return

	var result := store.save_cookie(cookie_edit.text)
	if not result.get("ok", false):
		_set_status(str(result.get("error", "Cookie 格式错误")), "error")
		_append_log("账号", str(result.get("error", "Cookie 格式错误")), "error")
		return

	var qq: String = result.qq
	var cookie: String = result.cookie
	cookie_edit.text = ""
	_refresh_accounts(qq)
	_append_log("账号", "已保存 QQ %s，开始校验" % qq, "info")
	await _verify_saved_account(qq, cookie)


func _verify_saved_account(qq: String, cookie: String) -> void:
	_set_busy(true)
	var client := DldClientScript.new()
	client.configure(qq, cookie)
	client.request_log.connect(_on_client_log)
	add_child(client)
	var response := await client.get_json("cmd=limit&op=login")
	if response.ok:
		var data: Dictionary = response.data
		if int(data.get("ret", -1)) == 0 and int(data.get("duration", 0)) == 0:
			_set_status("QQ %s: Cookie 有效" % qq, "success")
			_mark_account_verified(qq, true)
			_append_log("账号", "QQ %s 登录校验成功" % qq, "success")
		else:
			_set_status("QQ %s: 校验未通过" % qq, "warning")
			_mark_account_verified(qq, false)
			_append_log("账号", "QQ %s 校验未通过: %s" % [qq, data.get("msg", "")], "warning")
	else:
		_set_status("QQ %s: %s" % [qq, response.error], "error")
	client.queue_free()
	_set_busy(false)


func _mark_account_verified(qq: String, valid: bool) -> void:
	if account_status_label == null or qq != active_qq:
		return
	if valid:
		account_status_label.text = "已登录 · Cookie 有效 · 点击头像管理"
	else:
		account_status_label.text = "Cookie 可能失效 · 点击头像重新登录"


func _on_delete_account() -> void:
	if busy or active_qq.is_empty():
		return
	if store.remove_account(active_qq):
		_append_log("账号", "已删除 QQ %s" % active_qq, "warning")
		active_qq = ""
		_refresh_accounts()
	else:
		_set_status("删除账号失败", "error")


# -------------------------------------------------------------- task actions

func _on_select_daily() -> void:
	for task in task_catalog:
		var task_id := str(task.get("id", ""))
		if native_mode:
			task_selection[task_id] = DEFAULT_NATIVE_TASK_IDS.has(task_id)
		else:
			task_selection[task_id] = bool(task.get("default", false))
	# 「全部任务」只显示在「全部」标签下，按钮触发后同步切过去，
	# 让唯一的已选项看得见
	if native_mode:
		task_category_filter = "全部"
		for key in task_category_buttons:
			var chip: Button = task_category_buttons[key]
			chip.set_pressed_no_signal(key == "全部")
	_render_task_checks(task_search.text if task_search != null else "")
	_append_log("系统", "已选中「全部任务」；单项玩法保持关闭。", "info")


func _on_clear_tasks() -> void:
	for task in task_catalog:
		task_selection[str(task.get("id", ""))] = false
	_render_task_checks(task_search.text if task_search != null else "")


func _selected_task_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for task in task_catalog:
		var task_id := str(task.get("id", ""))
		if not task_id.is_empty() and bool(task_selection.get(task_id, false)):
			ids.append(task_id)
	return ids


func _on_run_tasks() -> void:
	if busy or task_running:
		return
	if active_qq.is_empty():
		main_tabs.current_tab = TAB_HOME
		_set_status("请先登录 QQ", "error")
		return

	var ids := _selected_task_ids()
	if ids.is_empty():
		_set_status("至少选择一个任务", "warning")
		return

	var accounts := store.load_all()
	if not accounts.has(active_qq):
		_set_status("账号记录不存在，请重新导入", "error")
		return
	var cookie := str(accounts[active_qq].get("cookie", ""))
	if cookie.is_empty():
		_set_status("账号 Cookie 为空，请重新导入", "error")
		return

	_set_task_running(true)
	main_tabs.current_tab = TAB_LOGS
	_append_log("系统", "开始 QQ %s，共 %d 项任务" % [active_qq, ids.size()], "info")

	if native_mode:
		await _run_native_tasks(ids, cookie)
		_set_task_running(false)
		_refresh_material_task_ui()
		_refresh_material_stock(true)
		return

	var client := DldClientScript.new()
	client.configure(active_qq, cookie)
	client.request_log.connect(_on_client_log)
	add_child(client)

	var runner := DldTaskRunnerScript.new()
	runner.task_log.connect(_on_task_log)
	add_child(runner)
	var summary: Dictionary = await runner.run_ids(ids, client, active_qq)
	_set_status("运行结束: 成功 %d, 失败 %d" % [summary.succeeded, summary.failed], "success" if summary.failed == 0 else "warning")
	DailyReportScript.record_run(
		active_qq,
		"desktop_batch",
		"基础任务批次",
		int(float(summary.get("elapsed", 0.0)) * 1000.0),
		int(summary.get("failed", 0)) == 0,
		"成功 %d 项，失败 %d 项" % [int(summary.get("succeeded", 0)), int(summary.get("failed", 0))]
	)
	_refresh_report()

	client.queue_free()
	runner.queue_free()
	_set_task_running(false)
	_refresh_material_task_ui()
	_refresh_material_stock(true)


func _run_native_tasks(ids: PackedStringArray, cookie: String) -> void:
	var succeeded := 0
	var failed := 0
	var data_dir := OS.get_user_data_dir()

	for task_id in ids:
		var task_name := task_id
		for task in task_catalog:
			if str(task.get("id", "")) == task_id:
				task_name = str(task.get("name", task_id))
				break

		_append_log(task_name, "开始（原生全量任务）", "info")
		var operation_id := native_bridge.start_task(cookie, active_qq, task_id, data_dir)
		if operation_id.is_empty():
			failed += 1
			_append_log(task_name, native_bridge.error, "error")
			DailyReportScript.record_run(active_qq, task_id, task_name, 0, false, native_bridge.error)
			continue

		var timeout_ms := (
			NATIVE_PLANNER_TIMEOUT_MS
			if task_id == PLANNER_TASK_ID
			else NATIVE_TASK_TIMEOUT_MS
		)
		var started := Time.get_ticks_msec()
		var raw := ""
		while raw.is_empty():
			await get_tree().create_timer(0.25).timeout
			_append_native_events(native_bridge.poll_events(operation_id), task_name)
			raw = native_bridge.poll_task(operation_id)
			if Time.get_ticks_msec() - started > timeout_ms:
				break
		_append_native_events(native_bridge.poll_events(operation_id), task_name)

		var elapsed_ms := Time.get_ticks_msec() - started

		if raw.is_empty():
			failed += 1
			var timeout_text := "执行超时（%d 秒）" % int(timeout_ms / 1000)
			_append_log(task_name, timeout_text, "error")
			DailyReportScript.record_run(active_qq, task_id, task_name, elapsed_ms, false, timeout_text)
			continue
		var parsed: Variant = JSON.parse_string(raw)
		if typeof(parsed) != TYPE_DICTIONARY:
			failed += 1
			_append_log(task_name, "原生任务返回无效 JSON", "error")
			DailyReportScript.record_run(active_qq, task_id, task_name, elapsed_ms, false, "原生任务返回无效 JSON")
			continue

		if bool(parsed.get("ok", false)):
			succeeded += 1
			_append_log(task_name, "完成", "success")
			DailyReportScript.record_run(active_qq, task_id, task_name, elapsed_ms, true)
		else:
			failed += 1
			var failure_text := str(parsed.get("error", "任务未成功完成"))
			_append_log(task_name, failure_text, "error")
			DailyReportScript.record_run(active_qq, task_id, task_name, elapsed_ms, false, failure_text)

		if bool(parsed.get("invalid_cookie", false)):
			_set_status("Cookie 已失效，停止后续任务", "error")
			break
		if bool(parsed.get("maintenance", false)):
			_set_status("服务器维护中，停止后续任务", "warning")
			break
		_set_status("进度: 成功 %d, 失败 %d" % [succeeded, failed], "info")

	_append_log(
		"汇总",
		"原生任务成功 %d 项，失败 %d 项" % [succeeded, failed],
		"info" if failed == 0 else "warning"
	)
	_set_status(
		"运行结束: 成功 %d, 失败 %d" % [succeeded, failed],
		"success" if failed == 0 else "warning"
	)
	_refresh_report()


func _append_native_events(raw_events: String, fallback_task: String) -> void:
	for line in raw_events.split("\n", false):
		var event: Variant = JSON.parse_string(line)
		if typeof(event) == TYPE_DICTIONARY:
			_append_log(
				str(event.get("task", fallback_task)),
				str(event.get("message", "")),
				"info",
				str(event.get("time", ""))
			)


# ------------------------------------------------------------------- status

func _set_busy(value: bool) -> void:
	busy = value
	var buttons := [save_button, cookie_login_button, delete_button, select_daily_button, clear_tasks_button, game_button]
	for button in buttons:
		if button != null:
			button.disabled = value
	if task_search != null:
		task_search.editable = not value
	for chip in task_checks.values():
		if chip != null:
			chip.disabled = value
	_refresh_run_button()


# 任务运行期间不禁用整个界面，只锁住「运行」按钮，其他页面/选择/搜索保持可交互
func _set_task_running(value: bool) -> void:
	task_running = value
	if run_button != null:
		run_button.text = "任务运行中…" if value else "运行选中任务"
	_refresh_run_button()


func _refresh_run_button() -> void:
	if run_button != null:
		run_button.disabled = busy or task_running


func _set_status(text: String, level: String) -> void:
	if status_label == null:
		return
	status_label.text = text
	match level:
		"success":
			status_label.add_theme_color_override("font_color", COLOR_SUCCESS)
		"warning":
			status_label.add_theme_color_override("font_color", COLOR_WARNING)
		"error":
			status_label.add_theme_color_override("font_color", COLOR_ERROR)
		_:
			status_label.add_theme_color_override("font_color", COLOR_MUTED)


func _on_client_log(message: String, level: String) -> void:
	_append_log("接口", message, level)


func _on_task_log(task_name: String, message: String, level: String) -> void:
	_append_log(task_name, message, level)


func _append_log(source: String, message: String, level: String, display_time := "") -> void:
	if log_view == null:
		return
	source = _normalize_log_text(source)
	message = _normalize_log_text(message)
	var timestamp := display_time if not display_time.is_empty() else Time.get_time_string_from_system()
	var entry := {
		"time": timestamp,
		"source": source,
		"message": message,
		"level": level,
	}
	log_history.append(entry)
	if log_history.size() > MAX_LOG_ENTRIES:
		log_history.pop_front()
		# 只移除最旧的一段，避免每条日志都整页重绘（大量日志时会卡顿）
		if log_view.get_paragraph_count() > 0:
			log_view.remove_paragraph(0, true)
	_draw_log_entry(entry)
	_update_log_count()
	# 替代 RichTextLabel 的 scroll_following（日志已改为 ScrollContainer 包裹，
	# RTL 不再内部滚动）：新日志到达后跟随到底部。立即钳到当前底部兜底，
	# 再延迟一帧精确对齐（文本布局可能晚一帧，滚动条最大值还没更新）
	if log_scroll != null:
		log_scroll.scroll_vertical = 1 << 24
	_scroll_logs_to_bottom.call_deferred()


func _draw_log_entry(entry: Dictionary) -> void:
	var color := COLOR_TEXT
	match str(entry.level):
		"success":
			color = COLOR_SUCCESS
		"warning":
			color = COLOR_WARNING
		"error":
			color = COLOR_ERROR
		_:
			color = COLOR_MUTED
	log_view.push_color(COLOR_MUTED)
	log_view.add_text("[%s] %s  " % [entry.time, entry.source])
	log_view.pop()
	log_view.push_color(color)
	log_view.add_text(entry.message)
	log_view.pop()
	log_view.newline()


func _render_log_history() -> void:
	log_view.clear()
	for entry in log_history:
		_draw_log_entry(entry)
	_update_log_count()
	# 重绘全部历史后同样滚到底部
	_scroll_logs_to_bottom.call_deferred()


func _scroll_logs_to_bottom() -> void:
	if log_scroll == null:
		return
	log_scroll.scroll_vertical = int(log_scroll.get_v_scroll_bar().max_value)


func _update_log_count() -> void:
	if log_count_label != null:
		log_count_label.text = "%d 条" % log_history.size()


func _clear_logs() -> void:
	log_history.clear()
	log_view.clear()
	_update_log_count()


func _copy_logs() -> void:
	var lines := PackedStringArray()
	for entry in log_history:
		lines.append("[%s] %s  %s" % [entry.time, entry.source, entry.message])
	DisplayServer.clipboard_set("\n".join(lines))
	_set_status("日志已复制到剪贴板", "success")


# --------------------------------------------------------------- game launch

func _on_open_replay() -> void:
	if active_qq.is_empty():
		_set_status("请先导入账号", "error")
		return
	var accounts := store.load_all()
	if not accounts.has(active_qq):
		_set_status("账号记录不存在", "error")
		return
	var cookie := str(accounts[active_qq].get("cookie", ""))
	if not native_bridge.open_replay(cookie, active_qq):
		_set_status("战斗回放窗口打开失败", "error")


func _on_open_live_game() -> void:
	if active_qq.is_empty():
		_set_status("请先导入账号", "error")
		return
	var accounts := store.load_all()
	if not accounts.has(active_qq):
		_set_status("账号记录不存在", "error")
		return
	var cookie := str(accounts[active_qq].get("cookie", ""))
	if not native_bridge.open_live_game(cookie, active_qq):
		_set_status("实时游戏窗口打开失败", "error")


func _on_open_native_ruffle() -> void:
	if active_qq.is_empty():
		_set_status("请先导入账号", "error")
		return
	var accounts := store.load_all()
	if not accounts.has(active_qq):
		_set_status("账号记录不存在", "error")
		return
	var cookie := str(accounts[active_qq].get("cookie", ""))
	if not native_bridge.open_native_ruffle(cookie, active_qq):
		_set_status("原生 Ruffle 启动失败", "error")


func _normalize_log_text(text: String) -> String:
	return text.replace("：", ": ").replace("，", ", ").replace("；", "; ").replace("（", "(").replace("）", ")")


func _load_app_prefs() -> void:
	if not FileAccess.file_exists(APP_PREFS_PATH):
		return
	var reader := FileAccess.open(APP_PREFS_PATH, FileAccess.READ)
	if reader == null:
		return
	var parsed: Variant = JSON.parse_string(reader.get_as_text())
	reader.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var target := int(parsed.get("activity_target", 100))
	if ACTIVITY_TARGETS.has(target):
		activity_target = target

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

const DEFAULT_NATIVE_TASK_IDS := [
	"zhi_neng_ri_chang",
]

## 单个原生任务的默认等待上限：180 秒
const NATIVE_TASK_TIMEOUT_MS := 180_000
## 智能日常要串行执行全部玩法，按 45 分钟上限等待
const NATIVE_PLANNER_TIMEOUT_MS := 2_700_000
const MAX_LOG_ENTRIES := 2000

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
var game_button: Button
var daily_button: Button
var tasks_shortcut_button: Button
var run_button: Button
var save_button: Button
var cookie_login_button: Button
var delete_button: Button
var select_daily_button: Button
var select_all_button: Button
var clear_tasks_button: Button
var task_search: LineEdit
var task_grid: GridContainer
var task_count_label: Label
var main_tabs: TabContainer
var view_logs_button: Button
var log_count_label: Label
var nav_buttons: Array[Button] = []
var log_history: Array[Dictionary] = []

var report_date := ""
var report_date_label: Label
var report_summary_grid: GridContainer
var report_timeline: Control
var report_gains_box: VBoxContainer
var report_material_box: VBoxContainer
var report_task_box: VBoxContainer
var report_issue_box: VBoxContainer
var report_date_hint: Label

var player_input: LineEdit
var player_query_button: Button
var player_copy_button: Button
var player_result_view: RichTextLabel
var player_status_label: Label
var player_busy := false
var last_player_profile: Variant = null
var last_player_uin := ""

var material_detail_box: VBoxContainer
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


func _ready() -> void:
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


func _dbg_scroll_input(ev: InputEvent, tag: String) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		print("[DBG] %s scroll btn=%d pressed=%s pos=%s handled=%s" % [tag, mb.button_index, mb.is_pressed(), mb.position, get_viewport().is_input_handled()])
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		print("[DBG] %s scroll motion rel=%s pos=%s" % [tag, mm.relative, mm.position])


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).is_pressed():
		var hovered := get_viewport().gui_get_hovered_control()
		var chain := ""
		var node: Node = hovered
		while node != null and chain.length() < 12:
			if node is Control:
				chain += "%s(%d) < " % [node.get_class(), (node as Control).mouse_filter]
			node = node.get_parent()
		print("[DBG] press at %s hovered chain: %s" % [(event as InputEventMouseButton).position, chain])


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

	material_detail_box = VBoxContainer.new()
	material_detail_box.add_theme_constant_override("separation", 8)
	detail_panel.add_child(material_detail_box)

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
	_refresh_material_detail()


func _build_material_stock_panel(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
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
	client.queue_free()
	material_stock_loading = false
	if not is_inside_tree():
		return
	if request_qq != active_qq:
		# 请求期间切换了账号：结果只写入该账号的快照，不覆盖当前账号界面
		if bool(response.get("ok", false)):
			MaterialStockScript.record_snapshot(request_qq, MaterialStockScript.parse_bag_counts(response.get("data", {})))
		return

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


func _refresh_material_detail() -> void:
	if material_detail_box == null:
		return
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

	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 12)
	body.add_child(quick_row)

	daily_button = _make_button("一键日常\n执行推荐任务", 86, 17)
	_apply_card_button(daily_button)
	daily_button.pressed.connect(_on_quick_daily)
	quick_row.add_child(daily_button)

	tasks_shortcut_button = _make_button("任务中心\n自定义选择", 86, 17)
	_apply_card_button(tasks_shortcut_button)
	tasks_shortcut_button.pressed.connect(_scroll_to_tasks)
	quick_row.add_child(tasks_shortcut_button)

	_build_material_card(body)

	var account_card := PanelContainer.new()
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

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 8)
	body.add_child(preset_row)

	select_daily_button = _make_button("默认任务", 44, 15)
	select_daily_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(select_daily_button)
	select_daily_button.pressed.connect(_on_select_daily)
	preset_row.add_child(select_daily_button)

	select_all_button = _make_button("全选", 44, 15)
	select_all_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(select_all_button)
	select_all_button.pressed.connect(_on_select_all)
	preset_row.add_child(select_all_button)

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
	task_scroll.gui_input.connect(_dbg_scroll_input.bind("task"))

	task_grid = GridContainer.new()
	task_grid.columns = 2
	task_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	task_grid.add_theme_constant_override("h_separation", 10)
	task_grid.add_theme_constant_override("v_separation", 8)
	task_scroll.add_child(task_grid)
	_render_task_checks("")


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
	var log_style := _panel_style(Color("#080f1b"), Color(0.14, 0.23, 0.36, 1), 16, 1)
	log_style.content_margin_left = 14
	log_style.content_margin_right = 14
	log_style.content_margin_top = 12
	log_style.content_margin_bottom = 12
	log_panel.add_theme_stylebox_override("panel", log_style)
	log_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(log_panel)

	log_view = RichTextLabel.new()
	log_view.bbcode_enabled = false
	log_view.fit_content = false
	log_view.scroll_active = true
	log_view.scroll_following = true
	log_view.selection_enabled = true
	log_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_panel.add_child(log_view)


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

	var prev_button := _make_button("前一天", 40, 14)
	prev_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(prev_button)
	prev_button.pressed.connect(_on_report_shift.bind(-1))
	date_row.add_child(prev_button)

	var today_button := _make_button("今天", 40, 14)
	today_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(today_button)
	today_button.pressed.connect(_on_report_today)
	date_row.add_child(today_button)

	var next_button := _make_button("后一天", 40, 14)
	next_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(next_button)
	next_button.pressed.connect(_on_report_shift.bind(1))
	date_row.add_child(next_button)

	var refresh_button := _make_button("刷新", 40, 14)
	refresh_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_small_button(refresh_button)
	refresh_button.pressed.connect(_refresh_report)
	date_row.add_child(refresh_button)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_touch_scrollbar(scroll)
	body.add_child(scroll)
	scroll.gui_input.connect(_dbg_scroll_input.bind("report"))

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	var timeline_panel := PanelContainer.new()
	timeline_panel.add_theme_stylebox_override("panel", _card_style())
	timeline_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(timeline_panel)

	var timeline_box := VBoxContainer.new()
	timeline_box.add_theme_constant_override("separation", 4)
	timeline_panel.add_child(timeline_box)

	var timeline_title := Label.new()
	timeline_title.text = "任务时间线"
	timeline_title.add_theme_font_size_override("font_size", 16)
	timeline_title.add_theme_color_override("font_color", COLOR_TEXT)
	timeline_box.add_child(timeline_title)

	report_timeline = TimelineViewScript.new()
	timeline_box.add_child(report_timeline)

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
	report_material_box = _make_report_section(content, "今日材料")
	report_task_box = _make_report_section(content, "任务产出")
	report_issue_box = _make_report_section(content, "异常记录")


func _make_report_section(parent: VBoxContainer, title_text: String) -> VBoxContainer:
	var panel := PanelContainer.new()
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
		button.add_theme_font_size_override("font_size", 19)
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


func _scroll_to_tasks() -> void:
	main_tabs.current_tab = TAB_TASKS


func _scroll_to_logs() -> void:
	main_tabs.current_tab = TAB_LOGS


# ------------------------------------------------------------------- report

func _on_report_shift(days: int) -> void:
	if report_date.is_empty():
		report_date = DailyReportScript.today_string()
	report_date = DailyReportScript.shift_date(report_date, days)
	_refresh_report()


func _on_report_today() -> void:
	report_date = DailyReportScript.today_string()
	_refresh_report()


func _refresh_report() -> void:
	if report_timeline == null:
		return
	var today := DailyReportScript.today_string()
	if report_date.is_empty():
		report_date = today
	if report_date_label != null:
		var date_text := report_date
		if report_date == today:
			date_text += " · 今天"
		elif report_date == DailyReportScript.shift_date(today, -1):
			date_text += " · 昨天"
		report_date_label.text = date_text

	if active_qq.is_empty():
		report_timeline.set_runs([])
		_fill_report_summary({})
		_clear_report_rows(report_gains_box, "请先登录账号")
		_clear_report_rows(report_material_box, "登录并运行任务后，这里会按系统列出今日已获得 / 未获得的材料")
		_clear_report_rows(report_task_box, "登录并运行任务后，这里会按任务汇总产出")
		_clear_report_rows(report_issue_box, "暂无异常记录")
		if report_date_hint != null:
			report_date_hint.text = "日报读取本机任务日志，登录后自动显示。"
		return

	var day := DailyReportScript.load_day(active_qq, report_date)
	report_timeline.set_runs(day.timeline)
	_fill_report_summary(day)
	_fill_report_gains(day)
	_fill_report_materials(day.material_groups)
	_fill_report_tasks(day.task_rows)
	_fill_report_issues(day.issues)
	if report_date_hint != null:
		if int(day.entry_count) == 0 and int(day.run_count) == 0:
			report_date_hint.text = "QQ %s 在 %s 没有任务日志。" % [active_qq, report_date]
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


func _fill_report_summary(day: Dictionary) -> void:
	if report_summary_grid == null:
		return
	for child in report_summary_grid.get_children():
		report_summary_grid.remove_child(child)
		child.queue_free()
	var has_data := not day.is_empty()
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


func _fill_report_gains(day: Dictionary) -> void:
	if report_gains_box == null:
		return
	for child in report_gains_box.get_children():
		report_gains_box.remove_child(child)
		child.queue_free()

	var stats: Array = day.get("stats", [])
	var items: Array = day.get("items", [])
	var costs: Array = day.get("costs", [])
	if stats.is_empty() and items.is_empty() and costs.is_empty():
		report_gains_box.add_child(_make_muted_label("这一天没有识别到收益记录"))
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


func _fill_report_materials(groups: Array) -> void:
	if report_material_box == null:
		return
	for child in report_material_box.get_children():
		report_material_box.remove_child(child)
		child.queue_free()
	if groups.is_empty():
		report_material_box.add_child(_make_muted_label("这一天没有识别到材料收益"))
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
		"今日收获 %d 种材料，覆盖 %d/%d 个系统；%d 种未获得"
		% [gained_names.size(), covered, groups.size(), missing_names.size()]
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
			"本日未涉及：" + "、".join(untouched)
		))


func _fill_report_tasks(rows: Array) -> void:
	if report_task_box == null:
		return
	for child in report_task_box.get_children():
		report_task_box.remove_child(child)
		child.queue_free()
	if rows.is_empty():
		report_task_box.add_child(_make_muted_label("这一天没有任务产出记录"))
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
		time_label.text = str(issue.get("time", ""))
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


func _on_quick_daily() -> void:
	if busy:
		return
	_on_select_daily()
	if active_qq.is_empty():
		main_tabs.current_tab = 0
		_set_status("请先登录 QQ，再进行一键日常", "warning")
		_on_open_cookie_login()
		return
	_on_run_tasks()


# ---------------------------------------------------------------- task lists

func _render_task_checks(filter: String) -> void:
	for child in task_grid.get_children():
		task_grid.remove_child(child)
		child.queue_free()
	task_checks.clear()

	var normalized := filter.strip_edges().to_lower()
	var visible_count := 0
	for task in task_catalog:
		var task_id := str(task.get("id", ""))
		var task_name := str(task.get("name", task_id))
		if not normalized.is_empty():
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
		visible_count += 1

	if task_count_label != null:
		task_count_label.text = "显示 %d / %d 项 · 已选 %d 项" % [
			visible_count,
			task_catalog.size(),
			_selected_task_ids().size(),
		]


func _on_task_toggled(pressed: bool, task_id: String) -> void:
	task_selection[task_id] = pressed
	if task_count_label != null:
		task_count_label.text = "显示 %d / %d 项 · 已选 %d 项" % [
			task_checks.size(),
			task_catalog.size(),
			_selected_task_ids().size(),
		]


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
	_render_task_checks(task_search.text if task_search != null else "")
	_append_log("系统", "已恢复推荐日常任务；其他玩法保持关闭。", "info")


func _on_select_all() -> void:
	for task in task_catalog:
		task_selection[str(task.get("id", ""))] = true
	_render_task_checks(task_search.text if task_search != null else "")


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
			if task_id == "zhi_neng_ri_chang"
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
	var buttons := [save_button, cookie_login_button, delete_button, select_daily_button, select_all_button, clear_tasks_button, game_button, daily_button]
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

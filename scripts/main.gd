extends Control

const AccountStoreScript = preload("res://scripts/core/account_store.gd")
const NativeShellBridgeScript = preload("res://scripts/core/native_shell_bridge.gd")
const DldClientScript = preload("res://scripts/core/dld_client.gd")
const DailyReportScript = preload("res://scripts/core/daily_report.gd")
const PlayerProfileScript = preload("res://scripts/core/player_profile.gd")
const TimelineViewScript = preload("res://scripts/ui/timeline_view.gd")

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
const TAB_ACCOUNT := 1
const TAB_REPORT := 2
const TAB_PLAYER := 3
const NAV_TITLES := ["首页", "账号", "日报", "查人"]

var store := AccountStoreScript.new()
var shell_bridge := NativeShellBridgeScript.new()
var active_qq := ""
var busy := false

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
var game_button: Button
var login_button: Button
var save_button: Button
var delete_button: Button
var main_tabs: TabContainer
var nav_buttons: Array[Button] = []

var report_date := ""
var report_date_label: Label
var report_summary_grid: GridContainer
var report_timeline: Control
var report_gains_box: VBoxContainer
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


func _ready() -> void:
	_build_ui()
	_refresh_accounts()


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


func _card_style() -> StyleBoxFlat:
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


func _apply_option_button(option: OptionButton) -> void:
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
	home_page.add_child(home_scroll)
	var home_body := VBoxContainer.new()
	home_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_body.add_theme_constant_override("separation", 14)
	home_scroll.add_child(home_body)
	_build_home(home_body)

	var account_page := _make_page("账号")
	var account_scroll := ScrollContainer.new()
	account_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	account_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	account_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	account_page.add_child(account_scroll)
	var account_body := VBoxContainer.new()
	account_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	account_body.add_theme_constant_override("separation", 14)
	account_scroll.add_child(account_body)
	_build_account_page(account_body)

	var report_page := _make_page("日报")
	_build_report_page(report_page)

	var player_page := _make_page("查人")
	_build_player_page(player_page)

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


func _build_home(body: VBoxContainer) -> void:
	body.add_child(_spacer(2))

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	body.add_child(header)

	avatar_button = Button.new()
	avatar_button.text = "乐"
	avatar_button.custom_minimum_size = Vector2(66, 66)
	avatar_button.focus_mode = Control.FOCUS_NONE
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
	kicker.text = "Q 宠大乐斗 · 开源客户端"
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
	tagline.text = "原生 Ruffle 引擎流畅运行，登录即玩，不含自动化任务。"
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tagline.add_theme_font_size_override("font_size", 14)
	tagline.add_theme_color_override("font_color", COLOR_MUTED)
	hero_body.add_child(tagline)

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 8)
	hero_body.add_child(chip_row)
	chip_row.add_child(_make_pill("Ruffle 原生"))
	chip_row.add_child(_make_pill("本机存储"))
	chip_row.add_child(_make_pill("自动登录"))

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

	login_button = _make_button("QQ 一键登录\n自动获取 Cookie", 86, 17)
	_apply_card_button(login_button)
	login_button.pressed.connect(_on_open_cookie_login)
	quick_row.add_child(login_button)

	var manage_button := _make_button("账号管理\n切换与删除", 86, 17)
	_apply_card_button(manage_button)
	manage_button.pressed.connect(_scroll_to_accounts)
	quick_row.add_child(manage_button)

	var scope_card := PanelContainer.new()
	scope_card.add_theme_stylebox_override("panel", _card_style())
	body.add_child(scope_card)

	var scope_body := VBoxContainer.new()
	scope_body.add_theme_constant_override("separation", 8)
	scope_card.add_child(scope_body)

	var scope_title := Label.new()
	scope_title.text = "开源版边界"
	scope_title.add_theme_font_size_override("font_size", 20)
	scope_title.add_theme_color_override("font_color", COLOR_TEXT)
	scope_body.add_child(scope_title)

	var scope_text := Label.new()
	scope_text.text = "本版本只负责会话登录、游戏画面与玩家主动操作。仓库不包含批量任务引擎、自动领奖、自动战斗或定时执行流程。"
	scope_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scope_text.add_theme_font_size_override("font_size", 13)
	scope_text.add_theme_color_override("font_color", COLOR_MUTED)
	scope_body.add_child(scope_text)

	var footer := Label.new()
	footer.text = "非腾讯官方项目。Cookie 仅保存在本机应用私有目录；请使用自己的账号并遵守游戏服务条款。"
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_theme_font_size_override("font_size", 11)
	footer.add_theme_color_override("font_color", Color("#5f718c"))
	body.add_child(footer)
	body.add_child(_spacer(6))


func _build_account_page(body: VBoxContainer) -> void:
	body.add_child(_spacer(2))

	var title := Label.new()
	title.text = "账号与登录"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	body.add_child(title)

	var hint := Label.new()
	hint.text = "QQ 网页登录后自动提取 Cookie，仅保存在本机应用私有目录。"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", COLOR_MUTED)
	body.add_child(hint)

	var account_card := PanelContainer.new()
	account_card.add_theme_stylebox_override("panel", _card_style())
	body.add_child(account_card)

	var account_body := VBoxContainer.new()
	account_body.add_theme_constant_override("separation", 10)
	account_card.add_child(account_body)

	var login_button_main := _make_button("QQ 一键登录", 54, 19)
	_apply_outline_button(login_button_main)
	login_button_main.pressed.connect(_on_open_cookie_login)
	account_body.add_child(login_button_main)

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

	save_button = _make_button("保存 Cookie", 48, 17)
	_apply_outline_button(save_button)
	save_button.pressed.connect(_on_save_cookie)
	manual_cookie_box.add_child(save_button)

	status_label = Label.new()
	status_label.text = "尚未选择账号"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 13)
	status_label.add_theme_color_override("font_color", COLOR_MUTED)
	account_body.add_child(status_label)

	var risk := Label.new()
	risk.text = "请使用自己的账号，并自行评估会话保存在本机的风险。"
	risk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	risk.add_theme_font_size_override("font_size", 12)
	risk.add_theme_color_override("font_color", Color("#5f718c"))
	body.add_child(risk)
	body.add_child(_spacer(6))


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
	body.add_child(scroll)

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
	player_result_view.selection_enabled = true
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


func _scroll_to_accounts() -> void:
	main_tabs.current_tab = TAB_ACCOUNT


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
		_clear_report_rows(report_task_box, "登录并运行任务后，这里会按任务汇总产出")
		_clear_report_rows(report_issue_box, "暂无异常记录")
		if report_date_hint != null:
			report_date_hint.text = "日报读取本机任务日志，登录后自动显示。"
		return

	var day := DailyReportScript.load_day(active_qq, report_date)
	report_timeline.set_runs(day.timeline)
	_fill_report_summary(day)
	_fill_report_gains(day.gains)
	_fill_report_tasks(day.task_rows)
	_fill_report_issues(day.issues)
	if report_date_hint != null:
		if int(day.entry_count) == 0 and int(day.run_count) == 0:
			report_date_hint.text = "QQ %s 在 %s 没有任务日志。" % [active_qq, report_date]
		else:
			report_date_hint.text = (
				"QQ %s · 日志 %d 条 · 运行 %d 次 · 收益 %d 条 · 异常 %d 条"
				% [
					active_qq,
					int(day.entry_count),
					int(day.run_count),
					int(day.gain_count),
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
		str(int(day.get("gain_count", 0))) if has_data else "—",
		"条收益",
		COLOR_GOLD
	))
	report_summary_grid.add_child(_make_stat_card(
		str((day.get("issues", []) as Array).size()) if has_data else "—",
		"条异常",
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


func _fill_report_gains(gains: Array) -> void:
	if report_gains_box == null:
		return
	for child in report_gains_box.get_children():
		report_gains_box.remove_child(child)
		child.queue_free()
	if gains.is_empty():
		report_gains_box.add_child(_make_muted_label("这一天没有识别到收益记录"))
		return
	var limit := mini(gains.size(), 80)
	for index in range(limit):
		var gain: Dictionary = gains[index]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var time_label := Label.new()
		time_label.text = str(gain.get("time", ""))
		time_label.custom_minimum_size = Vector2(64, 0)
		time_label.add_theme_font_size_override("font_size", 12)
		time_label.add_theme_color_override("font_color", COLOR_MUTED)
		row.add_child(time_label)

		var category_label := Label.new()
		category_label.text = str(gain.get("category", "其他"))
		category_label.custom_minimum_size = Vector2(46, 0)
		category_label.add_theme_font_size_override("font_size", 13)
		category_label.add_theme_color_override("font_color", COLOR_GOLD)
		row.add_child(category_label)

		var message_label := Label.new()
		message_label.text = str(gain.get("message", ""))
		message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		message_label.add_theme_font_size_override("font_size", 13)
		message_label.add_theme_color_override("font_color", COLOR_TEXT)
		row.add_child(message_label)

		report_gains_box.add_child(row)
	if gains.size() > limit:
		report_gains_box.add_child(_make_muted_label("还有 %d 条收益未列出…" % (gains.size() - limit)))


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
		detail_label.text = "%d 条日志 · %d 条收益" % [
			int(row_data.get("entries", 0)),
			int(row_data.get("gains", 0)),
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

		var message_label := Label.new()
		message_label.text = "%s：%s" % [
			str(issue.get("task", "")),
			str(issue.get("message", "")),
		]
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
		main_tabs.current_tab = 1
		manual_cookie_box.visible = true
		manual_toggle_button.text = "收起手动输入 ▴"
	elif id >= 0 and id < menu_qqs.size():
		var qq: String = menu_qqs[id]
		for index in range(account_option.item_count):
			if str(account_option.get_item_metadata(index)) == qq:
				account_option.select(index)
				_on_account_selected(index)
				break
		main_tabs.current_tab = 0


func _toggle_manual_cookie() -> void:
	manual_cookie_box.visible = not manual_cookie_box.visible
	manual_toggle_button.text = "收起手动输入 ▴" if manual_cookie_box.visible else "手动输入 Cookie ▾"


func _on_primary_game_pressed() -> void:
	if active_qq.is_empty():
		_on_open_cookie_login()
		return
	_launch_game()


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
		_refresh_report()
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


func _on_open_cookie_login() -> void:
	if busy:
		return
	if not shell_bridge.available:
		_set_status("自动登录仅支持 Android 版本。", "error")
		return
	if not shell_bridge.open_cookie_login():
		_set_status("QQ 登录窗口打开失败。", "error")
		return

	_set_busy(true)
	_set_status("请在网页完成 QQ 登录，Cookie 会自动提取", "info")
	while true:
		await get_tree().create_timer(0.4).timeout
		var result := shell_bridge.poll_cookie_login()
		if result == "CANCELLED":
			_set_busy(false)
			_set_status("已关闭登录窗口，本机账号没有变化。", "warning")
			return
		if result.begins_with("COOKIE:"):
			cookie_edit.text = result.trim_prefix("COOKIE:")
			_set_busy(false)
			_set_status("Cookie 已获取，正在保存", "success")
			_on_save_cookie()
			return


func _on_save_cookie() -> void:
	if busy:
		return
	if cookie_edit.text.strip_edges().is_empty():
		_set_status("请先粘贴 Cookie", "error")
		return
	var result := store.save_cookie(cookie_edit.text)
	if not bool(result.get("ok", false)):
		_set_status(str(result.get("error", "Cookie 格式错误")), "error")
		return
	var qq := str(result.get("qq", ""))
	cookie_edit.text = ""
	_refresh_accounts(qq)
	_set_status("已保存 QQ %s，可以开始游戏" % qq, "success")


func _launch_game() -> void:
	if busy or active_qq.is_empty():
		return
	var accounts := store.load_all()
	if not accounts.has(active_qq):
		_set_status("本机账号记录不存在，请重新登录。", "error")
		return
	var cookie := str(accounts[active_qq].get("cookie", ""))
	if cookie.is_empty():
		_set_status("登录凭证为空，请重新登录。", "error")
		return

	_set_status("正在启动原生 Ruffle，请稍候。", "info")
	if not shell_bridge.open_native_ruffle(cookie, active_qq):
		_set_status("原生 Ruffle 启动失败。", "error")


func _on_delete_account() -> void:
	if busy or active_qq.is_empty():
		return
	var removed := active_qq
	if not store.remove_account(active_qq):
		_set_status("移除本机账号失败。", "error")
		return
	active_qq = ""
	_refresh_accounts()
	_set_status("已移除本机账号 %s。" % removed, "warning")


func _set_busy(value: bool) -> void:
	busy = value
	if login_button != null:
		login_button.disabled = value
	if game_button != null:
		game_button.disabled = value
	if save_button != null:
		save_button.disabled = value
	if delete_button != null:
		delete_button.disabled = value or active_qq.is_empty()
	if account_option != null:
		account_option.disabled = value or account_option.item_count == 0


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

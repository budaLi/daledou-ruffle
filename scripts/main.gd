extends Control

const AccountStoreScript = preload("res://scripts/core/account_store.gd")
const NativeShellBridgeScript = preload("res://scripts/core/native_shell_bridge.gd")

const COLOR_BG := Color("#080d17")
const COLOR_CARD := Color("#111b2d")
const COLOR_CARD_BORDER := Color("#263956")
const COLOR_TEXT := Color("#f4f1e8")
const COLOR_MUTED := Color("#9eafc8")
const COLOR_ACCENT := Color("#f2b84b")
const COLOR_SUCCESS := Color("#68d6b0")
const COLOR_ERROR := Color("#ff7d88")
const COLOR_WARNING := Color("#ffc76b")

var store := AccountStoreScript.new()
var shell_bridge := NativeShellBridgeScript.new()
var active_qq := ""
var busy := false

var account_option: OptionButton
var status_label: Label
var login_button: Button
var play_button: Button
var delete_button: Button


func _ready() -> void:
	_build_ui()
	_refresh_accounts()
	call_deferred("_auto_start")


func _auto_start() -> void:
	await get_tree().create_timer(0.25).timeout
	if not shell_bridge.available:
		_set_status("当前平台无法启动 Android 原生 Ruffle，请在 Android 手机上运行。", "error")
		return
	if store.load_all().is_empty():
		_begin_login()
	else:
		_launch_game()


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = COLOR_BG
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(side, 18)
	for side in ["margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 18)
	add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	var eyebrow := Label.new()
	eyebrow.text = "非官方 Android 客户端"
	eyebrow.add_theme_font_size_override("font_size", 13)
	eyebrow.add_theme_color_override("font_color", COLOR_ACCENT)
	content.add_child(eyebrow)

	var title := Label.new()
	title.text = "大乐斗 Ruffle"
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	content.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "自动登录 · 原生 Flash 渲染 · 不含自动化任务"
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", COLOR_MUTED)
	content.add_child(subtitle)

	var status_card := _add_card(content)
	var status_title := Label.new()
	status_title.text = "运行状态"
	status_title.add_theme_font_size_override("font_size", 16)
	status_title.add_theme_color_override("font_color", COLOR_TEXT)
	status_card.add_child(status_title)

	status_label = Label.new()
	status_label.text = "正在检查本机账号..."
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.add_theme_font_size_override("font_size", 14)
	status_label.add_theme_color_override("font_color", COLOR_MUTED)
	status_card.add_child(status_label)

	play_button = Button.new()
	play_button.text = "进入游戏"
	play_button.custom_minimum_size = Vector2(0, 58)
	play_button.add_theme_font_size_override("font_size", 20)
	play_button.add_theme_color_override("font_color", Color("#1b2230"))
	play_button.pressed.connect(_launch_game)
	_apply_primary_style(play_button)
	content.add_child(play_button)

	var account_card := _add_card(content)
	var account_title := Label.new()
	account_title.text = "本机账号"
	account_title.add_theme_font_size_override("font_size", 16)
	account_title.add_theme_color_override("font_color", COLOR_TEXT)
	account_card.add_child(account_title)

	var account_hint := Label.new()
	account_hint.text = "首次打开会自动弹出 QQ 登录页。登录成功后直接进入游戏；返回可切换账号或重新登录。"
	account_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	account_hint.add_theme_font_size_override("font_size", 13)
	account_hint.add_theme_color_override("font_color", COLOR_MUTED)
	account_card.add_child(account_hint)

	var account_row := HBoxContainer.new()
	account_row.add_theme_constant_override("separation", 8)
	account_card.add_child(account_row)

	account_option = OptionButton.new()
	account_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	account_option.item_selected.connect(_on_account_selected)
	account_row.add_child(account_option)

	delete_button = Button.new()
	delete_button.text = "移除"
	delete_button.pressed.connect(_on_delete_account)
	account_row.add_child(delete_button)

	login_button = Button.new()
	login_button.text = "QQ 网页登录 / 切换账号"
	login_button.custom_minimum_size = Vector2(0, 48)
	login_button.pressed.connect(_begin_login)
	account_card.add_child(login_button)

	var scope_card := _add_card(content)
	var scope_title := Label.new()
	scope_title.text = "开源版边界"
	scope_title.add_theme_font_size_override("font_size", 16)
	scope_title.add_theme_color_override("font_color", COLOR_TEXT)
	scope_card.add_child(scope_title)

	var scope_text := Label.new()
	scope_text.text = "本版本只负责会话登录、游戏画面与玩家主动操作。仓库不包含批量任务引擎、自动领奖、自动战斗或定时执行流程。"
	scope_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scope_text.add_theme_font_size_override("font_size", 13)
	scope_text.add_theme_color_override("font_color", COLOR_MUTED)
	scope_card.add_child(scope_text)

	var footer := Label.new()
	footer.text = "非腾讯官方项目。Cookie 仅保存在本机应用私有目录；请使用自己的账号并遵守游戏服务条款。"
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_theme_font_size_override("font_size", 12)
	footer.add_theme_color_override("font_color", COLOR_MUTED)
	content.add_child(footer)


func _add_card(parent: VBoxContainer) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_CARD
	style.border_color = COLOR_CARD_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(16)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 9)
	panel.add_child(body)
	return body


func _apply_primary_style(button: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = COLOR_ACCENT
	normal.set_corner_radius_all(15)
	normal.content_margin_left = 18
	normal.content_margin_right = 18
	normal.content_margin_top = 12
	normal.content_margin_bottom = 12
	button.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#ffd06f")
	button.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#dca33d")
	button.add_theme_stylebox_override("pressed", pressed)

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color("#6e603e")
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_color_override("font_disabled_color", Color("#c8bba5"))


func _refresh_accounts(preferred_qq := "") -> void:
	var accounts := store.load_all()
	var qqs := accounts.keys()
	qqs.sort()
	account_option.clear()

	if qqs.is_empty():
		account_option.add_item("尚未登录")
		account_option.disabled = true
		active_qq = ""
		_update_actions()
		return

	var selected_index := 0
	for index in range(qqs.size()):
		var qq: String = qqs[index]
		account_option.add_item("QQ %s" % _mask_qq(qq))
		account_option.set_item_metadata(index, qq)
		if qq == preferred_qq or (preferred_qq.is_empty() and qq == active_qq):
			selected_index = index

	account_option.select(selected_index)
	account_option.disabled = false
	active_qq = str(account_option.get_item_metadata(selected_index))
	_set_status("已找到本机账号，正在准备原生 Ruffle。", "success")
	_update_actions()


func _update_actions() -> void:
	var has_account := not active_qq.is_empty()
	if play_button != null:
		play_button.disabled = busy or not has_account
	if login_button != null:
		login_button.disabled = busy
	if delete_button != null:
		delete_button.disabled = busy or not has_account
	if account_option != null:
		account_option.disabled = busy or not has_account


func _on_account_selected(index: int) -> void:
	active_qq = str(account_option.get_item_metadata(index))
	_set_status("已切换到 QQ %s。" % _mask_qq(active_qq), "success")
	_update_actions()


func _begin_login() -> void:
	if busy:
		return
	if not shell_bridge.available:
		_set_status("网页登录只支持 Android 版本。", "error")
		return
	if not shell_bridge.open_cookie_login():
		_set_status("QQ 登录窗口打开失败。", "error")
		return

	_set_busy(true)
	_set_status("请在网页完成 QQ 登录，登录成功后会自动进入游戏。", "info")
	while true:
		await get_tree().create_timer(0.4).timeout
		var result := shell_bridge.poll_cookie_login()
		if result.is_empty():
			continue
		if result == "CANCELLED":
			_set_busy(false)
			_set_status("已关闭登录窗口，本机账号没有变化。", "warning")
			return
		if not result.begins_with("COOKIE:"):
			continue

		var saved := store.save_cookie(result.trim_prefix("COOKIE:"))
		if not bool(saved.get("ok", false)):
			_set_busy(false)
			_set_status(str(saved.get("error", "Cookie 保存失败")), "error")
			return

		var qq := str(saved.get("qq", ""))
		active_qq = qq
		_refresh_accounts(qq)
		_set_busy(false)
		_set_status("登录成功，正在打开原生 Ruffle。", "success")
		await get_tree().process_frame
		_launch_game()
		return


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
	var masked := _mask_qq(active_qq)
	if not store.remove_account(active_qq):
		_set_status("移除本机账号失败。", "error")
		return
	active_qq = ""
	_refresh_accounts()
	_set_status("已移除本机账号 %s。" % masked, "warning")


func _set_busy(value: bool) -> void:
	busy = value
	_update_actions()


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


func _mask_qq(qq: String) -> String:
	if qq.length() <= 6:
		return qq
	return "%s***%s" % [qq.substr(0, 3), qq.substr(qq.length() - 3)]

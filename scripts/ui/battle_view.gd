class_name BattleView
extends Control

## 自定义对战动画（DNF 风格）
##
## 数据来自 BattleRecord 解析出的战斗记录，本控件只负责"演"：
## 两个企鹅战士对峙、血条、浮动伤害数字、技能横幅、受击闪白、震屏、KO。
## 不依赖官方 SWF，纯 Godot 绘制，后续可替换成真实立绘。

signal battle_finished(winner_side: int)

const SIDE_P1 := 0
const SIDE_P2 := 1

const INTRO_TIME := 0.9
const RESULT_TIME := 2.0
const LOOP_PAUSE := 0.6
const STRIKE_AT := 0.42

const COLOR_INK := Color("#0a1220")
const COLOR_PANEL := Color("#0e1a2c")
const COLOR_LINE := Color("#2a4568")
const COLOR_MUTED := Color("#8da2bf")
const COLOR_TEXT := Color("#e8f1ff")
const COLOR_P1 := Color("#4f9dff")
const COLOR_P2 := Color("#ff6b7d")
const COLOR_HP_OK := Color("#6fe0b4")
const COLOR_HP_MID := Color("#ffca74")
const COLOR_HP_LOW := Color("#ff5a6a")
const COLOR_GOLD := Color("#ffd166")

const BG_PALETTES := [
	{"top": Color("#0b1626"), "bottom": Color("#16324f"), "floor": Color("#16263c"), "accent": Color("#6fe0b4")},
	{"top": Color("#1a1026"), "bottom": Color("#3a1d3c"), "floor": Color("#2a1a33"), "accent": Color("#ffca74")},
	{"top": Color("#081420"), "bottom": Color("#1b3a4f"), "floor": Color("#122633"), "accent": Color("#7fd7ff")},
	{"top": Color("#241024"), "bottom": Color("#4a2030"), "floor": Color("#331a26"), "accent": Color("#ff9ec2")},
	{"top": Color("#101a2e"), "bottom": Color("#2b3f63"), "floor": Color("#1d2a44"), "accent": Color("#ffd166")},
]

var battles: Array = []
var loop_battles := true
var playing := false
var skill_names: Dictionary = {}

var time := 0.0
var bi := 0
var battle: Dictionary = {}
var p1: Dictionary = {}
var p2: Dictionary = {}
var actions: Array = []

var phase := "idle"
var phase_time := 0.0
var ai := 0
var atime := 0.0
var adur := 0.4
var struck := false
var cur_action: Dictionary = {}

var hp1 := 1.0
var hp1_max := 1.0
var hp2 := 1.0
var hp2_max := 1.0
var ghost1 := 1.0
var ghost2 := 1.0
var ko1 := false
var ko2 := false

var shake := 0.0
var flash1 := 0.0
var flash2 := 0.0
var popups: Array = []
var banner := ""
var banner_sub := ""
var banner_side := 0
var banner_age := 10.0
var winner_side := 0

var _font: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)
	focus_mode = Control.FOCUS_ALL
	gui_input.connect(_on_gui_input)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		skip()


func set_skill_names(names: Dictionary) -> void:
	skill_names = names
	queue_redraw()


## 从玩家资料里的 `skill` 字段解析 技能ID -> 名称
static func parse_skill_catalog(blob: String) -> Dictionary:
	var names := {}
	for entry in blob.split(";", true):
		var parts := entry.split(",", true)
		if parts.size() < 2:
			continue
		var label := parts[0].strip_edges()
		var id_text := parts[1].strip_edges()
		if label == "" or not id_text.is_valid_int():
			continue
		names[int(id_text)] = label
	return names


func play(value: Array, should_loop := true) -> void:
	battles = value
	loop_battles = should_loop
	time = 0.0
	if battles.is_empty():
		playing = false
		phase = "idle"
		queue_redraw()
		return
	bi = 0
	playing = true
	_start_battle()


## 播放单场战斗（Dictionary 来自 BattleRecord.parse 的元素）
func play_battle(value: Dictionary) -> void:
	play([value], false)


func skip() -> void:
	if not playing:
		return
	if phase == "intro":
		_strike_intro()
	elif phase == "fight":
		while ai < actions.size():
			_apply_strike(actions[ai])
			ai += 1
		_end_fight()
	elif phase == "result":
		_advance_battle()


func advance(delta: float) -> void:
	if not playing:
		return
	time += delta
	phase_time += delta
	banner_age += delta
	shake = maxf(0.0, shake - delta * 70.0)
	flash1 = maxf(0.0, flash1 - delta * 4.5)
	flash2 = maxf(0.0, flash2 - delta * 4.5)
	_tick_popups(delta)

	match phase:
		"intro":
			if phase_time >= INTRO_TIME:
				_strike_intro()
		"fight":
			_tick_fight(delta)
		"result":
			_tick_ghost(delta)
			if phase_time >= RESULT_TIME + LOOP_PAUSE:
				_advance_battle()
		_:
			pass
	queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


func _start_battle() -> void:
	battle = battles[bi]
	p1 = battle.get("p1", {})
	p2 = battle.get("p2", {})
	actions = battle.get("actions", [])
	hp1_max = maxf(1.0, float(p1.get("hp", 1)))
	hp2_max = maxf(1.0, float(p2.get("hp", 1)))
	hp1 = hp1_max
	hp2 = hp2_max
	ghost1 = hp1
	ghost2 = hp2
	ko1 = false
	ko2 = false
	ai = 0
	atime = 0
	adur = 0.4
	struck = false
	cur_action = {}
	phase = "intro"
	phase_time = 0.0
	winner_side = int(battle.get("win_side", 0))
	popups.clear()
	banner = ""
	banner_sub = ""
	banner_age = 10.0
	shake = 0.0
	flash1 = 0.0
	flash2 = 0.0


func _strike_intro() -> void:
	phase = "fight"
	phase_time = 0.0
	ai = 0
	_begin_action()


func _begin_action() -> void:
	atime = 0.0
	struck = false
	cur_action = actions[ai] if ai < actions.size() else {}
	adur = _action_duration(cur_action)
	var skill_id := int(cur_action.get("skill_id", 0))
	if skill_id > 0:
		if skill_names.has(skill_id):
			banner = str(skill_names[skill_id])
			banner_sub = ""
		else:
			banner = "技能"
			banner_sub = "#%d" % skill_id
		banner_side = int(cur_action.get("side", 0))
		banner_age = 0.0


func _action_duration(action: Dictionary) -> float:
	var damage := int(action.get("damage", 0))
	var flag := int(action.get("flag", 0))
	if damage <= 0 and int(action.get("skill_id", 0)) == 0:
		return 0.34
	if flag == 81:
		return 1.05
	if flag == 32:
		return 0.82
	if int(action.get("skill_id", 0)) > 0:
		return 0.74
	return 0.6


func _tick_fight(delta: float) -> void:
	_tick_ghost(delta)
	if ai >= actions.size():
		_end_fight()
		return
	atime += delta
	if not struck and atime >= adur * STRIKE_AT:
		struck = true
		_apply_strike(cur_action)
	if atime >= adur:
		ai += 1
		if ai >= actions.size():
			_end_fight()
		else:
			_begin_action()


func _end_fight() -> void:
	phase = "result"
	phase_time = 0.0
	battle_finished.emit(winner_side if winner_side in [0, 1] else 0)


func _advance_battle() -> void:
	banner = ""
	banner_sub = ""
	if bi + 1 < battles.size():
		bi += 1
		_start_battle()
	elif loop_battles and not battles.is_empty():
		bi = 0
		_start_battle()
	else:
		playing = false
		phase = "idle"
		queue_redraw()


func _apply_strike(action: Dictionary) -> void:
	var damage := int(action.get("damage", 0))
	if damage <= 0:
		return
	var side := int(action.get("side", 0))
	var flag := int(action.get("flag", 0))
	var crit := bool(action.get("crit", false)) or flag == 81
	var target_side := SIDE_P1 if side == SIDE_P2 else SIDE_P2
	var target_pos := _fighter_center(target_side)
	if side == SIDE_P1:
		hp2 = maxf(0.0, hp2 - float(damage))
		flash2 = 1.0
		ghost2 = maxf(ghost2, hp2)
		if hp2 <= 0.0:
			ko2 = true
	else:
		hp1 = maxf(0.0, hp1 - float(damage))
		flash1 = 1.0
		ghost1 = maxf(ghost1, hp1)
		if hp1 <= 0.0:
			ko1 = true

	var r := _fighter_r()
	var fsize := 54 if crit else 40
	var color := COLOR_GOLD if crit else Color("#ffffff")
	var jitter := Vector2(randf_range(-26.0, 26.0), randf_range(-8.0, 4.0))
	# 数字堆叠：与仍存活的数字错开，避免叠成一团
	var num_pos := target_pos + Vector2(0, -r * 1.0) + jitter
	for _try in range(5):
		var clash := false
		for existing in popups:
			var e: Dictionary = existing
			if float(e.get("age", 0.0)) >= float(e.get("life", 0.0)):
				continue
			if absf(num_pos.x - float(e["pos"].x)) < 64.0 and absf(num_pos.y - float(e["pos"].y)) < 44.0:
				clash = true
				break
		if not clash:
			break
		num_pos.y -= 48.0
	popups.append({
		"pos": num_pos,
		"text": "-%d" % damage,
		"color": color,
		"fsize": fsize,
		"age": 0.0,
		"life": 0.9,
		"vy": 62.0 if crit else 48.0,
	})
	popups.append({
		"pos": target_pos + Vector2(jitter.x * 0.5, -r * 0.62),
		"text": _hit_word(flag, crit),
		"color": color,
		"fsize": 24,
		"age": -0.12,
		"life": 0.7,
		"vy": 16.0,
	})

	shake = maxf(shake, 5.0 + clampf(float(damage) / maxf(hp2_max, hp1_max) * 40.0, 0.0, 22.0))
	if flag == 81:
		shake = maxf(shake, 18.0)
	if int(action.get("skill_id", 0)) > 0:
		banner_age = minf(banner_age, 0.2)


func _hit_word(flag: int, crit: bool) -> String:
	if flag == 81:
		return "终结一击!"
	if flag == 32:
		return "暴击!"
	if crit:
		return "会心!"
	return ""


func _tick_ghost(delta: float) -> void:
	ghost1 = maxf(hp1, ghost1 - delta * maxf(30.0, hp1_max * 0.55))
	ghost2 = maxf(hp2, ghost2 - delta * maxf(30.0, hp2_max * 0.55))


func _tick_popups(delta: float) -> void:
	var alive: Array = []
	for popup in popups:
		var entry: Dictionary = popup
		entry["age"] = float(entry["age"]) + delta
		entry["pos"] = entry["pos"] + Vector2(0, -float(entry["vy"]) * delta)
		if float(entry["age"]) < float(entry["life"]):
			alive.append(entry)
	popups = alive


func skill_label(skill_id: int) -> String:
	if skill_names.has(skill_id):
		return str(skill_names[skill_id])
	return "技能 #%d" % skill_id


func seek_end() -> void:
	## 调试/预览用：直接跳到本场结束画面
	while playing and phase != "result":
		if phase == "intro":
			_strike_intro()
		elif phase == "fight":
			while ai < actions.size():
				_apply_strike(actions[ai])
				ai += 1
			_end_fight()
		else:
			break
	queue_redraw()


# ---------------------------------------------------------------- 几何

func _ground_y() -> float:
	return size.y * 0.66


func _fighter_scale() -> float:
	return clampf(size.x / 720.0, 0.8, 1.6)


func _fighter_r() -> float:
	return 148.0 * _fighter_scale()


func _fighter_ground(side: int) -> Vector2:
	var x := size.x * 0.28 if side == SIDE_P1 else size.x * 0.72
	return Vector2(x, _ground_y())


func _fighter_center(side: int) -> Vector2:
	var pos := _fighter_ground(side)
	pos.y -= _fighter_r()
	return pos


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 60.0 or h < 80.0:
		return
	var font := _font_now()

	draw_set_transform(Vector2.ZERO)
	_draw_background(w, h)

	var offset := Vector2.ZERO
	if shake > 0.2:
		offset = Vector2(randf_range(-shake, shake), randf_range(-shake, shake) * 0.6)
	draw_set_transform(offset)
	_draw_arena(w, h)
	_draw_fighter(SIDE_P1, w, h)
	_draw_fighter(SIDE_P2, w, h)
	_draw_effects(w, h, font)
	draw_set_transform(Vector2.ZERO)

	_draw_hud(w, h, font)
	_draw_intro(w, h, font)
	_draw_banner(w, h, font)
	_draw_result(w, h, font)
	_draw_hint(w, h, font)


func _draw_background(w: float, h: float) -> void:
	var palette: Dictionary = BG_PALETTES[abs(int(battle.get("bg", 0))) % BG_PALETTES.size()]
	var top: Color = palette["top"]
	var bottom: Color = palette["bottom"]
	var accent: Color = palette["accent"]
	var floor_y := _ground_y()

	var bands := 24
	for i in range(bands):
		var t := float(i) / float(bands - 1)
		var color := top.lerp(bottom, t)
		draw_rect(Rect2(0, h * float(i) / bands, w, h / bands + 1.0), color)

	# 星点（位置固定，只做呼吸闪烁）
	for i in range(34):
		var sx := fmod(float(i) * 137.7 + 41.0, w)
		var sy := 132.0 + fmod(float(i) * 89.3, floor_y * 0.52)
		var twinkle := 0.10 + 0.20 * absf(sin(float(i) * 2.3 + time * 0.6))
		draw_circle(Vector2(sx, sy), 1.0 + float(i % 3) * 0.6, Color(1, 1, 1, twinkle))

	# 贴着地平线的柔光
	_ellipse(Vector2(w * 0.5, floor_y), w * 0.72, h * 0.10, Color(accent.r, accent.g, accent.b, 0.055))
	_ellipse(Vector2(w * 0.5, floor_y), w * 0.38, h * 0.05, Color(accent.r, accent.g, accent.b, 0.06))

	# 远山剪影
	var far: Color = palette["bottom"].darkened(0.42)
	var ridge := PackedVector2Array()
	ridge.append(Vector2(0, floor_y))
	var steps := 16
	for i in range(steps + 1):
		var x := w * float(i) / float(steps)
		var ridge_h := 46.0 + 74.0 * absf(sin(float(i) * 0.9 + 1.2)) + 30.0 * sin(float(i) * 2.7)
		ridge.append(Vector2(x, floor_y - ridge_h))
	ridge.append(Vector2(w, floor_y))
	draw_colored_polygon(ridge, far)

	# 地面
	var floor: Color = palette["floor"]
	draw_rect(Rect2(0, floor_y, w, h - floor_y), floor)
	draw_line(Vector2(0, floor_y), Vector2(w, floor_y), Color(accent.r, accent.g, accent.b, 0.45), 2.0)
	# 地面透视线
	for i in range(-6, 7):
		var x := w * 0.5 + float(i) * w * 0.16
		draw_line(Vector2(x, floor_y), Vector2(w * 0.5 + float(i) * w * 0.42, h), Color(accent.r, accent.g, accent.b, 0.09), 1.5)
	# 场地中央的金色分隔线
	draw_line(Vector2(w * 0.5, floor_y + 18.0), Vector2(w * 0.5, h * 0.94), Color(accent.r, accent.g, accent.b, 0.16), 2.0)
	# 底部渐暗，收拢视线
	var vignette := [0.06, 0.12, 0.20]
	for i in range(3):
		var band_h := (h - floor_y) / 3.0
		draw_rect(Rect2(0, h - band_h * float(3 - i), w, band_h), Color(0.0, 0.0, 0.0, vignette[i] * 0.35))


func _draw_arena(w: float, h: float) -> void:
	var ground := _ground_y()
	var r := _fighter_r()
	var accent: Color = BG_PALETTES[abs(int(battle.get("bg", 0))) % BG_PALETTES.size()]["accent"]
	# 中央地面线
	draw_line(Vector2(w * 0.5, ground + r * 0.2), Vector2(w * 0.5, ground + r * 0.9), Color(accent.r, accent.g, accent.b, 0.18), 2.0)
	# 双方脚下光圈
	for side in [SIDE_P1, SIDE_P2]:
		var pos := _fighter_ground(side)
		var color := COLOR_P1 if side == SIDE_P1 else COLOR_P2
		_ellipse(pos + Vector2(0, r * 0.04), r * 1.25, r * 0.3, Color(color.r, color.g, color.b, 0.10))
		_ellipse(pos + Vector2(0, r * 0.04), r * 0.7, r * 0.16, Color(color.r, color.g, color.b, 0.08))


func _draw_fighter(side: int, w: float, h: float) -> void:
	var r := _fighter_r()
	var ground := _fighter_ground(side)
	var pos := _fighter_center(side)
	var facing := 1.0 if side == SIDE_P1 else -1.0
	var data: Dictionary = p1 if side == SIDE_P1 else p2
	var is_ko: bool = ko1 if side == SIDE_P1 else ko2
	var flash := flash1 if side == SIDE_P1 else flash2
	var breath := 1.0 + sin(time * 2.6 + side * 1.3) * 0.018

	# 入场：从两侧滑入
	var entrance := 0.0
	if phase == "intro":
		var t := _ease_out_cubic(clampf(phase_time / (INTRO_TIME * 0.7), 0.0, 1.0))
		entrance = (1.0 - t) * 300.0 * _fighter_scale()

	# 攻击冲刺 / 蓄力后仰 / 受击后退
	var lunge := 0.0
	var wound := 0.0
	var hurt := 0.0
	if phase == "fight" and not cur_action.is_empty():
		var p := clampf(atime / adur, 0.0, 1.0)
		if int(cur_action.get("side", -1)) == side:
			if p < STRIKE_AT:
				wound = -sin(p / STRIKE_AT * PI * 0.5) * 22.0
			else:
				var q := (p - STRIKE_AT) / (1.0 - STRIKE_AT)
				lunge = sin(q * PI) * 96.0
		elif p > STRIKE_AT:
			hurt = exp(-(p - STRIKE_AT) * 7.0)
	pos.x += facing * entrance + facing * (lunge + wound) - facing * hurt * 26.0

	var tint := _tint_for(data, side)
	var body_ry := r * breath
	var body_rx := r * 0.86
	if is_ko:
		body_ry = r * 0.46
		body_rx = r * 1.15
		pos.y = ground.y - r * 0.45

	# 影子
	_ellipse(Vector2(pos.x, ground.y + r * 0.02), r * 1.02, r * 0.22, Color(0, 0, 0, 0.38))

	if is_ko:
		_draw_penguin_ko(pos, body_rx, body_ry, tint, facing)
		return
	_draw_penguin(pos, body_rx, body_ry, tint, facing, flash, hurt, side)


func _tint_for(data: Dictionary, side: int) -> Color:
	var base: Color = COLOR_P1 if side == SIDE_P1 else COLOR_P2
	var outfit := int(data.get("outfit", 0))
	var variants := [Color("#2f5d8f"), Color("#3a3f7a"), Color("#20605c"), Color("#6b3f74"), Color("#7a4a2e")]
	var pick: Color = variants[outfit % variants.size()]
	return base.lerp(pick, 0.45)


func _draw_penguin(pos: Vector2, rx: float, ry: float, tint: Color, facing: float,
		flash: float, hurt: float, side: int) -> void:
	var outline := Color("#08111d")
	var white := Color("#eef4fb")
	var belly := white.darkened(0.04)

	# 脚
	var feet := Color("#f4a94e")
	_ellipse(pos + Vector2(-rx * 0.42, ry * 0.96), rx * 0.3, ry * 0.13, feet)
	_ellipse(pos + Vector2(rx * 0.42, ry * 0.96), rx * 0.3, ry * 0.13, feet)

	# 翅膀（受击时张开）
	var wing_angle := 0.35 + hurt * 0.9
	_rot_ellipse(pos + Vector2(-rx * 0.82, ry * 0.02), rx * 0.22, ry * 0.62, -wing_angle, tint.darkened(0.24))
	_rot_ellipse(pos + Vector2(rx * 0.82, ry * 0.02), rx * 0.22, ry * 0.62, wing_angle, tint.darkened(0.24))

	# 身体
	_ellipse(pos, rx * 1.04, ry * 1.02, outline)
	_ellipse(pos, rx, ry, tint)
	# 肚子
	_ellipse(pos + Vector2(0, ry * 0.16), rx * 0.66, ry * 0.72, belly)
	# 脖子围巾
	var scarf := Color("#ff8a5c") if side == SIDE_P1 else Color("#7fe3ff")
	_ellipse(pos + Vector2(0, -ry * 0.42), rx * 0.72, ry * 0.14, scarf)

	# 眼睛
	var eye_y := pos.y - ry * 0.38
	var eye_dx := rx * 0.34
	for ex in [-1.0, 1.0]:
		var eye_c := Vector2(pos.x + float(ex) * eye_dx, eye_y)
		_ellipse(eye_c, rx * 0.19, ry * 0.22, white)
		var pupil := eye_c + Vector2(facing * rx * 0.045, ry * 0.015)
		_ellipse(pupil, rx * 0.09, ry * 0.11, Color("#10151f"))
		_ellipse(pupil + Vector2(-rx * 0.025, -ry * 0.035), rx * 0.028, ry * 0.034, Color(1, 1, 1, 0.85))

	# 嘴
	var beak := PackedVector2Array([
		pos + Vector2(-rx * 0.13, -ry * 0.06),
		pos + Vector2(rx * 0.13, -ry * 0.06),
		pos + Vector2(0, ry * 0.12),
	])
	draw_colored_polygon(beak, Color("#ffb347"))

	# 受击/闪白
	var glow := maxf(flash, hurt * 0.6)
	if glow > 0.01:
		_ellipse(pos, rx * 1.02, ry * 1.0, Color(1, 1, 1, clampf(glow * 0.5, 0, 0.6)))


func _draw_penguin_ko(pos: Vector2, rx: float, ry: float, tint: Color, facing: float) -> void:
	var outline := Color("#08111d")
	_ellipse(pos, rx * 1.02, ry * 1.04, outline)
	_ellipse(pos, rx, ry, tint.darkened(0.15))
	_ellipse(pos + Vector2(0, ry * 0.1), rx * 0.62, ry * 0.6, Color("#dfe8f2"))
	# 晕眩眼（X）
	var eye_y := pos.y - ry * 0.3
	for ex in [-1.0, 1.0]:
		var c := Vector2(pos.x + float(ex) * rx * 0.3, eye_y)
		var d := rx * 0.1
		draw_line(c + Vector2(-d, -d), c + Vector2(d, d), Color("#10151f"), 2.5)
		draw_line(c + Vector2(-d, d), c + Vector2(d, -d), Color("#10151f"), 2.5)
	# 头顶小星星
	for i in range(3):
		var angle := time * 2.2 + TAU * i / 3.0
		var star := pos + Vector2(cos(angle) * rx * 0.55, -ry * 1.15 + sin(angle) * ry * 0.18)
		_ellipse(star, rx * 0.06, rx * 0.06, Color(1, 0.86, 0.4, 0.9))


func _draw_effects(w: float, h: float, font: Font) -> void:
	# 攻击轨迹
	if phase == "fight" and not cur_action.is_empty() and int(cur_action.get("damage", 0)) > 0:
		var p := clampf(atime / adur, 0.0, 1.0)
		if p > STRIKE_AT - 0.04 and p < 1.0:
			var side := int(cur_action.get("side", 0))
			var skill_id := int(cur_action.get("skill_id", 0))
			var flag := int(cur_action.get("flag", 0))
			var target := _fighter_center(SIDE_P1 if side == SIDE_P2 else SIDE_P2)
			var k := clampf((p - STRIKE_AT) / 0.25, 0.0, 1.0)
			var fade := 1.0 - k
			var atk_color := COLOR_P1 if side == SIDE_P1 else COLOR_P2
			var r := _fighter_r()
			if skill_id > 0:
				# 技能：扩散光环 + 放射线
				draw_arc(target, r * (0.5 + k * 1.6), 0, TAU, 48, Color(atk_color.r, atk_color.g, atk_color.b, fade * 0.8), 5.0)
				draw_arc(target, r * (0.3 + k * 2.0), 0, TAU, 40, Color(1, 1, 1, fade * 0.5), 2.0)
				var ray_color := atk_color.lightened(0.35)
				for i in range(10):
					var angle := TAU * i / 10.0 + time
					var inner := target + Vector2(cos(angle), sin(angle)) * r * (0.4 + k * 0.8)
					var outer := target + Vector2(cos(angle), sin(angle)) * r * (0.8 + k * 1.5)
					draw_line(inner, outer, Color(ray_color.r, ray_color.g, ray_color.b, fade * 0.9), 3.0)
			else:
				# 普攻：三道爪痕
				for i in range(3):
					var y_off := (float(i) - 1.0) * r * 0.34
					var start := target + Vector2(-r * 0.6, y_off - r * 0.2)
					var end := target + Vector2(r * 0.6, y_off + r * 0.3)
					draw_line(start, end, Color(1, 1, 1, fade * 0.75), 4.0 - i)
			# 命中冲击环
			draw_arc(target, r * (0.35 + k * 1.15), 0, TAU, 40,
				Color(1, 1, 1, fade * 0.5), 4.0)
			if k < 0.5:
				var burst := r * 0.55 * (1.0 - k * 1.6)
				_ellipse(target, maxf(burst, 1.0), maxf(burst, 1.0), Color(1, 0.97, 0.86, (0.5 - k) * 0.45))
			if flag == 81:
				draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, fade * 0.10))

	# 浮动伤害数字
	for popup in popups:
		var entry: Dictionary = popup
		if float(entry["age"]) < 0.0:
			continue
		var text: String = entry["text"]
		if text == "":
			continue
		var age := float(entry["age"])
		var life := float(entry["life"])
		var alpha := clampf((life - age) / 0.3, 0.0, 1.0)
		var scale_in := 1.0 + maxf(0.0, 0.12 - age) * 4.0
		var fsize := int(float(entry["fsize"]) * scale_in)
		var pos: Vector2 = entry["pos"]
		var color: Color = entry["color"]
		color.a = alpha
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		draw_string_outline(font, pos - Vector2(width * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 6, Color(0.02, 0.04, 0.07, alpha * 0.9))
		draw_string(font, pos - Vector2(width * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, color)


func _draw_hud(w: float, h: float, font: Font) -> void:
	# 顶部渐变底
	draw_rect(Rect2(0, 0, w, 118), Color(0, 0, 0, 0.30))
	draw_line(Vector2(0, 118), Vector2(w, 118), Color(1, 1, 1, 0.06), 1.0)

	var margin := 20.0
	var bar_w := w * 0.33
	var bar_h := 20.0
	var top := 50.0
	_draw_hp_panel(margin, top, bar_w, bar_h, font, p1, hp1, ghost1, hp1_max, false)
	_draw_hp_panel(w - margin - bar_w, top, bar_w, bar_h, font, p2, hp2, ghost2, hp2_max, true)

	# 中间：场次 / 类型
	var total := battles.size()
	if total > 0:
		var center_text := "第 %d / %d 场" % [bi + 1, total]
		draw_string(font, Vector2(w * 0.5 - 100, 38), center_text, HORIZONTAL_ALIGNMENT_CENTER, 200, 14, COLOR_MUTED)
		var type_tag := _type_label(int(battle.get("type", 0)))
		if type_tag != "":
			draw_string(font, Vector2(w * 0.5 - 100, 60), type_tag, HORIZONTAL_ALIGNMENT_CENTER, 200, 13, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.85))


func _draw_hp_panel(x: float, y: float, w: float, h: float, font: Font,
		data: Dictionary, hp: float, ghost: float, hp_max: float, mirror: bool) -> void:
	var display_name := str(data.get("name", ""))
	var level := int(data.get("level", 0))
	var label := "%s  Lv.%d" % [display_name, level]
	if mirror:
		var nw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_string(font, Vector2(x + w - nw, y - 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, COLOR_TEXT)
	else:
		draw_string(font, Vector2(x, y - 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, COLOR_TEXT)

	# 底槽
	var bg := Rect2(x, y, w, h)
	draw_rect(bg, Color(0.03, 0.06, 0.10, 0.9))
	# 残影
	var gh := w * clampf(ghost / maxf(hp_max, 1.0), 0.0, 1.0)
	var gx := x + (w - gh if mirror else 0.0)
	draw_rect(Rect2(gx, y, gh, h), Color(0.85, 0.5, 0.5, 0.45))
	# 当前血量
	var fw := w * clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)
	var ratio := hp / maxf(hp_max, 1.0)
	var color := COLOR_HP_OK
	if ratio <= 0.25:
		color = COLOR_HP_LOW
	elif ratio <= 0.5:
		color = COLOR_HP_MID
	var fx := x + (w - fw if mirror else 0.0)
	var fill := Rect2(fx, y, fw, h)
	draw_rect(fill, color)
	draw_rect(fill, Color(1, 1, 1, 0.25), false, 1.0)
	draw_rect(bg, COLOR_LINE, false, 1.5)
	# 数值
	var val := "%d / %d" % [maxi(0, int(hp)), int(hp_max)]
	var vw := font.get_string_size(val, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	draw_string(font, Vector2(x + (w - vw - 6 if mirror else 6), y + h + 13), val,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COLOR_MUTED)


func _type_label(type_id: int) -> String:
	match type_id:
		55:
			return "迷阵"
		0:
			return ""
		_:
			return "类型 %d" % type_id


func _draw_intro(w: float, h: float, font: Font) -> void:
	if phase != "intro":
		return
	var t := clampf((phase_time - INTRO_TIME * 0.42) / (INTRO_TIME * 0.3), 0.0, 1.0)
	if t <= 0.0:
		return
	var alpha := t
	var pop := 0.85 + (1.0 - _ease_out_cubic(t)) * 0.9
	var fsize := int(72 * pop)
	var text := "VS"
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var pos := Vector2(w * 0.5 - tw * 0.5, h * 0.5)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 12, Color(0.02, 0.02, 0.06, alpha))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, alpha))


func _draw_banner(w: float, h: float, font: Font) -> void:
	if banner == "" or banner_age > 1.1:
		return
	var fade := clampf(1.0 - absf(banner_age - 0.3) / 0.8, 0.0, 1.0)
	if fade <= 0.0:
		return
	var slide := _ease_out_cubic(clampf(banner_age / 0.18, 0.0, 1.0))
	var y := h * 0.26 + (1.0 - slide) * 34.0
	var fsize := 40
	var tw := font.get_string_size(banner, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var pos := Vector2(w * 0.5 - tw * 0.5, y)
	var tint := COLOR_P1 if banner_side == SIDE_P1 else COLOR_P2
	var bright := tint.lightened(0.55)
	draw_string_outline(font, pos, banner, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 8, Color(0.02, 0.02, 0.05, fade * 0.9))
	draw_string(font, pos, banner, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(bright.r, bright.g, bright.b, fade))
	if banner_sub != "":
		var sw := font.get_string_size(banner_sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string(font, Vector2(w * 0.5 - sw * 0.5, y + 26), banner_sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.8, 0.87, 1, fade * 0.9))


func _draw_result(w: float, h: float, font: Font) -> void:
	if phase != "result":
		return
	var shown := _ease_out_cubic(clampf(phase_time / 0.35, 0.0, 1.0))
	draw_rect(Rect2(0, 0, w, h), Color(0.01, 0.02, 0.04, 0.55 * shown))
	var winner: Dictionary = p2 if winner_side == SIDE_P2 else p1
	var winner_name := str(winner.get("name", ""))
	var head := "KO!" if (ko1 or ko2) else "战斗胜利"
	var head_y := h * 0.46
	var fsize := 64
	var tw := font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	draw_string_outline(font, Vector2(w * 0.5 - tw * 0.5, head_y), head, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 10, Color(0, 0, 0, shown))
	draw_string(font, Vector2(w * 0.5 - tw * 0.5, head_y), head, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, shown))
	var sub := "%s 获胜" % winner_name
	var sw := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	draw_string(font, Vector2(w * 0.5 - sw * 0.5, head_y + 46), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(0.9, 0.95, 1, shown))

	var score: Array = battle.get("win_score", [])
	if score.size() >= 2:
		var score_text := "回合比分 %d : %d" % [int(score[0]), int(score[1])]
		var scw := font.get_string_size(score_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(font, Vector2(w * 0.5 - scw * 0.5, head_y + 78), score_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.7, 0.8, 0.95, shown))


func _draw_hint(w: float, h: float, font: Font) -> void:
	if not playing or phase == "result" or phase == "idle":
		return
	var text := "点击跳过"
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(font, Vector2(w - tw - 18, h - 18), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.28))


# ---------------------------------------------------------------- 绘图小工具

func _font_now() -> Font:
	if _font == null:
		var theme_font := get_theme_default_font()
		_font = theme_font if theme_font != null else ThemeDB.fallback_font
	return _font


func _ease_out_cubic(t: float) -> float:
	return 1.0 - pow(1.0 - t, 3.0)


func _ellipse(center: Vector2, rx: float, ry: float, color: Color, segments := 28) -> void:
	var points := PackedVector2Array()
	for i in range(segments):
		var angle := TAU * float(i) / float(segments)
		points.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	draw_colored_polygon(points, color)


func _rot_ellipse(center: Vector2, rx: float, ry: float, angle: float, color: Color, segments := 24) -> void:
	var points := PackedVector2Array()
	var ca := cos(angle)
	var sa := sin(angle)
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		var x := cos(a) * rx
		var y := sin(a) * ry
		points.append(center + Vector2(x * ca - y * sa, x * sa + y * ca))
	draw_colored_polygon(points, color)

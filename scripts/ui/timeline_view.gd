class_name TimelineView
extends Control

## 任务时间线
##
## 以 00:00–24:00 为横轴，把当天每次任务运行画成一根色条：
## 绿色表示成功、红色表示失败、金色表示有异常但走完流程

const COLOR_TRACK := Color("#0a1422")
const COLOR_TRACK_LINE := Color("#223a5c")
const COLOR_TICK := Color("#3a5578")
const COLOR_MUTED := Color("#8da2bf")
const COLOR_SUCCESS := Color("#6fe0b4")
const COLOR_ERROR := Color("#ff8089")
const COLOR_WARNING := Color("#ffca74")
const COLOR_INK := Color("#101820")

const LANE_COUNT := 4
const TOP_PADDING := 22.0
const AXIS_BOTTOM := 22.0
const SIDE_PADDING := 10.0

var runs: Array = []

var _success_style: StyleBoxFlat
var _error_style: StyleBoxFlat
var _warning_style: StyleBoxFlat


func _ready() -> void:
	custom_minimum_size = Vector2(0, 146)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_success_style = _bar_style(COLOR_SUCCESS)
	_error_style = _bar_style(COLOR_ERROR)
	_warning_style = _bar_style(COLOR_WARNING)


func _bar_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	return style


func set_runs(value: Array) -> void:
	runs = value
	queue_redraw()


func _draw() -> void:
	var width := size.x
	var height := size.y
	if width < 80.0 or height < 70.0:
		return

	var font := ThemeDB.fallback_font
	var font_size := 11
	var left := SIDE_PADDING
	var right := width - SIDE_PADDING
	var track_width := maxf(1.0, right - left)
	var axis_y := height - AXIS_BOTTOM

	# 轨道背景
	var track_rect := Rect2(left, axis_y - 1.0, track_width, 2.0)
	draw_rect(track_rect, COLOR_TRACK_LINE)

	# 刻度：00:00 / 06:00 / 12:00 / 18:00 / 24:00
	for hour in [0, 6, 12, 18, 24]:
		var x := left + track_width * (float(hour) / 24.0)
		draw_line(Vector2(x, axis_y - 5.0), Vector2(x, axis_y + 5.0), COLOR_TICK, 1.0)
		var label := "%02d:00" % hour
		var text_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size - 1).x
		var label_x := clampf(x - text_width * 0.5, left, right - text_width)
		draw_string(
			font,
			Vector2(label_x, height - 5.0),
			label,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			font_size - 1,
			COLOR_MUTED
		)

	draw_legend(font, font_size, left, 12.0)

	if runs.is_empty():
		var hint := "今天还没有任务记录"
		var hint_width := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(
			font,
			Vector2((width - hint_width) * 0.5, (TOP_PADDING + axis_y) * 0.5),
			hint,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			font_size,
			COLOR_MUTED
		)
		return

	var lane_top := TOP_PADDING
	var lane_bottom := axis_y - 8.0
	var lane_height := maxf(8.0, (lane_bottom - lane_top) / float(LANE_COUNT))
	var bar_height := minf(15.0, lane_height - 2.0)
	var lane_ends: Array = []
	for _i in range(LANE_COUNT):
		lane_ends.append(-100000.0)

	for run in runs:
		var start := clampi(int(run.get("start", run.get("seconds", 0))), 0, 86399)
		var end := clampi(int(run.get("end", start + 1)), start + 1, 86400)
		var x0 := left + track_width * (float(start) / 86400.0)
		var x1 := left + track_width * (float(end) / 86400.0)
		var bar_width := maxf(4.0, x1 - x0)

		var lane := _pick_lane(lane_ends, x0)
		lane_ends[lane] = x1
		var bar_y := lane_top + lane * lane_height + (lane_height - bar_height) * 0.5
		var rect := Rect2(x0, bar_y, bar_width, bar_height)

		var style := _success_style
		if not bool(run.get("ok", true)):
			style = _error_style
		elif str(run.get("level", "")) == "warning":
			style = _warning_style
		draw_style_box(style, rect)

		if bar_width >= 44.0:
			var task := str(run.get("task", ""))
			if task.length() > 10:
				task = task.substr(0, 10)
			draw_string(
				font,
				Vector2(x0 + 5.0, bar_y + bar_height - 3.0),
				task,
				HORIZONTAL_ALIGNMENT_LEFT,
				bar_width - 8.0,
				font_size - 1,
				COLOR_INK
			)


func _pick_lane(lane_ends: Array, x0: float) -> int:
	var fallback := 0
	var fallback_end := INF
	for index in range(lane_ends.size()):
		var end := float(lane_ends[index])
		if end <= x0:
			return index
		if end < fallback_end:
			fallback_end = end
			fallback = index
	return fallback


func draw_legend(font: Font, font_size: int, x: float, baseline: float) -> void:
	var items := [
		{"color": COLOR_SUCCESS, "text": "成功"},
		{"color": COLOR_ERROR, "text": "失败"},
	]
	var cursor := x
	for item in items:
		draw_rect(Rect2(cursor, baseline - 7.0, 7.0, 7.0), item.color)
		cursor += 11.0
		draw_string(
			font,
			Vector2(cursor, baseline),
			str(item.text),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			font_size - 1,
			COLOR_MUTED
		)
		cursor += font.get_string_size(str(item.text), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size - 1).x + 14.0

	var count_text := "共 %d 次" % runs.size()
	var count_width := font.get_string_size(count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size - 1).x
	draw_string(
		font,
		Vector2(size.x - SIDE_PADDING - count_width, baseline),
		count_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size - 1,
		COLOR_MUTED
	)

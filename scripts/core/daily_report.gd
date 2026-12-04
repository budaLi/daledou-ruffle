class_name DailyReport
extends RefCounted

## 每日收益日报
##
## 数据来源有两处：
## 1. Godot 与 Rust 共用数据目录，原生日志位于 `user://logs/<qq>/<日期>.log`
## 2. 应用在每次原生任务结束后追加运行记录到 `user://reports/<qq>/<日期>.jsonl`
##
## 日志行格式为 `HH:MM:SS | 任务名称：结果`，这里负责解析、提取收益并按任务汇总

const LOG_ROOT := "user://logs"
const REPORT_ROOT := "user://reports"

## 命中这些词的消息不算收益（例如「已领取」「没有奖励」）
const NEGATIVE_KEYWORDS := [
	"失败", "没有", "上限", "已领取", "不足", "无法", "未找到", "维护",
	"已结束", "冷却", "不能", "不存在", "未获得", "未开启", "尚未", "已满",
]

## 异常关键词，用于「异常记录」区域
const ISSUE_KEYWORDS := [
	"失败", "错误", "异常", "超时", "失效", "维护", "不足", "无法", "未找到相关",
]

## 收益分类规则，按顺序匹配，先命中先归类
const GAIN_RULES := [
	{"category": "经验", "keywords": ["经验", "阅历", "修为"]},
	{"category": "银两", "keywords": ["银两", "斗币", "金币"]},
	{"category": "点券", "keywords": ["点券", "Q币", "Q点"]},
	{"category": "活力", "keywords": ["活力", "体力"]},
	{"category": "道具", "keywords": [
		"获得", "领取", "得到", "奖励", "礼包", "宝箱", "福袋", "碎片",
		"魂珠", "符石", "宝石", "药", "丹", "卡", "券",
	]},
]


static func today_string() -> String:
	return Time.get_date_string_from_system()


static func shift_date(date: String, days: int) -> String:
	var parts := date.split("-")
	if parts.size() != 3:
		return today_string()
	var stamp := Time.get_unix_time_from_datetime_dict({
		"year": int(parts[0]),
		"month": int(parts[1]),
		"day": int(parts[2]),
		"hour": 12,
		"minute": 0,
		"second": 0,
	})
	var shifted := Time.get_datetime_dict_from_unix_time(int(stamp) + days * 86400)
	return "%04d-%02d-%02d" % [shifted.year, shifted.month, shifted.day]


static func format_duration(elapsed_ms: int) -> String:
	if elapsed_ms <= 0:
		return "0 秒"
	var total_seconds := int(round(elapsed_ms / 1000.0))
	if total_seconds < 60:
		return "%d 秒" % total_seconds
	var minutes := total_seconds / 60
	var seconds := total_seconds % 60
	if minutes < 60:
		return "%d 分 %d 秒" % [minutes, seconds]
	return "%d 小时 %d 分" % [minutes / 60, minutes % 60]


static func seconds_of_day(time_text: String) -> int:
	var parts := time_text.split(":")
	if parts.size() < 2:
		return 0
	var hour := int(parts[0])
	var minute := int(parts[1])
	var second := int(parts[2]) if parts.size() > 2 else 0
	if hour < 0 or hour > 23 or minute < 0 or minute > 59:
		return 0
	return hour * 3600 + minute * 60 + second


static func parse_log_line(line: String) -> Dictionary:
	var trimmed := line.strip_edges()
	if trimmed.is_empty():
		return {}
	var parts := trimmed.split(" | ", false, 1)
	if parts.size() < 2:
		return {}
	var time_text := parts[0].strip_edges()
	var rest := parts[1]
	var split_at := rest.find("：")
	if split_at < 0:
		return {}
	return {
		"time": time_text,
		"seconds": seconds_of_day(time_text),
		"task": rest.substr(0, split_at).strip_edges(),
		"message": rest.substr(split_at + 1).strip_edges(),
	}


static func parse_log_text(text: String) -> Array:
	var entries: Array = []
	for line in text.split("\n", false):
		var entry := parse_log_line(line)
		if not entry.is_empty():
			entries.append(entry)
	return entries


static func read_log(qq: String, date: String) -> Array:
	var path := "%s/%s/%s.log" % [LOG_ROOT, qq, date]
	if not FileAccess.file_exists(path):
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var text := file.get_as_text()
	file.close()
	return parse_log_text(text)


static func load_runs(qq: String, date: String) -> Array:
	var path := "%s/%s/%s.jsonl" % [REPORT_ROOT, qq, date]
	if not FileAccess.file_exists(path):
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var runs: Array = []
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(line)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var time_text := str(parsed.get("time", ""))
		var entry := {
			"time": time_text,
			"seconds": seconds_of_day(time_text),
			"start": seconds_of_day(time_text),
			"task": str(parsed.get("task", parsed.get("task_id", "任务"))),
			"task_id": str(parsed.get("task_id", "")),
			"elapsed_ms": int(parsed.get("elapsed_ms", 0)),
			"ok": bool(parsed.get("ok", true)),
			"message": str(parsed.get("message", "")),
		}
		entry["end"] = entry.start + maxi(1, int(entry.elapsed_ms / 1000))
		runs.append(entry)
	file.close()
	runs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.start) < int(b.start))
	return runs


static func record_run(
	qq: String,
	task_id: String,
	task_name: String,
	elapsed_ms: int,
	ok: bool,
	message := ""
) -> void:
	if qq.strip_edges().is_empty():
		return
	var dir := "%s/%s" % [REPORT_ROOT, qq]
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/%s.jsonl" % [dir, today_string()]
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line(JSON.stringify({
		"date": today_string(),
		"time": Time.get_time_string_from_system(),
		"task_id": task_id,
		"task": task_name,
		"elapsed_ms": maxi(0, elapsed_ms),
		"ok": ok,
		"message": message,
	}))
	file.close()


static func is_negative(message: String) -> bool:
	for word in NEGATIVE_KEYWORDS:
		if message.contains(word):
			return true
	return false


static func is_gain(message: String) -> bool:
	if is_negative(message):
		return false
	for rule in GAIN_RULES:
		for keyword in rule.keywords:
			if message.contains(keyword):
				return true
	return false


static func category_of(message: String) -> String:
	for rule in GAIN_RULES:
		for keyword in rule.keywords:
			if message.contains(keyword):
				return str(rule.category)
	return "其他"


static func is_issue(message: String) -> bool:
	for word in ISSUE_KEYWORDS:
		if message.contains(word):
			return true
	return false


## 由日志推导任务时间线，用于没有运行记录的旧日期
static func _timeline_from_entries(entries: Array) -> Array:
	var order: Array = []
	var groups := {}
	for entry in entries:
		var task := str(entry.get("task", ""))
		if task.is_empty() or task == "汇总" or task == "系统":
			continue
		if not groups.has(task):
			groups[task] = {
				"task": task,
				"start": int(entry.get("seconds", 0)),
				"end": int(entry.get("seconds", 0)),
				"ok": true,
				"elapsed_ms": 0,
				"message": "",
			}
			order.append(task)
		var group: Dictionary = groups[task]
		group.end = maxi(int(group.end), int(entry.get("seconds", 0)))
		if is_issue(str(entry.get("message", ""))):
			group.ok = false
	for task in order:
		var group: Dictionary = groups[task]
		group.elapsed_ms = maxi(1000, (int(group.end) - int(group.start)) * 1000)
		group["time"] = _format_seconds(int(group.start))
		group["derived"] = true
	order.sort_custom(func(a: String, b: String) -> bool:
		return int(groups[a].start) < int(groups[b].start)
	)
	var rows: Array = []
	for task in order:
		rows.append(groups[task])
	return rows


static func _format_seconds(seconds: int) -> String:
	return "%02d:%02d:%02d" % [seconds / 3600, (seconds / 60) % 60, seconds % 60]


## 生成时间线条目：优先使用运行记录，没有记录时退回日志推导
static func timeline_rows(entries: Array, runs: Array) -> Array:
	if not runs.is_empty():
		return runs
	return _timeline_from_entries(entries)


static func load_day(qq: String, date: String) -> Dictionary:
	var entries := read_log(qq, date)
	var runs := load_runs(qq, date)
	var gains: Array = []
	var issues: Array = []
	var task_names: Array = []
	var task_stats := {}
	var categories := {}

	for entry in entries:
		var task := str(entry.get("task", ""))
		var message := str(entry.get("message", ""))
		if not task.is_empty() and not task_stats.has(task):
			task_stats[task] = {"task": task, "entries": 0, "gains": 0}
			task_names.append(task)
		if task_stats.has(task):
			task_stats[task].entries += 1

		if is_gain(message):
			var enriched: Dictionary = entry.duplicate()
			enriched["category"] = category_of(message)
			gains.append(enriched)
			if task_stats.has(task):
				task_stats[task].gains += 1
			var category := str(enriched.category)
			categories[category] = int(categories.get(category, 0)) + 1
		if is_issue(message):
			issues.append(entry)

	var task_rows: Array = []
	for task in task_names:
		if task == "汇总" or task == "系统":
			continue
		task_rows.append(task_stats[task])

	var total_ms := 0
	var failed_runs := 0
	for run in runs:
		total_ms += int(run.get("elapsed_ms", 0))
		if not bool(run.get("ok", true)):
			failed_runs += 1

	return {
		"qq": qq,
		"date": date,
		"entries": entries,
		"runs": runs,
		"gains": gains,
		"issues": issues,
		"task_rows": task_rows,
		"categories": categories,
		"timeline": timeline_rows(entries, runs),
		"entry_count": entries.size(),
		"gain_count": gains.size(),
		"task_count": task_rows.size(),
		"run_count": runs.size(),
		"failed_runs": failed_runs,
		"duration_ms": total_ms,
	}

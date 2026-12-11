class_name DailyReport
extends RefCounted

## 每日收益日报
##
## 数据来源有两处：
## 1. Godot 与 Rust 共用数据目录，原生日志位于 `user://logs/<qq>/<日期>.log`
## 2. 应用在每次原生任务结束后追加运行记录到 `user://reports/<qq>/<日期>.jsonl`
##
## 日志行格式为 `HH:MM:SS | 任务名称：结果`。
## 收益按结构化写法提取（物品*数量、N 点经验/积分），再按名称累加，
## 避免把整段战报当成一条「收益」，也避免把「未找到相关内容」这类轮询结果当成异常。

const MaterialCatalogScript = preload("res://scripts/core/material_catalog.gd")
const MaterialStockScript = preload("res://scripts/core/material_stock.gd")

const LOG_ROOT := "user://logs"
const REPORT_ROOT := "user://reports"

## 「物品名*数量」，名称向右扫描到分隔符为止，前缀随后清洗
const ITEM_REGEX := "([^\\s，,。；;！!、：:／/「」【】\\[\\]（）()*]{1,16})\\*(\\d+)"
## 「38 点经验值」这类纯数值写法（只在有收益语境的句子里生效）
const STAT_REGEX := "(\\d+)\\s*点\\s*(经验值|元婴经验|经验|贡献度|帮贡|门贡|亲密度|威望|声望|活力|体力|阅历|修为|积分|斗豆)"

## 收益语境，纯数值统计必须先命中其中之一
const GAIN_CONTEXT := ["获得", "奖励", "领取", "得到", "赢取", "战利品"]

## 名称前缀，按长度从长到短反复剥离
const ITEM_PREFIXES := [
	"恭喜您成功领取了", "恭喜你成功领取了", "恭喜您获得了", "恭喜你获得了",
	"恭喜您领取了", "恭喜你领取了", "恭喜您获得", "恭喜你获得",
	"恭喜获得", "恭喜领取", "领取成功！获得", "领取成功,获得", "领取成功",
	"偶遇宝藏获得了", "宝藏获得了", "奇遇宝藏获得了",
	"你获得了", "您获得了", "获得了", "获得道具", "获得奖励", "额外获得",
	"获得", "截得了", "领取了", "领取", "得到了", "得到", "消耗了", "消耗",
	"花费了", "花费", "购买了", "购买", "道具", "奖励", "了",
]

## 这些名字是数值而不是物品，单独统计
const STAT_NAMES := [
	"经验", "经验值", "元婴经验", "斗豆", "斗币", "钻石", "点券",
	"贡献度", "帮贡", "门贡", "威望", "声望", "活力", "体力",
	"阅历", "修为", "亲密度",
]

## 这些消息属于正常流程 / 轮询结果，不进入异常列表
const ISSUE_IGNORE := [
	"未找到相关内容", "符合条件侠士数量不足", "满足要求的佣兵数量不足",
	"耐久不足", "尚未结拜", "战败", "挑战失败", "战斗失败", "惜败", "憾负", "未能抢占",
	"已领取", "上限", "冷却", "已结束", "未开启", "已满",
	"没有可领取", "无需",
]

## 真正的异常关键词
const ISSUE_KEYWORDS := [
	"失败", "异常", "错误", "超时", "失效", "维护",
	"无响应", "断开", "无法连接", "请求失败", "为空",
]

static var _item_re: RegEx
static var _stat_re: RegEx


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


# ------------------------------------------------------------------ 收益提取

static func _item_regex() -> RegEx:
	if _item_re == null:
		_item_re = RegEx.new()
		_item_re.compile(ITEM_REGEX)
	return _item_re


static func _stat_regex() -> RegEx:
	if _stat_re == null:
		_stat_re = RegEx.new()
		_stat_re.compile(STAT_REGEX)
	return _stat_re


static func clean_item_name(raw: String) -> String:
	var cleaned := raw.strip_edges()
	# 任意主语 + 「获得了」都剥掉（偶遇宝藏获得了投掷武器符文石…）
	var obtain_at := cleaned.rfind("获得")
	if obtain_at > 0 and obtain_at <= 6:
		cleaned = cleaned.substr(obtain_at + 2)
		if cleaned.begins_with("了"):
			cleaned = cleaned.substr(1)
	for _pass in range(6):
		var changed := false
		for prefix in ITEM_PREFIXES:
			if cleaned.begins_with(prefix) and cleaned.length() > prefix.length():
				cleaned = cleaned.substr(prefix.length())
				changed = true
		while not cleaned.is_empty():
			var head := cleaned.substr(0, 1)
			if head in ["：", ":", "，", ",", "。", ".", "、", "！", "!", " ", "　", "和", "及", "与"]:
				cleaned = cleaned.substr(1)
				changed = true
			else:
				break
		if not changed:
			break
	# 「大力丸(赠)」这类后缀只保留本体
	for suffix in ["(赠)", "（赠）", "(绑)", "（绑）"]:
		if cleaned.ends_with(suffix):
			cleaned = cleaned.substr(0, cleaned.length() - suffix.length())
	return cleaned.strip_edges()


static func is_stat_name(name: String) -> bool:
	if name in STAT_NAMES:
		return true
	# 以这些词结尾才是数值；「微型浓缩经验药剂」「经验木简」仍是物品
	return name.ends_with("经验") or name.ends_with("经验值") or name.ends_with("积分") or name.ends_with("贡献度")


static func _has_gain_context(message: String) -> bool:
	for word in GAIN_CONTEXT:
		if message.contains(word):
			return true
	return false


## 从一条日志正文中提取收益：
##   items  {物品名: 数量}
##   stats  {数值名: 数量}（经验、积分、帮贡……）
##   costs  {物品名: 数量}（消耗类，例如报名消耗玄铁令）
static func extract_gains(message: String) -> Dictionary:
	var items := {}
	var stats := {}
	var costs := {}
	if message.is_empty():
		return {"items": items, "stats": stats, "costs": costs}

	var is_cost := message.contains("消耗") and not _has_gain_context(message)

	for match in _item_regex().search_all(message):
		var name := clean_item_name(match.get_string(1))
		var amount := int(match.get_string(2))
		if name.is_empty() or amount <= 0:
			continue
		if name.is_valid_int():
			continue
		if is_stat_name(name):
			stats[name] = int(stats.get(name, 0)) + amount
		elif is_cost:
			costs[name] = int(costs.get(name, 0)) + amount
		else:
			items[name] = int(items.get(name, 0)) + amount

	if _has_gain_context(message):
		for match in _stat_regex().search_all(message):
			var amount := int(match.get_string(1))
			if amount <= 0:
				continue
			var unit := match.get_string(2)
			if unit == "经验值":
				unit = "经验"
			stats[unit] = int(stats.get(unit, 0)) + amount

	return {"items": items, "stats": stats, "costs": costs}


## 是否属于真正的异常（正常战败、条件不足、轮询未命中都不算）
static func is_issue(message: String) -> bool:
	for word in ISSUE_IGNORE:
		if message.contains(word):
			return false
	for word in ISSUE_KEYWORDS:
		if message.contains(word):
			return true
	return false


# ------------------------------------------------------------------ 材料对照

## 把今日获得的物品按材料目录分组，返回每个系统的已获得 / 未获得清单
static func material_progress(item_counts: Dictionary) -> Array:
	var groups: Array = []
	for group in MaterialCatalogScript.GROUPS:
		var gained: Array = []
		var missing: Array = []
		for section in group.get("sections", []):
			for item in section.get("items", []):
				var catalog_name := MaterialCatalogScript.item_name(item)
				if catalog_name.is_empty():
					continue
				var amount := gain_amount(catalog_name, item_counts)
				if amount > 0:
					gained.append({
						"name": catalog_name,
						"note": MaterialCatalogScript.item_note(item),
						"amount": amount,
					})
				else:
					missing.append(catalog_name)
		if gained.is_empty() and missing.is_empty():
			continue
		groups.append({
			"name": str(group.get("name", "")),
			"gained": gained,
			"missing": missing,
			"total": gained.size() + missing.size(),
		})
	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_size := (a["gained"] as Array).size()
		var b_size := (b["gained"] as Array).size()
		if a_size == b_size:
			return str(a["name"]) < str(b["name"])
		return a_size > b_size
	)
	return groups


## 目录物品名在今日收益里对应的数量（处理别名 / 顿号 / 分级 / 符文石写法）
static func gain_amount(catalog_name: String, item_counts: Dictionary) -> int:
	var total := 0
	for name in MaterialStockScript.resolve_bag_names(catalog_name, item_counts):
		total += int(item_counts.get(name, 0))
	return total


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


static func _push_issue(map: Dictionary, order: Array, task: String, message: String, time_text: String) -> void:
	var key := task + "|" + message
	if map.has(key):
		map[key].count += 1
		return
	map[key] = {"task": task, "message": message, "time": time_text, "count": 1}
	order.append(key)


static func _sorted_counts(counts: Dictionary) -> Array:
	var rows: Array = []
	for name in counts.keys():
		rows.append({"name": str(name), "count": int(counts[name])})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["count"]) == int(b["count"]):
			return str(a["name"]) < str(b["name"])
		return int(a["count"]) > int(b["count"])
	)
	return rows


static func load_day(qq: String, date: String) -> Dictionary:
	var entries := read_log(qq, date)
	var runs := load_runs(qq, date)
	var item_counts := {}
	var stat_counts := {}
	var cost_counts := {}
	var task_names: Array = []
	var task_stats := {}
	var issue_map := {}
	var issue_order: Array = []

	for entry in entries:
		var task := str(entry.get("task", ""))
		var message := str(entry.get("message", ""))
		if not task.is_empty() and not task_stats.has(task):
			task_stats[task] = {"task": task, "entries": 0, "item_map": {}, "stat_count": 0}
			task_names.append(task)
		if task_stats.has(task):
			task_stats[task].entries += 1

		var gains := extract_gains(message)
		var gained_items: Dictionary = gains["items"]
		for name in gained_items.keys():
			item_counts[name] = int(item_counts.get(name, 0)) + int(gained_items[name])
			if task_stats.has(task):
				var task_item_map: Dictionary = task_stats[task].item_map
				task_item_map[name] = true
		var gained_stats: Dictionary = gains["stats"]
		for name in gained_stats.keys():
			stat_counts[name] = int(stat_counts.get(name, 0)) + int(gained_stats[name])
		var spent: Dictionary = gains["costs"]
		for name in spent.keys():
			cost_counts[name] = int(cost_counts.get(name, 0)) + int(spent[name])

		if is_issue(message):
			_push_issue(issue_map, issue_order, task, message, str(entry.get("time", "")))

	for run in runs:
		if bool(run.get("ok", true)):
			continue
		var run_message := str(run.get("message", "")).strip_edges()
		if run_message.is_empty():
			run_message = "任务执行失败"
		_push_issue(issue_map, issue_order, str(run.get("task", "任务")), run_message, str(run.get("time", "")))

	var task_rows: Array = []
	for task in task_names:
		if task == "汇总" or task == "系统":
			continue
		var stats_row: Dictionary = task_stats[task]
		task_rows.append({
			"task": task,
			"entries": int(stats_row.entries),
			"items": (stats_row.item_map as Dictionary).size(),
			"stats": int(stats_row.stat_count),
		})

	var issues: Array = []
	for key in issue_order:
		issues.append(issue_map[key])

	var total_ms := 0
	var failed_runs := 0
	for run in runs:
		total_ms += int(run.get("elapsed_ms", 0))
		if not bool(run.get("ok", true)):
			failed_runs += 1

	var items := _sorted_counts(item_counts)
	var stats := _sorted_counts(stat_counts)
	var costs := _sorted_counts(cost_counts)

	return {
		"qq": qq,
		"date": date,
		"entries": entries,
		"runs": runs,
		"items": items,
		"stats": stats,
		"costs": costs,
		"item_map": item_counts,
		"issues": issues,
		"task_rows": task_rows,
		"material_groups": material_progress(item_counts),
		"timeline": timeline_rows(entries, runs),
		"entry_count": entries.size(),
		"gain_count": items.size(),
		"item_kind_count": items.size(),
		"stat_kind_count": stats.size(),
		"issue_count": issues.size(),
		"task_count": task_rows.size(),
		"run_count": runs.size(),
		"failed_runs": failed_runs,
		"duration_ms": total_ms,
	}

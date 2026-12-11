extends RefCounted

## 背包材料库存 / 每日快照
##
## 数据来源：cmd=view&kind=0&sub=2&type=4&selfuin=<qq>
## 返回 bag: [{id, name, num, storage, ...}]，num 在部分账号上是字符串。
##
## 快照保存在用户应用私有目录（user://materials/<qq>/bag_snapshots.json），
## 只包含背包物品名与数量，不包含 Cookie 等账号凭据。

const MaterialCatalogScript = preload("res://scripts/core/material_catalog.gd")

const SNAPSHOT_ROOT := "user://materials"
## 最多保留多少天的快照
const MAX_DAYS := 60
## 首页展示最近多少次记录的每日增量
const HISTORY_DAYS := 7

## 目录写法 -> 游戏内实际写法（表格与日志叫法不一致）
const NAME_ALIASES := {
	"练气石": ["炼气石"],
}

static var _unique_names: Array = []


static func query_path(qq: String) -> String:
	return "cmd=view&kind=0&sub=2&type=4&selfuin=%s" % qq


## 接口返回是否成功（result == "0"）
static func is_ok_response(data: Dictionary) -> bool:
	return str(data.get("result", "")) == "0"


## 把背包接口的 bag 数组整理成 {物品名: 数量}。
## 同名物品（例如分装在锦囊和背包里）会累加。
static func parse_bag_counts(data: Dictionary) -> Dictionary:
	var counts := {}
	if not is_ok_response(data):
		return counts
	var bag: Variant = data.get("bag", [])
	if not (bag is Array):
		return counts
	for raw in bag:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var item_name := str(entry.get("name", "")).strip_edges()
		if item_name.is_empty():
			continue
		var amount := _as_int(entry.get("num", 0))
		if amount <= 0:
			continue
		counts[item_name] = int(counts.get(item_name, 0)) + amount
	return counts


## 目录里去重后的物品名（跨玩法重复出现的同名材料只算一种）
static func unique_catalog_names() -> Array:
	if not _unique_names.is_empty():
		return _unique_names
	var seen := {}
	for group in MaterialCatalogScript.GROUPS:
		for section in group.get("sections", []):
			for item in section.get("items", []):
				var item_name := MaterialCatalogScript.item_name(item)
				if not item_name.is_empty() and not seen.has(item_name):
					seen[item_name] = true
					_unique_names.append(item_name)
	return _unique_names


## 目录物品名 -> 背包里实际对应的物品名列表。
## 处理离线表格与游戏内背包的命名差异：
##   1-3级狂暴石   -> 1级狂暴石 + 2级狂暴石 + 3级狂暴石
##   气魄、力魄    -> 气魄之书 + 力魄之书（按顿号拆分，模糊匹配）
##   大型武器符文  -> 大型武器符文石
static func resolve_bag_names(catalog_name: String, counts: Dictionary) -> Array:
	var names: Array = []
	if counts.is_empty() or catalog_name.is_empty():
		return names

	if counts.has(catalog_name):
		names.append(catalog_name)
		return names

	if NAME_ALIASES.has(catalog_name):
		for alias_name in NAME_ALIASES[catalog_name]:
			if counts.has(alias_name) and not names.has(alias_name):
				names.append(alias_name)
		if not names.is_empty():
			return names

	if catalog_name.contains("、"):
		for raw_part in catalog_name.split("、", false):
			var part := str(raw_part).strip_edges()
			if part.is_empty():
				continue
			for raw_name in counts.keys():
				var bag_name := str(raw_name)
				if bag_name == part or bag_name.contains(part):
					if not names.has(bag_name):
						names.append(bag_name)
		return names

	if catalog_name.begins_with("1-3级"):
		var suffix := catalog_name.substr(4)
		for tier in ["1级", "2级", "3级"]:
			var tier_name: String = tier + suffix
			if counts.has(tier_name) and not names.has(tier_name):
				names.append(tier_name)
		return names

	if catalog_name.ends_with("符文"):
		var rune_name := catalog_name + "石"
		if counts.has(rune_name):
			names.append(rune_name)
		return names

	return names


## 单个目录物品在背包里的数量（含分级 / 顿号合并 / 符文石别名）
static func item_count(catalog_name: String, counts: Dictionary) -> int:
	var total := 0
	for bag_name in resolve_bag_names(catalog_name, counts):
		total += _as_int(counts.get(bag_name, 0))
	return total


## 一组物品（同一分类）的库存总数，按背包物品名去重，避免同一种材料被算两次
static func items_total(items: Array, counts: Dictionary) -> int:
	var used := {}
	for item in items:
		for bag_name in resolve_bag_names(MaterialCatalogScript.item_name(item), counts):
			used[bag_name] = true
	var total := 0
	for bag_name in used.keys():
		total += _as_int(counts.get(bag_name, 0))
	return total


## 一组物品中已有库存的条目数
static func items_owned(items: Array, counts: Dictionary) -> int:
	var owned := 0
	for item in items:
		if item_count(MaterialCatalogScript.item_name(item), counts) > 0:
			owned += 1
	return owned


## 整个目录的库存总数（同一种背包材料只算一次）
static func total_owned(counts: Dictionary) -> int:
	var used := {}
	for catalog_name in unique_catalog_names():
		for bag_name in resolve_bag_names(catalog_name, counts):
			used[bag_name] = true
	var total := 0
	for bag_name in used.keys():
		total += _as_int(counts.get(bag_name, 0))
	return total


## 已收集到的材料种类数
static func collected_kinds(counts: Dictionary) -> int:
	var owned := 0
	for catalog_name in unique_catalog_names():
		if item_count(catalog_name, counts) > 0:
			owned += 1
	return owned


# ---------------------------------------------------------------- 每日快照

static func today_string() -> String:
	return Time.get_date_string_from_system()


static func sorted_dates(days: Dictionary) -> Array:
	var dates: Array = days.keys()
	dates.sort()
	return dates


## 严格早于 before 的最近一次记录日期；没有则返回空串
static func previous_date(days: Dictionary, before := "") -> String:
	var limit := today_string() if before.is_empty() else before
	var best := ""
	for raw_date in days.keys():
		var date := str(raw_date)
		if date < limit and date > best:
			best = date
	return best


## 最近的每日记录，返回 [{date, counts, prev_date, delta, known}]，按日期升序。
static func recent_history(days: Dictionary, limit := HISTORY_DAYS) -> Array:
	var dates := sorted_dates(days)
	var out: Array = []
	if dates.size() < 2:
		return out
	var start := maxi(0, dates.size() - limit - 1)
	for index in range(start, dates.size()):
		var date: String = dates[index]
		var prev_date: String = "" if index == 0 else str(dates[index - 1])
		var delta := 0
		var known := not prev_date.is_empty()
		if known:
			delta = total_owned(days[date]) - total_owned(days[prev_date])
		out.append({
			"date": date,
			"counts": days[date],
			"prev_date": prev_date,
			"delta": delta,
			"known": known,
		})
	return out


static func snapshot_path(qq: String) -> String:
	var safe_qq := ""
	for ch in qq:
		if ch >= "0" and ch <= "9":
			safe_qq += ch
	if safe_qq.is_empty():
		return ""
	return SNAPSHOT_ROOT.path_join(safe_qq).path_join("bag_snapshots.json")


static func load_days(qq: String) -> Dictionary:
	var path := snapshot_path(qq)
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	var raw_days: Variant = parsed.get("days", {})
	if not (raw_days is Dictionary):
		return {}
	var days := {}
	for raw_date in raw_days.keys():
		var raw_counts: Variant = raw_days[raw_date]
		if not (raw_counts is Dictionary):
			continue
		var counts := {}
		for raw_name in raw_counts.keys():
			counts[str(raw_name)] = _as_int(raw_counts[raw_name])
		days[str(raw_date)] = counts
	return days


static func save_days(qq: String, days: Dictionary) -> void:
	var path := snapshot_path(qq)
	if path.is_empty():
		return
	var dates := sorted_dates(days)
	while dates.size() > MAX_DAYS:
		days.erase(dates.pop_front())
	var dir_path := SNAPSHOT_ROOT.path_join(_safe_qq(qq))
	DirAccess.make_dir_recursive_absolute(dir_path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({"version": 1, "days": days}, "\t"))
	file.close()


## 记录今天的背包快照，返回合并后的全部记录
static func record_snapshot(qq: String, counts: Dictionary) -> Dictionary:
	var days := load_days(qq)
	if not snapshot_path(qq).is_empty() and not counts.is_empty():
		days[today_string()] = counts.duplicate(true)
		save_days(qq, days)
	return days


static func _safe_qq(qq: String) -> String:
	var safe := ""
	for ch in qq:
		if ch >= "0" and ch <= "9":
			safe += ch
	return safe


static func _as_int(value: Variant) -> int:
	if value is int:
		return value
	if value is float:
		return int(value)
	return str(value).strip_edges().to_int()

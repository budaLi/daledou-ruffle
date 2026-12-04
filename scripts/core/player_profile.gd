class_name PlayerProfile
extends RefCounted

## 玩家资料查询
##
## 复用文字版接口 `cmd=visit&puin=<QQ>&kind=1`，接口字段较多且版本可能变化，
## 因此这里不局限于已知结构：已知字段显示中文名，未知字段原样展示，
## 递归展开全部内容，保证「全部详细」

const QUERY_PATH := "cmd=visit&puin=%s&kind=1"

## 已知字段的中文名，未命中时原样显示字段名
const LABELS := {
	"ret": "返回码",
	"result": "返回码",
	"msg": "提示",
	"message": "提示",
	"data": "资料数据",
	"baseinfo": "基础信息",
	"baseInfo": "基础信息",
	"uin": "QQ",
	"name": "昵称",
	"nick": "昵称",
	"nickname": "昵称",
	"rolename": "角色名",
	"level": "等级",
	"lvl": "等级",
	"exp": "经验",
	"experience": "经验",
	"lilian": "历练",
	"energy": "体力",
	"hp": "生命",
	"mp": "魔法",
	"power": "战斗力",
	"fightflag": "战斗力",
	"zhandouli": "战斗力",
	"factionid": "门派编号",
	"faction": "门派",
	"factionname": "门派名称",
	"vip": "VIP",
	"vip_level": "VIP 等级",
	"sex": "性别",
	"gender": "性别",
	"age": "年龄",
	"signature": "签名",
	"sign": "签名",
	"avatar": "头像",
	"headimg": "头像",
	"lastlogin": "最后登录",
	"last_login": "最后登录",
	"online": "在线",
	"is_online": "在线",
	"devil_inside_flag": "入魔状态",
	"expflag": "经验加成",
	"shifu": "师傅",
	"tudi": "徒弟",
	"tudis": "徒弟",
	"marry": "夫妻",
	"parternuin": "伴侣 QQ",
	"partneruin": "伴侣 QQ",
	"brother": "结拜",
	"brotherhood": "结拜关系",
	"brotherList": "结拜成员",
	"brotherlist": "结拜成员",
	"brotheruin": "成员 QQ",
	"clan": "帮派",
	"clanname": "帮派名称",
	"gang": "帮派",
	"wing": "翅膀",
	"pet": "宠物",
	"pets": "宠物",
	"item": "道具",
	"items": "道具",
	"equip": "装备",
	"equips": "装备",
	"skill": "技能",
	"skills": "技能",
	"achieve": "成就",
	"achievement": "成就",
	"rank": "排名",
	"ranking": "排名",
	"title": "称号",
	"titles": "称号",
	"fight": "战斗",
	"record": "战绩",
	"win": "胜场",
	"lose": "负场",
	"winrate": "胜率",
	"status": "状态",
	"opentime": "开启时间",
	"endtime": "结束时间",
	"count": "数量",
	"num": "数量",
	"id": "编号",
	"type": "类型",
	"kind": "类型",
	"time": "时间",
	"date": "日期",
	"desc": "说明",
	"description": "说明",
}


static func query_path(uin: String) -> String:
	return QUERY_PATH % uin.strip_edges()


static func label_for(key: String) -> String:
	if LABELS.has(key):
		return str(LABELS[key])
	return key


static func format_scalar(value: Variant) -> String:
	if value == null:
		return "—"
	match typeof(value):
		TYPE_BOOL:
			return "是" if bool(value) else "否"
		TYPE_STRING, TYPE_STRING_NAME:
			var text := str(value).strip_edges()
			return text if not text.is_empty() else "空"
		TYPE_FLOAT:
			var number := float(value)
			if is_equal_approx(number, roundf(number)):
				return str(int(roundf(number)))
			return str(number)
		_:
			return str(value)


## 递归展开为扁平行，UI 按 depth 缩进渲染
static func flatten(value: Variant) -> Array:
	var rows: Array = []
	_flatten_into(value, 0, rows)
	return rows


static func _flatten_into(value: Variant, depth: int, rows: Array) -> void:
	match typeof(value):
		TYPE_DICTIONARY:
			for key in value.keys():
				var child: Variant = value[key]
				var label := label_for(str(key))
				if typeof(child) == TYPE_DICTIONARY:
					if (child as Dictionary).is_empty():
						rows.append({"kind": "value", "depth": depth, "label": label, "value": "无"})
					else:
						rows.append({"kind": "header", "depth": depth, "text": label})
						_flatten_into(child, depth + 1, rows)
				elif typeof(child) == TYPE_ARRAY:
					var array := child as Array
					if array.is_empty():
						rows.append({"kind": "value", "depth": depth, "label": label, "value": "无"})
					else:
						rows.append({
							"kind": "header",
							"depth": depth,
							"text": "%s（%d 项）" % [label, array.size()],
						})
						_flatten_into(array, depth + 1, rows)
				else:
					rows.append({
						"kind": "value",
						"depth": depth,
						"label": label,
						"value": format_scalar(child),
					})
		TYPE_ARRAY:
			var array := value as Array
			for index in range(array.size()):
				var child: Variant = array[index]
				if typeof(child) == TYPE_DICTIONARY:
					var title := "第 %d 项" % (index + 1)
					var dict := child as Dictionary
					if dict.has("uin") and not str(dict.get("uin", "")).is_empty():
						title += " · QQ %s" % str(dict.get("uin"))
					rows.append({"kind": "header", "depth": depth, "text": title})
					_flatten_into(child, depth + 1, rows)
				elif typeof(child) == TYPE_ARRAY:
					rows.append({"kind": "header", "depth": depth, "text": "第 %d 项" % (index + 1)})
					_flatten_into(child, depth + 1, rows)
				else:
					rows.append({"kind": "value", "depth": depth, "label": "", "value": format_scalar(child)})
		_:
			rows.append({"kind": "value", "depth": depth, "label": "", "value": format_scalar(value)})


static func _find_field(value: Variant, key: String) -> Variant:
	match typeof(value):
		TYPE_DICTIONARY:
			var dict := value as Dictionary
			if dict.has(key):
				var found: Variant = dict[key]
				if found != null and not (typeof(found) == TYPE_STRING and str(found).is_empty()):
					return found
			for child in dict.values():
				var nested: Variant = _find_field(child, key)
				if nested != null:
					return nested
		TYPE_ARRAY:
			for child in value as Array:
				var nested: Variant = _find_field(child, key)
				if nested != null:
					return nested
	return null


static func _first_field(data: Variant, keys: Array) -> Variant:
	for key in keys:
		var found: Variant = _find_field(data, str(key))
		if found != null:
			return found
	return null


## 提取概览字段，找不到时留空
static func summarize(data: Variant) -> Dictionary:
	return {
		"name": format_scalar(_first_field(data, ["name", "nick", "nickname", "rolename"])),
		"qq": format_scalar(_first_field(data, ["uin"])),
		"level": format_scalar(_first_field(data, ["level", "lvl"])),
		"lilian": format_scalar(_first_field(data, ["lilian"])),
		"power": format_scalar(_first_field(data, ["zhandouli", "power", "fightflag"])),
		"faction": format_scalar(_first_field(data, ["factionname", "faction"])),
	}


## 接口返回码提示；result 为 0 或不存在时返回空字符串
static func result_warning(data: Variant) -> String:
	if typeof(data) != TYPE_DICTIONARY:
		return ""
	var dict := data as Dictionary
	var code := str(dict.get("result", dict.get("ret", "0")))
	if code.is_empty() or code == "0":
		return ""
	var message := str(dict.get("msg", dict.get("message", ""))).strip_edges()
	if message.is_empty():
		return "接口返回码 %s" % code
	return "接口返回码 %s：%s" % [code, message]


# ------------------------------------------------------------- 结构化资料展示
#
# visit 接口的 goods / skill 是分隔符拼起来的长字符串，直接平铺可读性很差。
# 以下按实测字段还原成参考助手 APP 的展示结构：
#   goods   每件 10 字段：名称, 常量, 强化, 刻印 weapon_id, 描述, 效果, 升级, 标记, 专精槽位, 物品 id, 仙化
#   skill   每条 9 字段：名称, id, 描述, 永久, 标记, 标记, 强化, 升级文本, 仙化
#   weapon_extra.weapon_id = 1000 + 物品 id
#   insc_info 中 name == "该武器伤害" 的 level/value 即武器显示的 (LvN)+M

## 专精槽位类型 → 名称（1 剑 2 菜 3 月 4 帅 5 血 6 影 7 教）
const WEAPON_SLOT_NAMES := {
	1: "剑",
	2: "菜",
	3: "月",
	4: "帅",
	5: "血",
	6: "影",
	7: "教",
}

## 已知门派编号 → 名称；未命中时显示编号
const SECT_NAMES := {
	"1001": "峨眉",
}

const CONSUMED_KEYS := [
	"uin", "result", "msg", "goods", "skill", "insc_info", "weapon_extra",
	"status", "badges", "baseinfo", "tudi", "shifu", "marry", "brother", "manor",
]


## 兼容 {ret, data:{...}} 这类包装结构
static func _dict_of(data: Variant) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return {}
	var dict := data as Dictionary
	if not dict.has("baseinfo") and typeof(dict.get("data", null)) == TYPE_DICTIONARY:
		return dict["data"] as Dictionary
	return dict


static func _to_int(value: Variant) -> int:
	var text := str(value).strip_edges()
	if text.is_empty() or not text.is_valid_int():
		return 0
	return int(text)


static func _span(text: String, tone: String = "main") -> Dictionary:
	return {"text": text, "tone": tone}


static func _line_row(spans: Array) -> Dictionary:
	return {"spans": spans}


static func _kv_row(label: String, value: String) -> Dictionary:
	return {"spans": [_span("%s：" % label, "muted"), _span(value, "main")]}


static func _row_text(row: Dictionary) -> String:
	var parts := PackedStringArray()
	for span in row.get("spans", []):
		parts.append(str((span as Dictionary).get("text", "")))
	return "".join(parts)


## 把 span 列表按每行 N 个切成多行
static func _chunk_spans(spans: Array, per_line: int) -> Array:
	var rows: Array = []
	var current: Array = []
	for span in spans:
		current.append(span)
		if current.size() >= per_line:
			rows.append(_line_row(current))
			current = []
	if not current.is_empty():
		rows.append(_line_row(current))
	return rows


static func _section_rows(section: Dictionary) -> Array:
	var rows: Variant = section.get("rows", [])
	return rows if typeof(rows) == TYPE_ARRAY else []


# ------------------------------------------------------------------ 武器解析

static func _weapon_damage(desc: String) -> String:
	var regex := RegEx.create_from_string("伤害[:：]\\D*(\\d+)\\D+(\\d+)")
	var found := regex.search(desc)
	if found == null:
		return ""
	return "%s-%s" % [found.get_string(1), found.get_string(2)]


static func _slot_text(raw: String) -> PackedStringArray:
	var slots := PackedStringArray()
	for group in raw.split("||"):
		var pair := group.split("|")
		if pair.size() < 2:
			continue
		var slot_type := _to_int(pair[0])
		var slot_value := _to_int(pair[1])
		if slot_value <= 0:
			continue
		var slot_name := str(WEAPON_SLOT_NAMES.get(slot_type, ""))
		if slot_name.is_empty():
			continue
		slots.append("%s%d" % [slot_name, slot_value])
	return slots


static func _insc_index(data: Dictionary) -> Dictionary:
	var index := {}
	var insc_list: Variant = data.get("insc_info", [])
	if typeof(insc_list) != TYPE_ARRAY:
		return index
	for entry in insc_list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var insc := entry as Dictionary
		var attr_list: Variant = insc.get("attr_list", [])
		if typeof(attr_list) != TYPE_ARRAY:
			continue
		for attr in attr_list:
			if typeof(attr) != TYPE_DICTIONARY:
				continue
			if str((attr as Dictionary).get("name", "")) != "该武器伤害":
				continue
			index[str(insc.get("weapon_id", "")).strip_edges()] = {
				"level": str((attr as Dictionary).get("level", "")).strip_edges(),
				"value": str((attr as Dictionary).get("value", "")).strip_edges(),
			}
			break
	return index


static func _extra_index(data: Dictionary) -> Dictionary:
	var index := {}
	var extra_list: Variant = data.get("weapon_extra", [])
	if typeof(extra_list) != TYPE_ARRAY:
		return index
	for entry in extra_list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var extra := entry as Dictionary
		var item_id := _to_int(extra.get("weapon_id", "")) - 1000
		index[str(item_id)] = extra
	return index


static func parse_weapons(data: Variant) -> Array:
	var weapons: Array = []
	var dict := _dict_of(data)
	if dict.is_empty():
		return weapons
	var insc_index := _insc_index(dict)
	var extra_index := _extra_index(dict)
	for raw in str(dict.get("goods", "")).split(";"):
		var text := raw.strip_edges()
		if text.is_empty():
			continue
		var parts := text.split(",")
		if parts.size() < 9:
			continue
		var name := parts[0].strip_edges()
		if name.is_empty():
			continue
		var inscribed_id := parts[3].strip_edges()
		var desc := parts[4]
		var slot_raw := parts[parts.size() - 3]
		var item_id := parts[parts.size() - 2].strip_edges()
		var immortal := maxi(_to_int(parts[parts.size() - 1]), 0)
		var insc: Dictionary = insc_index.get(inscribed_id, {})
		var stones := PackedStringArray()
		var extra: Dictionary = extra_index.get(item_id, {})
		for field in ["stone", "treasure"]:
			var items: Variant = extra.get(field, [])
			if typeof(items) != TYPE_ARRAY:
				continue
			for item in items:
				if typeof(item) != TYPE_DICTIONARY:
					continue
				var item_name := str((item as Dictionary).get("name", "")).strip_edges()
				if not item_name.is_empty():
					stones.append(item_name)
		weapons.append({
			"name": name,
			"damage": _weapon_damage(desc),
			"insc_level": str(insc.get("level", "")).strip_edges(),
			"insc_value": str(insc.get("value", "")).strip_edges(),
			"strong": _to_int(parts[2]),
			"immortal": immortal,
			"slots": _slot_text(slot_raw),
			"stones": stones,
			"item_id": item_id,
		})
	return weapons


static func parse_skills(data: Variant) -> Array:
	var skills: Array = []
	var raw_text := str(_dict_of(data).get("skill", ""))
	for raw in raw_text.split(";"):
		var text := raw.strip_edges()
		if text.is_empty():
			continue
		var parts := text.split(",")
		if parts.size() < 9:
			continue
		var name := parts[0].strip_edges()
		if name.is_empty():
			continue
		skills.append({
			"name": name,
			"strong": _to_int(parts[6]),
			"immortal": maxi(_to_int(parts[parts.size() - 1]), 0),
			"desc": parts[2],
			"upgrade": parts[7],
		})
	return skills


# ------------------------------------------------------------------ 属性解析

## 从「生命：基础生命（226）+生命值（1932）+生命%（0）+筋骨（0）」里取出各项数值
static func _split_attr(text: String) -> PackedStringArray:
	var values := PackedStringArray()
	var regex := RegEx.create_from_string("（(\\d+)）|\\((\\d+)\\)")
	for found in regex.search_all(text):
		var value := found.get_string(1)
		if value.is_empty():
			value = found.get_string(2)
		if not value.is_empty():
			values.append(value)
	return values


static func _attr_formula(add_text: String, total: Variant) -> String:
	var parts := _split_attr(add_text)
	if parts.is_empty():
		return format_scalar(total)
	return "%s = %s" % [" + ".join(parts), format_scalar(total)]


# ------------------------------------------------------------------ 板块组装

## 返回 [{title, rows}]，rows 中每项为 {spans:[{text, tone}]}
static func sections(data: Variant) -> Array:
	var dict := _dict_of(data)
	if dict.is_empty():
		return []
	var base: Dictionary = {}
	if typeof(dict.get("baseinfo", null)) == TYPE_DICTIONARY:
		base = dict["baseinfo"]
	var out: Array = []
	for section in [
		_section_basic(dict, base),
		_section_weapons(dict),
		_section_skills(dict),
		_section_status(dict),
		_section_badges(dict),
		_section_relations(dict),
		_section_rest(dict, base),
	]:
		if not _section_rows(section).is_empty():
			out.append(section)
	return out


static func _base_attr_row(base: Dictionary, label: String, add_key: String, total_key: String) -> Dictionary:
	var add_text := str(base.get(add_key, ""))
	var total: Variant = base.get(total_key, "")
	if add_text.is_empty() and format_scalar(total) == "空":
		return {}
	return _kv_row(label, _attr_formula(add_text, total))


static func _section_basic(dict: Dictionary, base: Dictionary) -> Dictionary:
	var rows: Array = []
	var name := str(base.get("name", "")).strip_edges()
	var uin := str(dict.get("uin", base.get("uin", ""))).strip_edges()
	var title_text := name if uin.is_empty() else "%s(%s)" % [name, uin]
	rows.append(_line_row([_span(title_text, "name")]))

	# 该接口没有 level 键，等级实际存放在 lilian 中
	var level_text := format_scalar(base.get("level", ""))
	if level_text == "空":
		level_text = format_scalar(base.get("lilian", ""))
	rows.append(_kv_row("等级", level_text))
	var combat := _to_int(base.get("combat", ""))
	if combat > 0:
		rows.append(_kv_row("战力", "%.1f" % (float(combat) / 10.0)))
	for spec in [
		["血", "hp_add", "hp"],
		["力", "str_add", "strong"],
		["敏", "agi_add", "minjie"],
		["速", "speed_add", "speed"],
	]:
		var attr_row := _base_attr_row(base, str(spec[0]), str(spec[1]), str(spec[2]))
		if not attr_row.is_empty():
			rows.append(attr_row)
	var sect := str(base.get("sect", "")).strip_edges()
	if not sect.is_empty():
		rows.append(_kv_row("门派", str(SECT_NAMES.get(sect, "编号 %s" % sect))))
	var title := str(base.get("title", "")).strip_edges()
	if not title.is_empty():
		rows.append(_kv_row("称号", title))
	var energy := str(base.get("energy", "")).strip_edges()
	if not energy.is_empty():
		rows.append(_kv_row("体力", energy))
	var daren := str(base.get("darenflag", "")).strip_edges()
	if not daren.is_empty():
		rows.append(_kv_row("达人", daren))
	var faction_name := str(base.get("factionname", "")).strip_edges()
	var faction_id := str(base.get("factionid", "")).strip_edges()
	if not faction_name.is_empty():
		rows.append(_kv_row("帮派", "%s(ID:%s)" % [faction_name, faction_id]))
	elif not faction_id.is_empty():
		rows.append(_kv_row("帮派", "暂无帮派(ID:%s)" % faction_id))
	var maxexp := str(base.get("maxexp", "")).strip_edges()
	if not maxexp.is_empty():
		rows.append(_kv_row("升级经验", maxexp))
	var joinground := str(base.get("joinground", "")).strip_edges()
	if not joinground.is_empty():
		rows.append(_kv_row("武林", joinground))
	return {"title": "基本信息", "rows": rows}


static func _section_weapons(dict: Dictionary) -> Dictionary:
	var weapons := parse_weapons(dict)
	var rows: Array = []
	for index in range(weapons.size()):
		var weapon: Dictionary = weapons[index]
		if index > 0:
			rows.append(_line_row([]))
		var title := "[%s]" % str(weapon.get("name", ""))
		var damage := str(weapon.get("damage", ""))
		if not damage.is_empty():
			title += "[%s]" % damage
		var insc_level := str(weapon.get("insc_level", ""))
		var insc_value := str(weapon.get("insc_value", ""))
		if not insc_level.is_empty():
			title += "(Lv%s)+%s" % [insc_level, insc_value]
		rows.append(_line_row([_span(title, "weapon")]))
		var stones: PackedStringArray = weapon.get("stones", PackedStringArray())
		if not stones.is_empty():
			var stone_spans: Array = []
			for stone in stones:
				stone_spans.append(_span("[%s]" % stone, "stone"))
			rows.append(_line_row(stone_spans))
		var tag_text := "[强%d仙%d]" % [int(weapon.get("strong", 0)), int(weapon.get("immortal", 0))]
		var slots: PackedStringArray = weapon.get("slots", PackedStringArray())
		if not slots.is_empty():
			tag_text += "[%s]" % "".join(slots)
		rows.append(_line_row([_span(tag_text, "muted")]))
	return {"title": "武器（%d）" % weapons.size(), "rows": rows}


static func _section_skills(dict: Dictionary) -> Dictionary:
	var skills := parse_skills(dict)
	if skills.is_empty():
		return {"title": "技能", "rows": []}
	var spans: Array = []
	for skill in skills:
		spans.append(_span("【%s】" % str(skill.get("name", "")), "gold"))
		spans.append(_span("[强%d仙%d] " % [int(skill.get("strong", 0)), int(skill.get("immortal", 0))], "muted"))
	return {"title": "技能（%d）" % skills.size(), "rows": _chunk_spans(spans, 12)}


static func _buff_times(entry: Dictionary) -> String:
	var times := str(entry.get("times", "")).strip_edges()
	var regex := RegEx.create_from_string("剩余触发次数[：:]\\s*(\\d+)")
	var found := regex.search(str(entry.get("desc", "")))
	if found != null:
		return "%s次" % found.get_string(1)
	if times.is_empty() or times == "永久":
		return "永久"
	return times


static func _section_status(dict: Dictionary) -> Dictionary:
	var rows: Array = []
	var status_list: Variant = dict.get("status", [])
	if typeof(status_list) == TYPE_ARRAY:
		for entry in status_list:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var buff := entry as Dictionary
			var name := str(buff.get("name", "")).strip_edges()
			if name.is_empty():
				continue
			rows.append(_line_row([_span(name, "main"), _span("(%s)" % _buff_times(buff), "muted")]))
	return {"title": "状态", "rows": rows}


static func _section_badges(dict: Dictionary) -> Dictionary:
	var spans: Array = []
	var badges: Variant = dict.get("badges", [])
	if typeof(badges) == TYPE_ARRAY:
		for entry in badges:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var badge := entry as Dictionary
			if str(badge.get("status", "")) != "1":
				continue
			var name := str(badge.get("name", "")).strip_edges()
			if name.is_empty():
				continue
			spans.append(_span("%s%s " % [name, str(badge.get("level", "")).strip_edges()], "pink"))
	return {"title": "徽章", "rows": _chunk_spans(spans, 5)}


static func _section_relations(dict: Dictionary) -> Dictionary:
	var rows: Array = []
	var marry: Variant = dict.get("marry", {})
	if typeof(marry) == TYPE_DICTIONARY:
		var partner := str((marry as Dictionary).get("partername", "")).strip_edges()
		if not partner.is_empty():
			var qq := str((marry as Dictionary).get("parternuin", "")).strip_edges()
			var state := str((marry as Dictionary).get("title", "")).strip_edges()
			var score := str((marry as Dictionary).get("impressionscore", "")).strip_edges()
			var text := "%s(QQ %s)" % [partner, qq]
			if not state.is_empty():
				text += " · %s" % state
			if not score.is_empty():
				text += " · 亲密度 %s" % score
			rows.append(_kv_row("夫妻", text))
	var shifu: Variant = dict.get("shifu", {})
	if typeof(shifu) == TYPE_DICTIONARY:
		var master_name := str((shifu as Dictionary).get("name", "")).strip_edges()
		if not master_name.is_empty():
			rows.append(_kv_row("师傅", "%s(QQ %s)" % [master_name, str((shifu as Dictionary).get("uin", ""))]))
	var tudis: Variant = dict.get("tudi", [])
	if typeof(tudis) == TYPE_ARRAY:
		for entry in tudis:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var tudi := entry as Dictionary
			var tudi_name := str(tudi.get("name", "")).strip_edges()
			if tudi_name.is_empty():
				continue
			rows.append(_kv_row("徒弟", "%s(Lv%s · QQ %s)" % [
				tudi_name,
				str(tudi.get("level", "")).strip_edges(),
				str(tudi.get("uin", "")).strip_edges(),
			]))
	var brothers: Variant = dict.get("brother", {})
	if typeof(brothers) == TYPE_DICTIONARY and not (brothers as Dictionary).is_empty():
		var brother_name := str((brothers as Dictionary).get("name", "")).strip_edges()
		if not brother_name.is_empty():
			rows.append(_kv_row("结拜", brother_name))
	var manor: Variant = dict.get("manor", {})
	if typeof(manor) == TYPE_DICTIONARY:
		var manor_name := str((manor as Dictionary).get("name", "")).strip_edges()
		if not manor_name.is_empty():
			rows.append(_kv_row("庄园", manor_name))
	return {"title": "关系", "rows": rows}


static func _section_rest(dict: Dictionary, base: Dictionary) -> Dictionary:
	var rows: Array = []
	const USED_BASE := [
		"name", "level", "combat", "hp", "hp_add", "strong", "str_add", "minjie",
		"agi_add", "speed", "speed_add", "basehp", "basestrong", "baseminjie",
		"basespeed", "sect", "title", "lilian", "energy", "darenflag",
		"factionname", "factionid", "maxexp", "joinground",
	]
	for key in base.keys():
		var base_key := str(key)
		if USED_BASE.has(base_key):
			continue
		var text := format_scalar(base[key])
		if text.is_empty() or text == "空" or text == "0" or text == "0.00":
			continue
		rows.append(_kv_row(label_for(base_key), text))
	for key in dict.keys():
		var item_key := str(key)
		if CONSUMED_KEYS.has(item_key):
			continue
		var value: Variant = dict[key]
		for row in flatten(value):
			var indent := "　".repeat(int(row.get("depth", 0)))
			if str(row.get("kind", "")) == "header":
				rows.append(_line_row([_span(indent + "▸ " + str(row.get("text", "")), "gold")]))
			else:
				var label := str(row.get("label", ""))
				var text_value := str(row.get("value", ""))
				if label.is_empty():
					rows.append(_line_row([_span(indent + text_value, "main")]))
				else:
					rows.append(_line_row([_span(indent + label + "：", "muted"), _span(text_value, "main")]))
	return {"title": "其他资料", "rows": rows}


## 纯文本资料，用于复制
static func format_text(data: Variant) -> String:
	var lines := PackedStringArray()
	var sections_list := sections(data)
	if sections_list.is_empty():
		for row in flatten(data):
			var indent := "  ".repeat(int(row.get("depth", 0)))
			if str(row.get("kind", "")) == "header":
				lines.append(indent + "【%s】" % str(row.get("text", "")))
			else:
				var label := str(row.get("label", ""))
				var text := str(row.get("value", ""))
				lines.append(indent + ("%s：%s" % [label, text] if not label.is_empty() else text))
		return "\n".join(lines)
	for section in sections_list:
		lines.append("--------%s--------" % str(section.get("title", "")))
		for row in _section_rows(section):
			lines.append(_row_text(row))
		lines.append("")
	return "\n".join(lines).strip_edges()

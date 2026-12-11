class_name BattleRecord
extends RefCounted

## 战斗录像解析
##
## 服务器 `cmd=viewother` 返回的 `string` 字段是若干场战斗用 `||` 拼接，
## 每场战斗由 `&Key:value;` 组成。本类把它拆成可直接做动画的数据：
## 双方属性、逐条行动（攻方、技能、武器、伤害、时间轴）、胜负方。

const HEADER_REGEX := "(?s)&([A-Za-z0-9_]+):(.*?);(?=&[A-Za-z]|\\z)"

## Player1/Player2 字段下标（以 `;` 分隔）
const P_NAME := 1
const P_LEVEL := 2
const P_HP := 3
const P_ATK := 4
const P_DEF := 5
const P_SPEED := 6
const P_WEAPONS := 7
const P_SKILLS := 9
const P_UIN := 10
const P_MERCENARIES := 12
const P_GOD := 14
const P_OUTFIT := 16

## 行动 body 下标（以 `,` 分隔）
const A_WEAPON := 1
const A_KIND := 3
const A_DAMAGE := 13


## 解析整段录像字符串，返回每场战斗的 Dictionary
static func parse(record_string: String) -> Array:
	var battles: Array = []
	for segment in record_string.split("||", true):
		if segment.strip_edges() == "":
			continue
		var battle := _parse_segment(segment)
		if not battle.is_empty():
			battles.append(battle)
	return battles


static func _parse_segment(segment: String) -> Dictionary:
	var header := _parse_header(segment)
	if header.is_empty():
		return {}
	var battle := {
		"type": _to_int(header.get("type", "0")),
		"bg": _to_int(header.get("Bg", "0")),
		"win_side": 0,
		"win_score": PackedInt32Array(),
		"p1": _parse_player(str(header.get("Player1", ""))),
		"p2": _parse_player(str(header.get("Player2", ""))),
		"actions": _parse_actions(str(header.get("Act", ""))),
	}
	var win_parts := str(header.get("Win", "0;0,0")).split(";", true)
	battle.win_side = _to_int(win_parts[0] if win_parts.size() > 0 else "0")
	if win_parts.size() > 1:
		for piece in win_parts[1].split(",", true):
			battle.win_score.append(_to_int(piece))
	if battle.p1.is_empty() or battle.p2.is_empty():
		return {}
	return battle


static func _parse_header(segment: String) -> Dictionary:
	var regex := RegEx.new()
	if regex.compile(HEADER_REGEX) != OK:
		return {}
	var header := {}
	for match_result in regex.search_all(segment):
		header[match_result.get_string(1)] = match_result.get_string(2)
	return header


static func _parse_player(raw: String) -> Dictionary:
	if raw.strip_edges() == "":
		return {}
	var fields := raw.split(";", true)
	var player := {
		"name": _field(fields, P_NAME),
		"level": _to_int(_field(fields, P_LEVEL)),
		"hp": maxi(1, _to_int(_field(fields, P_HP))),
		"atk": _to_int(_field(fields, P_ATK)),
		"def": _to_int(_field(fields, P_DEF)),
		"speed": _to_int(_field(fields, P_SPEED)),
		"uin": _field(fields, P_UIN),
		"outfit": _to_int(_field(fields, P_OUTFIT)),
		"weapons": _parse_int_list(_field(fields, P_WEAPONS)),
		"skills": _parse_skill_groups(_field(fields, P_SKILLS)),
		"mercenaries": _parse_named_list(_field(fields, P_MERCENARIES)),
		"gods": _parse_named_list(_field(fields, P_GOD)),
	}
	if player.name == "":
		return {}
	return player


## 技能列表形如 `187,28,64,...|1,38,...|1,148`，`|N` 是分组标记
static func _parse_skill_groups(raw: String) -> Array:
	var ids: Array = []
	for piece in raw.split("|", true):
		for token in piece.split(",", true):
			var value := _to_int(token)
			if value > 0:
				ids.append(value)
	return ids


## 佣兵/神功列表形如 `3,10020|名|3|9|卓越|10|73|20,10004|...`
static func _parse_named_list(raw: String) -> Array:
	var items: Array = []
	for entry in raw.split(",", true):
		var parts := entry.split("|", true)
		if parts.size() < 2:
			continue
		items.append({
			"id": _to_int(parts[0]),
			"name": parts[1],
			"level": _to_int(_field(parts, 4)),
		})
	return items


## Act 由 `;` 分隔多个行动，每个行动是 `seg0|seg1|seg2|seg3`
static func _parse_actions(raw: String) -> Array:
	var actions: Array = []
	for entry in raw.split(";", true):
		var parts := entry.split("|", true)
		if parts.size() < 4:
			continue
		var head := parts[0].split(",", true)
		var body := parts[2].split(",", true)
		var timeline := parts[3].split(",", true)
		var damage := _to_int(_body_token(body, A_DAMAGE))
		actions.append({
			"side": _to_int(_field(head, 0)),
			"flag": _to_int(_field(head, 1)),
			"skill_id": _to_int(_field(head, 2)),
			"weapon_id": _to_int(_body_token(body, A_WEAPON)),
			"kind": _to_int(_body_token(body, A_KIND)),
			"damage": damage,
			"crit": _body_star(body, A_DAMAGE),
			"timeline": _parse_int_list(parts[3]),
		})
	return actions


static func _body_token(body: PackedStringArray, index: int) -> String:
	if index < 0 or index >= body.size():
		return ""
	var token := body[index]
	var star := token.find("*")
	return token if star < 0 else token.substr(0, star)


static func _body_star(body: PackedStringArray, index: int) -> int:
	if index < 0 or index >= body.size():
		return 0
	var token := body[index]
	var star := token.find("*")
	return 0 if star < 0 else _to_int(token.substr(star + 1))


static func _parse_int_list(raw: String) -> Array:
	var values: Array = []
	for token in raw.split(",", true):
		values.append(_to_int(token))
	return values


static func _field(fields: PackedStringArray, index: int) -> String:
	if index < 0 or index >= fields.size():
		return ""
	return fields[index].strip_edges()


static func _to_int(raw: String) -> int:
	var token := raw.strip_edges()
	if token == "" or not token.is_valid_int():
		return 0
	return token.to_int()

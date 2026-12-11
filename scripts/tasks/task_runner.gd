class_name DldTaskRunner
extends Node

signal task_log(task_name: String, message: String, level: String)

const DldClientScript = preload("res://scripts/core/dld_client.gd")

const TASKS := [
	{
		"id": "verify",
		"name": "登录校验",
		"description": "检查 Cookie、防沉迷状态",
		"default": true,
	},
	{
		"id": "daily_gift",
		"name": "每日奖励",
		"description": "领取每日、传功符、达人礼包",
		"default": true,
	},
	{
		"id": "wish",
		"name": "许愿",
		"description": "许愿并领取连续许愿奖励",
		"default": true,
	},
	{
		"id": "task_claim",
		"name": "任务奖励",
		"description": "领取已完成任务奖励",
		"default": true,
	},
	{
		"id": "login_gift",
		"name": "登录有礼",
		"description": "领取当前可领取的登录礼包",
		"default": true,
	},
	{
		"id": "apprentice_exp",
		"name": "徒弟经验",
		"description": "领取可领取的徒弟经验",
		"default": true,
	},
	{
		"id": "share",
		"name": "分享与奖励",
		"description": "完成普通分享并领取分享奖励，不含斗神塔",
		"default": true,
	},
	{
		"id": "npc_fight",
		"name": "NPC 与关系乐斗",
		"description": "乐斗好友 NPC、帮友、师傅、徒弟、夫妻和结拜",
		"default": false,
	},
]


func run_ids(ids: PackedStringArray, client: DldClientScript, qq: String) -> Dictionary:
	var succeeded := 0
	var failed := 0
	var started_at := Time.get_ticks_msec()

	for task in TASKS:
		var task_id: String = task.id
		if not ids.has(task_id):
			continue
		if client.invalid or client.maintenance:
			break

		var task_name: String = task.name
		task_log.emit(task_name, "开始", "info")
		var ok := await _run_one(task_id, client, qq)
		if ok:
			succeeded += 1
			task_log.emit(task_name, "完成", "success")
		else:
			failed += 1
			task_log.emit(task_name, "未完成", "warning")

	var elapsed := (Time.get_ticks_msec() - started_at) / 1000.0
	task_log.emit("汇总", "成功 %d 项，失败 %d 项" % [succeeded, failed], "info")
	return {"succeeded": succeeded, "failed": failed, "elapsed": elapsed}


func _run_one(task_id: String, client: DldClientScript, qq: String) -> bool:
	match task_id:
		"verify":
			return await _verify(client)
		"daily_gift":
			return await _daily_gift(client)
		"wish":
			return await _wish(client)
		"task_claim":
			return await _task_claim(client)
		"login_gift":
			return await _login_gift(client)
		"apprentice_exp":
			return await _apprentice_exp(client, qq)
		"share":
			return await _share(client)
		"npc_fight":
			return await _npc_fight(client, qq)
		_:
			task_log.emit("系统", "未知任务：%s" % task_id, "error")
			return false


func _verify(client: DldClientScript) -> bool:
	var response := await client.get_json("cmd=limit&op=login")
	if not response.ok:
		return false
	var data: Dictionary = response.data
	if int(data.get("ret", -1)) != 0:
		task_log.emit("登录校验", "返回异常：%s" % data.get("msg", ""), "error")
		return false
	var duration := int(data.get("duration", 0))
	if duration > 0:
		task_log.emit("登录校验", "防沉迷限制剩余 %d 秒" % duration, "warning")
		return false
	task_log.emit("登录校验", "Cookie 有效", "success")
	return true


func _daily_gift(client: DldClientScript) -> bool:
	var response := await client.get_json("cmd=dailygift")
	if not response.ok:
		return false
	var data: Dictionary = response.data
	if str(data.get("result", "")) != "0":
		task_log.emit("每日奖励", str(data.get("msg", "接口返回异常")), "error")
		return false

	var claimed := 0
	for key in ["login", "meridian", "daren", "wuzitianshu"]:
		var gift: Variant = data.get(key, {})
		if typeof(gift) != TYPE_DICTIONARY:
			continue
		if str(gift.get("status", "")) != "0":
			continue
		var key_value := str(gift.get("key", ""))
		if key_value.is_empty():
			continue
		var result := await client.get_json("cmd=dailygift&op=draw&key=%s" % key_value)
		if not result.ok:
			return false
		task_log.emit("每日奖励", str(result.data.get("msg", "已领取")), "success")
		claimed += 1

	if claimed == 0:
		task_log.emit("每日奖励", "当前没有可领取礼包", "info")
	return true


func _wish(client: DldClientScript) -> bool:
	var first := await _wish_query(client)
	if first.is_empty():
		return false

	if str(first.get("canchest", "0")) == "1":
		var chest := await client.get_json("cmd=wish&sub=6")
		if chest.ok:
			task_log.emit("许愿", str(chest.data.get("msg", "连续许愿奖励已领取")), "success")

	var state := str(first.get("fb", ""))
	if state == "3" or state == "4":
		task_log.emit("许愿", "今日已完成", "info")
		return true

	if state == "1":
		var reward := await client.get_json("cmd=wish&sub=3")
		if not reward.ok:
			return false
		task_log.emit("许愿", "获得 %s × %s" % [
			reward.data.get("name", "许愿奖励"),
			reward.data.get("num", "1"),
		], "success")

	var second := await _wish_query(client)
	if second.is_empty():
		return false
	if str(second.get("fb", "")) == "2":
		var wish := await client.get_json("cmd=wish&sub=2")
		if not wish.ok:
			return false
		task_log.emit("许愿", str(wish.data.get("msg", "许愿完成")), "success")
	else:
		task_log.emit("许愿", "当前没有可执行的许愿操作", "info")
	return true


func _wish_query(client: DldClientScript) -> Dictionary:
	var response := await client.get_json("cmd=wish&sub=1")
	if not response.ok:
		return {}
	var data: Dictionary = response.data
	if str(data.get("result", "")) != "0":
		task_log.emit("许愿", str(data.get("msg", "查询失败")), "error")
		return {}
	return data


func _task_claim(client: DldClientScript) -> bool:
	var response := await client.get_json("cmd=task&sub=1")
	if not response.ok:
		return false
	var data: Dictionary = response.data
	if str(data.get("result", "")) != "0":
		task_log.emit("任务奖励", str(data.get("msg", "查询失败")), "error")
		return false

	var claimed := 0
	for item in data.get("tasklist", []):
		if typeof(item) != TYPE_DICTIONARY or str(item.get("status", "")) != "3":
			continue
		var task_id := str(item.get("id", ""))
		if task_id.is_empty():
			continue
		var result := await client.get_json("cmd=task&sub=4&id=%s" % task_id)
		if not result.ok:
			return false
		task_log.emit("任务奖励", str(result.data.get("msg", "领取成功")), "success")
		claimed += 1
	if claimed == 0:
		task_log.emit("任务奖励", "没有可领取任务", "info")
	return true


func _login_gift(client: DldClientScript) -> bool:
	var response := await client.get_json("cmd=newAct&subtype=49")
	if not response.ok:
		return false
	var data: Dictionary = response.data
	var result_code := str(data.get("result", ""))
	if result_code == "-102":
		task_log.emit("登录有礼", "活动不在开放时间", "info")
		return true
	if result_code != "0":
		task_log.emit("登录有礼", str(data.get("msg", "查询失败")), "error")
		return false

	var claimed := 0
	for gift_type in [1, 2]:
		var list_key := "free" if gift_type == 1 else "pay"
		var gifts: Array = data.get(list_key, [])
		for index in range(gifts.size()):
			if int(gifts[index]) != 1:
				continue
			var result := await client.get_json(
				"cmd=newAct&subtype=49&op=draw&gift_type=%d&gift_index=%d" % [gift_type, index]
			)
			if not result.ok:
				return false
			task_log.emit("登录有礼", str(result.data.get("msg", "礼包已领取")), "success")
			claimed += 1
			break
	if claimed == 0:
		task_log.emit("登录有礼", "当前没有可领取礼包", "info")
	return true


func _apprentice_exp(client: DldClientScript, qq: String) -> bool:
	var response := await client.get_json("cmd=visit&puin=%s&kind=1" % qq)
	if not response.ok:
		return false
	var data: Dictionary = response.data
	if str(data.get("result", "")) != "0":
		task_log.emit("徒弟经验", str(data.get("msg", "查询失败")), "error")
		return false

	var base_info: Dictionary = data.get("baseinfo", {})
	if str(base_info.get("expflag", "0")) != "1":
		task_log.emit("徒弟经验", "当前没有可领取经验", "info")
		return true

	var has_real_apprentice := false
	for item in data.get("tudi", []):
		if typeof(item) == TYPE_DICTIONARY and str(item.get("flag", "")) == "0":
			has_real_apprentice = true
			break
	if not has_real_apprentice:
		task_log.emit("徒弟经验", "没有真实徒弟，跳过", "info")
		return true

	var result := await client.get_json("cmd=getexp")
	if not result.ok:
		return false
	task_log.emit("徒弟经验", str(result.data.get("msg", "领取成功")), "success")
	return true


func _share(client: DldClientScript) -> bool:
	var query := await _share_query(client)
	if query.is_empty():
		return false

	var day_times := int(str(query.get("dayShareTimes", "0")))
	var max_times := int(str(query.get("daymaxsharetimes", "0")))
	if day_times < max_times:
		for item in query.get("share_infos_", []):
			if typeof(item) != TYPE_DICTIONARY or str(item.get("canShare", "0")) != "1":
				continue
			var share_type := str(item.get("shareType", ""))
			if share_type.is_empty():
				continue
			var shared := await client.get_json("cmd=shareinfo&subtype=1&shareinfo=%s" % share_type)
			if not shared.ok:
				return false
			task_log.emit("分享与奖励", str(shared.data.get("msg", "分享完成")), "success")
	else:
		task_log.emit("分享与奖励", "今日分享次数已达上限", "info")

	var awards := await client.get_json("cmd=shareinfo&subtype=4")
	if not awards.ok:
		return false
	var award_data: Dictionary = awards.data
	if str(award_data.get("result", "")) != "0":
		task_log.emit("分享与奖励", str(award_data.get("msg", "奖励查询失败")), "warning")
		return true
	if str(award_data.get("share_done", "")) != "0":
		task_log.emit("分享与奖励", "分享奖励已处理，不自动重置", "info")
		return true

	for item in award_data.get("share_infos_", []):
		if typeof(item) != TYPE_DICTIONARY or str(item.get("getAward", "0")) != "1":
			continue
		var gift_type := str(item.get("giftType", ""))
		if gift_type.is_empty():
			continue
		var claimed := await client.get_json("cmd=shareinfo&subtype=2&sharenums=%s" % gift_type)
		if not claimed.ok:
			return false
		task_log.emit("分享与奖励", str(claimed.data.get("msg", "奖励已领取")), "success")
	return true


func _share_query(client: DldClientScript) -> Dictionary:
	var response := await client.get_json("cmd=shareinfo&subtype=3")
	if not response.ok:
		return {}
	var data: Dictionary = response.data
	if str(data.get("result", "")) != "0":
		task_log.emit("分享与奖励", str(data.get("msg", "查询失败")), "error")
		return {}
	return data


func _npc_fight(client: DldClientScript, qq: String) -> bool:
	var view_response := await client.get_json("cmd=view&kind=1&sub=1&selfuin=%s" % qq)
	if not view_response.ok:
		return false
	var view: Dictionary = view_response.data
	if str(view.get("result", "")) != "0":
		task_log.emit("乐斗", str(view.get("msg", "好友列表查询失败")), "error")
		return false

	var visit_response := await client.get_json("cmd=visit&puin=%s&kind=1" % qq)
	if not visit_response.ok:
		return false
	var visit: Dictionary = visit_response.data
	if str(visit.get("result", "")) != "0":
		task_log.emit("乐斗", str(visit.get("msg", "账号资料查询失败")), "error")
		return false

	var base_info: Dictionary = visit.get("baseinfo", {})
	var level := int(str(base_info.get("lilian", "0")))
	var fights := 0
	for item in view.get("info", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		if item.has("faceid"):
			break
		var uin := str(item.get("uin", ""))
		if str(item.get("enable", "0")) == "1" and _npc_level_ok(uin, level):
			if await _fight(client, "cmd=fight&puin=%s" % uin, qq):
				fights += 1

	if str(base_info.get("factionid", "0")) != "0":
		var members_response := await client.get_json("cmd=viewmember")
		if members_response.ok:
			var members: Dictionary = members_response.data
			var member_list: Array = members.get("list", [])
			for index in range(1, member_list.size()):
				var member: Variant = member_list[index]
				if typeof(member) != TYPE_DICTIONARY or member.has("faceid"):
					break
				if str(member.get("fight", "0")) == "1":
					if await _fight(client, "cmd=fight&uin=%s" % str(member.get("uin", "")), qq):
						fights += 1

	var relation_uins: Array[String] = []
	var shifu: Dictionary = visit.get("shifu", {})
	if not str(shifu.get("uin", "")).is_empty():
		relation_uins.append(str(shifu.uin))
	for apprentice in visit.get("tudi", []):
		if typeof(apprentice) == TYPE_DICTIONARY:
			relation_uins.append(str(apprentice.get("uin", "")))
	var marry: Dictionary = visit.get("marry", {})
	var partner_uin := str(marry.get("parternuin", "0"))
	if partner_uin != "0" and not partner_uin.is_empty():
		relation_uins.append(partner_uin)
	var brother: Dictionary = visit.get("brother", {})
	for item in brother.get("brotherList", []):
		if typeof(item) == TYPE_DICTIONARY:
			relation_uins.append(str(item.get("brotheruin", "")))

	for relation_uin in relation_uins:
		if relation_uin.is_empty():
			continue
		if await _fight_relation_if_needed(client, relation_uin, qq):
			fights += 1

	if partner_uin != "0" and not partner_uin.is_empty():
		for npc_id in ["13", "15", "152"]:
			if await _fight_npc_if_needed(client, npc_id, qq):
				fights += 1

	if not brother.get("brotherList", []).is_empty():
		var brotherhood := int(str(brother.get("brotherhood", "0")))
		var brother_npcs := ["17"]
		if brotherhood >= 800:
			brother_npcs.append("18")
		if brotherhood >= 2500:
			brother_npcs.append("153")
		for npc_id in brother_npcs:
			if await _fight_npc_if_needed(client, npc_id, qq):
				fights += 1

	if str(base_info.get("devil_inside_flag", "0")) != "0":
		for repeat in range(3):
			if await _fight(client, "cmd=fight&puin=%s" % qq, qq):
				fights += 1

	task_log.emit("乐斗", "本轮执行 %d 场乐斗" % fights, "success")
	return true


func _fight_relation_if_needed(client: DldClientScript, uin: String, qq: String) -> bool:
	var response := await client.get_json("cmd=visit&puin=%s&kind=1" % uin)
	if not response.ok:
		return false
	var data: Dictionary = response.data
	if str(data.get("result", "")) != "0":
		return false
	var base: Dictionary = data.get("baseinfo", {})
	if str(base.get("fightflag", "0")) != "0":
		return false
	return await _fight(client, "cmd=fight&puin=%s" % uin, qq)


func _fight_npc_if_needed(client: DldClientScript, npc_id: String, qq: String) -> bool:
	var response := await client.get_json("cmd=viewnpc&id=%s" % npc_id)
	if not response.ok:
		return false
	var data: Dictionary = response.data
	if str(data.get("result", "")) != "0":
		return false
	var base: Dictionary = data.get("baseinfo", {})
	if str(base.get("fightflag", "0")) != "1":
		return false
	return await _fight(client, "cmd=fight&puin=%s" % npc_id, qq)


func _fight(client: DldClientScript, command: String, qq: String) -> bool:
	var response := await client.get_json(command)
	if not response.ok:
		return false
	var data: Dictionary = response.data
	var result_code := str(data.get("result", ""))
	if result_code != "0":
		task_log.emit("乐斗", str(data.get("msg", "乐斗未完成")), "warning")
		return false

	var repid := str(data.get("repid", ""))
	if not repid.is_empty():
		var record := await client.get_json("cmd=view&kind=2&sub=1&selfuin=%s" % qq)
		if record.ok:
			var record_data: Dictionary = record.data
			for item in record_data.get("info", []):
				if typeof(item) == TYPE_DICTIONARY and str(item.get("url", "")) == repid:
					task_log.emit("乐斗", str(item.get("desc", "战斗完成")), "success")
					break
	else:
		task_log.emit("乐斗", str(data.get("msg", "战斗完成")), "success")
	await get_tree().create_timer(0.2).timeout
	return true


func _npc_level_ok(uin: String, level: int) -> bool:
	match uin:
		"9":
			return level >= 20
		"11":
			return level >= 30
		"12":
			return level >= 40
		"16":
			return level >= 50
		"33":
			return level >= 60
		"155":
			return level >= 90
		"156":
			return level >= 100
		_:
			return true


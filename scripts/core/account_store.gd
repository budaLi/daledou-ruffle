class_name AccountStore
extends RefCounted

const STORE_PATH := "user://accounts.json"


func load_all() -> Dictionary:
	if not FileAccess.file_exists(STORE_PATH):
		return {}

	var file := FileAccess.open(STORE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var content := file.get_as_text()
	if content.strip_edges().is_empty():
		return {}

	var parsed: Variant = JSON.parse_string(content)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("账号文件格式不正确")
		return {}
	return parsed


func save_cookie(raw_cookie: String) -> Dictionary:
	var parsed_cookie := parse_cookie(raw_cookie)
	if not parsed_cookie.get("ok", false):
		return parsed_cookie

	var accounts := load_all()
	accounts[parsed_cookie.qq] = {
		"cookie": parsed_cookie.cookie,
		"updated_at": Time.get_datetime_string_from_system(true),
	}

	var file := FileAccess.open(STORE_PATH, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "无法写入应用私有目录"}
	file.store_string(JSON.stringify(accounts, "  "))
	file.close()
	return parsed_cookie


func remove_account(qq: String) -> bool:
	var accounts := load_all()
	if not accounts.has(qq):
		return false
	accounts.erase(qq)
	var file := FileAccess.open(STORE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(accounts, "  "))
	file.close()
	return true


func parse_cookie(raw_cookie: String) -> Dictionary:
	var values := {}
	for part in raw_cookie.split(";"):
		var trimmed := part.strip_edges()
		var separator := trimmed.find("=")
		if separator <= 0:
			continue
		var key := trimmed.substr(0, separator).strip_edges()
		var value := trimmed.substr(separator + 1).strip_edges()
		if value.is_empty():
			continue
		if key == "openId" or key == "accessToken" or key == "newuin":
			values[key] = value

	for required in ["openId", "accessToken", "newuin"]:
		if not values.has(required):
			return {"ok": false, "error": "Cookie 必须包含 openId、accessToken、newuin"}

	var qq: String = values.newuin
	if not qq.is_valid_int() or qq.to_int() <= 0:
		return {"ok": false, "error": "newuin 必须是纯数字 QQ 号"}

	var normalized := "openId=%s; accessToken=%s; newuin=%s" % [
		values.openId,
		values.accessToken,
		qq,
	]
	return {
		"ok": true,
		"qq": qq,
		"cookie": normalized,
		"error": "",
	}

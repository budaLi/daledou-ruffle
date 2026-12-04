class_name DldClient
extends Node

signal request_log(message: String, level: String)

const GbkDecoderScript = preload("res://scripts/core/gbk_decoder.gd")
const JsonRepairScript = preload("res://scripts/core/json_repair.gd")
const BASE_URL := "https://fight.pet.qq.com/cgi-bin/petpk?"
const USER_AGENT := "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Mobile Safari/537.36"
const REQUEST_TIMEOUT_SECONDS := 12.0
const MAX_ATTEMPTS := 3

var cookie := ""
var qq := ""
var invalid := false
var maintenance := false


func configure(account_qq: String, account_cookie: String) -> void:
	qq = account_qq
	cookie = account_cookie
	invalid = false
	maintenance = false


func get_json(cmd_path: String) -> Dictionary:
	if invalid:
		return _failure("Cookie 已失效，请重新导入")
	if maintenance:
		return _failure("大乐斗正在维护")

	var url := BASE_URL + cmd_path
	for attempt in range(MAX_ATTEMPTS):
		var response := await _request_once(url)
		if not response.ok:
			if response.get("retry", false) and attempt + 1 < MAX_ATTEMPTS:
				request_log.emit("接口繁忙，稍后重试（%d/%d）" % [attempt + 1, MAX_ATTEMPTS], "warning")
				await get_tree().create_timer(0.25 * (attempt + 1)).timeout
				continue
			return response

		var data: Variant = response.data
		if typeof(data) != TYPE_DICTIONARY:
			return _failure("接口响应不是 JSON 对象")

		var result_code := str(data.get("result", ""))
		var message := str(data.get("msg", ""))
		if result_code == "-5" and message != "你已经领取过本届斗币福利！":
			invalid = true
			return _failure("(-5) %s" % (message if not message.is_empty() else "Cookie 登录校验失败"))
		if result_code == "-10086":
			maintenance = true
			return _failure("(-10086) %s" % (message if not message.is_empty() else "系统维护中"))
		if result_code == "-2" and message.contains("系统繁忙") and attempt + 1 < MAX_ATTEMPTS:
			request_log.emit("系统繁忙，稍后重试（%d/%d）" % [attempt + 1, MAX_ATTEMPTS], "warning")
			await get_tree().create_timer(0.25 * (attempt + 1)).timeout
			continue

		return {"ok": true, "data": data, "error": "", "retry": false}

	return _failure("请求重试次数已用尽")


func _request_once(url: String) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT_SECONDS
	add_child(http)

	var headers := PackedStringArray([
		"Cookie: %s" % cookie,
		"User-Agent: %s" % USER_AGENT,
		"Accept: application/json, text/plain, */*",
	])
	var error := http.request(url, headers, HTTPClient.METHOD_GET)
	if error != OK:
		http.queue_free()
		return _failure("无法创建 HTTP 请求：%s" % error_string(error))

	var completed: Array = await http.request_completed
	http.queue_free()
	var transport_result: int = completed[0]
	var response_code: int = completed[1]
	var body: PackedByteArray = completed[3]

	if transport_result != HTTPRequest.RESULT_SUCCESS:
		return _failure("网络请求失败：%s" % _transport_error_text(transport_result), true)
	if response_code < 200 or response_code >= 300:
		return _failure("接口返回 HTTP %d" % response_code)
	var decoded: String = GbkDecoderScript.decode(body)
	if body.is_empty() or decoded.strip_edges().is_empty():
		return _failure("接口返回空响应，可能不在活动时间")

	var parsed := _parse_json(decoded)
	if not parsed.ok:
		return _failure("响应 JSON 解析失败：%s" % parsed.error)
	return parsed


func _parse_json(text: String) -> Dictionary:
	var first_object: String = JsonRepairScript.extract_first_object(text)
	var parsed := _try_parse(first_object)
	if parsed.ok:
		return parsed

	var repaired: String = JsonRepairScript.repair(first_object)
	parsed = _try_parse(repaired)
	if parsed.ok:
		return parsed

	var preview_start := maxi(0, parsed.error_position - 24)
	var preview := repaired.substr(preview_start, 48)
	return {"ok": false, "error": "%s；响应片段：%s" % [parsed.error, preview]}


func _try_parse(text: String) -> Dictionary:
	var json := JSON.new()
	var error := json.parse(text)
	if error == OK:
		return {"ok": true, "data": json.data, "error": ""}
	return {
		"ok": false,
		"error": json.get_error_message(),
		"error_position": json.get_error_line() + json.get_error_column(),
	}


func _failure(message: String, retry := false) -> Dictionary:
	request_log.emit(message, "error")
	return {"ok": false, "data": {}, "error": message, "retry": retry}


func _transport_error_text(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_CONNECT:
			return "无法连接服务器"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "无法解析域名"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "连接中断"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "TLS 握手失败"
		HTTPRequest.RESULT_TIMEOUT:
			return "请求超时"
		_:
			return "错误码 %d" % result


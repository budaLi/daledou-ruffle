extends SceneTree

const DldClientScript = preload("res://scripts/core/dld_client.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var client := DldClientScript.new()
	client.configure("0", "openId=network-smoke-test; accessToken=invalid; newuin=0")
	root.add_child(client)
	client.request_log.connect(func(message: String, level: String) -> void:
		print("[%s] %s" % [level, message])
	)

	var response: Dictionary = await client.get_json("cmd=limit&op=login")
	var error := str(response.get("error", ""))
	var reached_server: bool = (
		response.get("ok", false)
		or error.contains("(-5)")
		or error.contains("Cookie")
		or error.contains("HTTP ")
		or error.contains("维护")
	)
	if reached_server:
		print("网络冒烟测试通过：已收到并解析服务器响应")
		quit(0)
	else:
		push_error("网络冒烟测试失败：%s" % error)
		quit(1)


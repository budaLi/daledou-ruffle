class_name NativeTaskBridge
extends RefCounted

const JAVA_CLASS := "com.godot.game.DldNativeBridge"

var available := false
var error := ""
var _jvm: Object
var _bridge: Object


func _init() -> void:
	if OS.get_name() != "Android":
		error = "原生任务库仅支持 Android"
		return
	_jvm = Engine.get_singleton("JavaClassWrapper")
	if _jvm == null:
		error = "JavaClassWrapper 不可用"
		return
	_bridge = _jvm.wrap(JAVA_CLASS)
	available = _bridge != null
	if not available:
		error = "原生任务桥接类加载失败"


func list_tasks() -> Array:
	if not available:
		return []
	var raw: Variant = _bridge.tasks()
	if raw == null:
		error = _java_error()
		return []
	var parsed: Variant = JSON.parse_string(str(raw))
	if typeof(parsed) != TYPE_ARRAY:
		error = "任务目录 JSON 无效"
		return []
	return parsed


func start_task(cookie: String, qq: String, task_id: String, data_dir: String) -> String:
	if not available:
		return ""
	var result: Variant = _bridge.startTask(cookie, qq, task_id, data_dir)
	if result == null:
		error = _java_error()
		return ""
	return str(result)


func poll_task(operation_id: String) -> String:
	if not available or operation_id.is_empty():
		return ""
	var result: Variant = _bridge.pollTask(operation_id)
	if result == null:
		error = _java_error()
		return ""
	return str(result)


func poll_events(operation_id: String) -> String:
	if not available or operation_id.is_empty():
		return ""
	var result: Variant = _bridge.pollEvents(operation_id)
	if result == null:
		error = _java_error()
		return ""
	return str(result)


func open_cookie_login() -> bool:
	if not available:
		return false
	var result: Variant = _bridge.openCookieLogin()
	if result == null:
		error = _java_error()
		return false
	return bool(result)


func poll_cookie_login() -> String:
	if not available:
		return "CANCELLED"
	var result: Variant = _bridge.pollCookieLogin()
	if result == null:
		error = _java_error()
		return "CANCELLED"
	return str(result)


func open_replay(cookie: String, qq: String) -> bool:
	if not available:
		return false
	var result: Variant = _bridge.openReplay(cookie, qq)
	if result == null:
		error = _java_error()
		return false
	return bool(result)


func open_live_game(cookie: String, qq: String) -> bool:
	if not available:
		return false
	var result: Variant = _bridge.openLiveGame(cookie, qq)
	if result == null:
		error = _java_error()
		return false
	return bool(result)


func open_native_ruffle(cookie: String, qq: String) -> bool:
	if not available:
		return false
	var result: Variant = _bridge.openNativeRuffle(cookie, qq)
	if result == null:
		error = _java_error()
		return false
	return bool(result)


## 推送一条通知到 Android 通知栏（限时任务提醒）
func notify_time_task(title: String, content: String) -> bool:
	if not available:
		return false
	var result: Variant = _bridge.notifyTimeTask(title, content)
	if result == null:
		error = _java_error()
		return false
	return bool(result)


## 当前是否已允许通知（Android 13 以下默认允许）
func has_notification_permission() -> bool:
	if not available:
		return false
	var result: Variant = _bridge.hasNotificationPermission()
	if result == null:
		error = _java_error()
		return false
	return bool(result)


## 请求通知权限（Android 13+ 弹系统授权对话框）
func request_notification_permission() -> bool:
	if not available:
		return false
	var result: Variant = _bridge.requestNotificationPermission()
	if result == null:
		error = _java_error()
		return false
	return bool(result)


func _java_error() -> String:
	if _jvm == null:
		return "Java 调用失败"
	var exception: Variant = _jvm.get_exception()
	if exception == null:
		return "Java 调用失败"
	return "Java 异常：%s" % exception


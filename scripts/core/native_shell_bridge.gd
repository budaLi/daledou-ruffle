class_name NativeShellBridge
extends RefCounted

const JAVA_CLASS := "com.godot.game.DldShellBridge"

var available := false
var error := ""
var _jvm: Object
var _bridge: Object


func _init() -> void:
	if OS.get_name() != "Android":
		error = "原生 Ruffle 启动器仅支持 Android"
		return
	_jvm = Engine.get_singleton("JavaClassWrapper")
	if _jvm == null:
		error = "JavaClassWrapper 不可用"
		return
	_bridge = _jvm.wrap(JAVA_CLASS)
	available = _bridge != null
	if not available:
		error = "原生 Shell 桥接类加载失败"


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


func open_native_ruffle(cookie: String, qq: String) -> bool:
	if not available:
		return false
	var result: Variant = _bridge.openNativeRuffle(cookie, qq)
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

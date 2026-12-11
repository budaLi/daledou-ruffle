extends SceneTree

## 对战动画预览：把一段录像渲染成多张 PNG，便于人工检查动效。
##
## 用法：
##   Godot_v4.5.1-stable_win64_console.exe --path <工程> -s res://tests/battle_preview.gd \
##       -- <UTF-8 录像文件> <技能目录文件> <输出目录>

const BattleRecordScript = preload("res://scripts/core/battle_record.gd")
const BattleViewScript = preload("res://scripts/ui/battle_view.gd")

const WIDTH := 720
const HEIGHT := 1600
const STEP := 1.0 / 30.0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var record_path := args[0] if args.size() > 0 else "C:/Users/1/AppData/Local/Temp/battle_1.txt"
	var skills_path := args[1] if args.size() > 1 else "C:/Users/1/AppData/Local/Temp/skills_dump.txt"
	var out_dir := args[2] if args.size() > 2 else "C:/Users/1/AppData/Local/Temp/battle_shots"

	if not FileAccess.file_exists(record_path):
		push_error("录像文件不存在: " + record_path)
		quit(1)
		return
	var battles: Array = BattleRecordScript.parse(FileAccess.get_file_as_string(record_path))
	print("解析到 %d 场战斗" % battles.size())
	if battles.is_empty():
		push_error("录像解析为空")
		quit(1)
		return

	var catalog := {}
	if FileAccess.file_exists(skills_path):
		catalog = BattleViewScript.parse_skill_catalog(FileAccess.get_file_as_string(skills_path))
	print("技能名称 %d 条" % catalog.size())

	DirAccess.make_dir_recursive_absolute(out_dir)

	var viewport := SubViewport.new()
	viewport.size = Vector2i(WIDTH, HEIGHT)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.transparent_bg = false
	root.add_child(viewport)

	var view: Control = BattleViewScript.new()
	view.size = Vector2(WIDTH, HEIGHT)
	viewport.add_child(view)
	view.set_process(false)
	view.set_skill_names(catalog)

	for index in range(battles.size()):
		var battle: Dictionary = battles[index]
		var actions: Array = battle.get("actions", [])
		print("第 %d 场: %s vs %s, 行动 %d 条" % [
			index + 1,
			str(battle.get("p1", {}).get("name", "?")),
			str(battle.get("p2", {}).get("name", "?")),
			actions.size(),
		])

	view.play(battles, false)
	await _shoot_sequence(viewport, view, out_dir)

	print("预览完成 -> " + out_dir)
	quit(0)


## 按事件截图：入场两张，然后每条行动命中时一张，最后结算两张。
func _shoot_sequence(viewport: SubViewport, view: Control, out_dir: String) -> void:
	var intro_shots := [
		{"t": 0.30, "name": "01_intro_slide"},
		{"t": 0.72, "name": "02_intro_vs"},
	]
	var intro_i := 0
	var shot_index := 3
	var seen_actions := {}
	var result_at := -1.0
	var result_done := false
	var result_end_done := false
	var elapsed := 0.0

	while elapsed < 30.0:
		if intro_i < intro_shots.size() and elapsed >= float(intro_shots[intro_i]["t"]):
			await _snap(viewport, out_dir, str(intro_shots[intro_i]["name"]), elapsed)
			intro_i += 1
			continue

		if view.phase == "fight" and bool(view.struck):
			var action_key := int(view.ai)
			if not seen_actions.has(action_key):
				seen_actions[action_key] = true
				await _snap(viewport, out_dir, "%02d_action_%d" % [shot_index, action_key], elapsed)
				shot_index += 1

		if view.phase == "result":
			if result_at < 0.0:
				result_at = elapsed
			if not result_done:
				result_done = true
				await _snap(viewport, out_dir, "%02d_result" % shot_index, elapsed)
				shot_index += 1
			elif not result_end_done and elapsed - result_at >= 0.9:
				result_end_done = true
				await _snap(viewport, out_dir, "%02d_result_end" % shot_index, elapsed)
				shot_index += 1
				break

		if not view.playing and view.phase == "idle":
			break

		view.advance(STEP)
		elapsed += STEP
		await process_frame

	print("共截图 %d 张" % (shot_index - 1))


func _snap(viewport: SubViewport, out_dir: String, shot_name: String, elapsed: float) -> void:
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var path := "%s/%s.png" % [out_dir, shot_name]
	var err := image.save_png(path)
	print("截图 %s (%.2fs) -> %s" % [shot_name, elapsed, "OK" if err == OK else "失败 %d" % err])

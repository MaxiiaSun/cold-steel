extends SceneTree
## 3D 八向烘焙剑气 · 蛛巢深渊 HD-2D 局内预演采集（仅临时预演工程，正式仓库未改动）
## 真实 Main.tscn + run.start(theme=1) 首层 HD-2D 大洞窟 + 真实满蓄剑气释放流程，
## 仅把 battlefield._draw_wave 换成 3D 八向烘焙图集（按八分象限选图、不旋转）。
## 优化：蓄力段只推进状态不逐帧截图；只截「松手 → 剑气飞行 → 消散」的 30fps 实机帧。
## 用法：Godot --path <temp Godot> --script res://tests/qi_hd2d_preview.gd -- <out_dir>

const Run = preload("res://run.gd")
const STEP := 1.0 / 30.0
const CHARGE_TICKS := 32
const POST_TICKS := 3

var game: Node
var out_dir := ""
var frame_no := 0
var log_lines: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _save(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	image.save_png("%s/%s.png" % [out_dir, tag])


## 推进一 tick（不等待渲染），返回实际 dt
func _step_sim(run: Run, aim_angle: float, charge_held: bool) -> float:
	var aim_point: Vector2 = run.player.pos + Vector2.from_angle(aim_angle) * 240.0
	var revision: int = run.room_revision
	var dt: float = game.combat_feedback.advance(STEP)
	run.tick(dt, Vector2.ZERO, aim_point, false, false, false, false, false, 0, false, false, charge_held, false)
	if dt > 0.0:
		game.battlefield.update_walk_animation(revision)
	run.player.hp = run.player.max_hp
	game.battlefield.player_motion_heading = aim_angle
	game.battlefield.player_facing_row = game.battlefield._facing_row(aim_angle)
	game.battlefield.refresh(STEP)
	game.battlefield.place(Vector2.ZERO)
	game.hud.queue_redraw()
	return dt


func _capture(run: Run, aim_angle: float, charge_held: bool, tag: String, note: String) -> void:
	var dt: float = _step_sim(run, aim_angle, charge_held)
	var wave_info := "-"
	if not run.waves.is_empty():
		var w: Run.Shot = run.waves[0]
		var v := w.velocity.normalized()
		var age := 1.0 - clampf(w.life / maxf(w.max_life, 0.001), 0.0, 1.0)
		var ws: Vector2 = game.battlefield.to_screen(w.pos)
		wave_info = "pos=(%.0f,%.0f) angle=%.0f life=%.3f max=%.3f age=%.3f width=%.2f scr=(%.1f,%.1f)" % [
			w.pos.x, w.pos.y, rad_to_deg(v.angle()), w.life, w.max_life, age, w.width, ws.x, ws.y]
	var ps: Vector2 = game.battlefield.to_screen(run.player.pos)
	log_lines.append("frame=%04d t=%.3f charging=%s charge=%.2f wave=[%s] %s ps=(%.1f,%.1f)" % [
		frame_no, run.time, str(run.player.charging), run.player.charge_time, wave_info, note, ps.x, ps.y])
	# 每帧落盘日志，进程被中断也不丢（帧号 → 方向/波状态）
	var lf := FileAccess.open(out_dir + "/log.txt", FileAccess.WRITE)
	if lf != null:
		lf.store_string("\n".join(log_lines))
		lf.close()
	await _save("f%04d_%s" % [frame_no, tag])
	frame_no += 1


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("out_dir required")
		quit(2)
		return
	out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	preload("res://tests/test_saves.gd").isolate("qi_hd2d_preview_%d" % OS.get_process_id())
	game = preload("res://Main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.transition = null
	game.pc_title_art.visible = false
	# 蛛巢深渊（主题 1）第 1 层 = HD-2D 大洞窟
	game.run.start(4567, 1)
	var run: Run = game.run
	run.meta.persist = false
	run.bullets.clear()
	run.waves.clear()
	run.enemies.clear()
	run.player.pos = Vector2(1577, 409)   # tests/qi_room_probe.gd 实测八向净空最优位置（满蓄弧 1.3R 轮廓，最小 148px）
	run.player.aim = 0.0
	run.player.move_dir = Vector2.RIGHT
	run.player.last_attack = run.time
	var bounds: Rect2 = run.dungeon.bounds()
	print("READY layout=%s theme=%d player=%s bounds=%s enemies=%d" % [
		str(run.dungeon.layout != null), run.dungeon.theme, str(run.player.pos), str(bounds), run.enemies.size()])
	# 等洞窟建好 + 着色器预热
	for i in 14:
		game.battlefield.refresh(0.12)
		game.battlefield.place(Vector2.ZERO)
		await process_frame
	game.battlefield.armed_motion_enabled = true
	game.battlefield.update_walk_animation(-1)
	print("CAVERN=%s view=%s texture=%s" % [str(game.battlefield.cavern != null), str(root.get_viewport().get_visible_rect().size), str(root.get_texture().get_image().get_size())])
	# 一张待机实机帧
	await _capture(run, 0.0, false, "idle", "idle")
	# 八个方向依次满蓄放剑气：蓄力段静默推进，松手开始逐帧截图
	var max_dirs := 8
	if args.size() > 1:
		max_dirs = clampi(int(args[1]), 1, 8)
	var dir_list: Array = []
	for k in max_dirs:
		dir_list.append(k)
	if args.size() > 2:                              # 可选：只跑指定方向，如 "6,7"
		dir_list = []
		for tok in str(args[2]).split(","):
			dir_list.append(int(tok))
	for k in dir_list:
		var aim_angle := deg_to_rad(45.0 * float(k))
		var dir := Vector2.from_angle(aim_angle)
		run.player.aim = aim_angle
		run.player.move_dir = dir
		run.player.last_attack = run.time
		game.battlefield.player_motion_heading = aim_angle
		game.battlefield.player_facing_row = game.battlefield._facing_row(aim_angle)
		# 等冷却结束并蓄满（charge_time ≥ 1.05、未到 1.8 自动释放）再松手
		for i in 90:
			_step_sim(run, aim_angle, true)
			if run.player.charging and run.player.charge_time >= 1.05:
				break
		print("CHARGED k=%d charging=%s charge_time=%.2f swing=%s" % [k, str(run.player.charging), run.player.charge_time, str(run.swing.active)])
		var j := 0
		var saw_wave := false
		var quiet := 0
		while j < 60:
			await _capture(run, aim_angle, false, "cast", "dir=%d(%d deg) release j=%02d" % [k, 45 * k, j])
			if not run.waves.is_empty():
				saw_wave = true
				quiet = 0
			elif saw_wave:
				quiet += 1
			j += 1
			if saw_wave and quiet > POST_TICKS:
				break
		print("DIR %d done frame=%d saw_wave=%s swing=%s cavern=%s" % [k, frame_no, str(saw_wave), str(run.swing.active), str(game.battlefield.cavern != null)])
		# 清掉可能残留的弹幕/状态，避免影响下一向
		run.bullets.clear()
		run.waves.clear()
		run.player.charging = false
		run.player.charge_time = 0.0
	var f := FileAccess.open(out_dir + "/log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	print("DONE frames=%d" % frame_no)
	quit(0)
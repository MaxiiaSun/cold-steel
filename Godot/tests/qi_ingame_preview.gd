extends SceneTree
## 剑气 Seedream 精灵图 · 局内预演采集（仅临时预演工程，正式仓库未改动）
## 真实 Main.tscn 经典房间 + 真实出招流程（run.tick 第三式「剑气·大劈」/ 蓄满剑气），
## 仅把 battlefield._draw_wave 换成 Seedream 8 帧精灵图。
## 用法：Godot --path <temp Godot> --resolution 960x600 --script res://tests/qi_ingame_preview.gd -- <out_dir> <heading_deg> [normal|charged|dragon]

const Run = preload("res://run.gd")
const Dungeon = preload("res://dungeon.gd")
const STEP := 1.0 / 30.0
const PRE_IDLE := 8
const POST_IDLE := 8

var game: Node
var out_dir := ""
var heading_deg := 0.0
var variant := "normal"
var frame_no := 0
var log_lines: Array = []

func _initialize() -> void:
	call_deferred("_run")

func _save(tag: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	image.save_png("%s/%s.png" % [out_dir, tag])

func _advance(run: Run, aim_point: Vector2, aim_angle: float, attack: bool, charge_held: bool, tag: String, note: String) -> void:
	var revision := run.room_revision
	var dt: float = game.combat_feedback.advance(STEP)
	run.tick(dt, Vector2.ZERO, aim_point, attack, false, false, false, false, 0, false, false, charge_held, false)
	if dt > 0.0:
		game.battlefield.update_walk_animation(revision)
	game.battlefield.player_motion_heading = aim_angle
	game.battlefield.player_facing_row = game.battlefield._facing_row(aim_angle)
	game.battlefield.refresh(STEP)
	game.hud.queue_redraw()
	var wave_info := "-"
	if not run.waves.is_empty():
		var w: Run.Shot = run.waves[0]
		wave_info = "pos=(%.0f,%.0f) life=%.3f age=%.3f width=%.2f" % [w.pos.x, w.pos.y, w.life, 1.0 - w.life / maxf(w.max_life, 0.001), w.width]
	log_lines.append("frame=%02d t=%.3f swing=%s elapsed=%.3f fired=%s charging=%s charge=%.2f wave=[%s] %s" % [
		frame_no, run.time, str(run.swing.active), run.swing.elapsed, str(run.swing.fired), str(run.player.charging), run.player.charge_time, wave_info, note])
	await _save("f%03d" % frame_no)
	frame_no += 1

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("out_dir required")
		quit(2)
		return
	out_dir = args[0]
	if args.size() > 1:
		heading_deg = float(args[1])
	if args.size() > 2:
		variant = args[2]
	DirAccess.make_dir_recursive_absolute(out_dir)
	preload("res://tests/test_saves.gd").isolate("qi_ingame_preview_%d" % OS.get_process_id())
	game = preload("res://Main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process(false)
	game.transition = null
	game.pc_title_art.visible = false
	# 经典单屏房间（枯骨祭坛，主题 2），渲染快、不依赖 HD-2D 洞窟
	game.run.start(4567, 6)
	game.run.meta.persist = false
	var run: Run = game.run
	run.enemies.clear()
	run.bullets.clear()
	run.waves.clear()
	run.hazards.clear()
	var aim_angle := deg_to_rad(heading_deg)
	var direction := Vector2.from_angle(aim_angle)
	# 从房间起手一侧开始，给剑气留出整段飞行距离（经典房间 21×12 格，38px/格）
	if variant == "dragon":
		run.player.branch = Run.BRANCH_DRAGON
		run.player.level = 1
	if absf(direction.x) >= absf(direction.y):
		run.player.pos = Dungeon.CENTER - Vector2(signf(direction.x) * 330.0, 0.0)
	else:
		run.player.pos = Dungeon.CENTER - Vector2(0.0, signf(direction.y) * 150.0)
	run.player.hp = run.player.max_hp
	run.player.aim = aim_angle
	run.player.move_dir = direction
	run.player.last_attack = run.time
	run.player.next_move = 2
	# 两个不动的木桩：一个在剑气路径上作命中/伤害数字参照，一个在侧边
	var side := direction.orthogonal()
	for at in [run.player.pos + direction * 300.0 + side * 6.0, run.player.pos + side * 105.0 - direction * 30.0]:
		var enemy := Run.Enemy.new()
		enemy.type = Run.EnemyType.CORPSE
		enemy.hp = 99999.0
		enemy.max_hp = 99999.0
		enemy.pos = at
		enemy.damage = 0.0
		enemy.contact = 0.0
		enemy.speed = 0.0
		run.enemies.append(enemy)
	var aim_point: Vector2 = run.player.pos + direction * 240.0
	game.battlefield.armed_motion_enabled = true
	game.battlefield.player_motion_heading = aim_angle
	game.battlefield.player_facing_row = game.battlefield._facing_row(aim_angle)
	game.battlefield.update_walk_animation(-1)
	for i in 4:
		await process_frame
		game.battlefield.refresh(STEP)
	print("READY view=%s cavern=%s theme=%d player=%s enemies=%d variant=%s" % [
		str(root.get_texture().get_image().get_size()), str(game.battlefield.cavern != null), run.dungeon.theme, str(run.player.pos), run.enemies.size(), variant])
	for i in PRE_IDLE:
		await _advance(run, aim_point, aim_angle, false, false, "idle_pre", "pre")
	if variant == "charged":
		# 按住蓄力到满（1.0s = 30 tick），再多握 2 tick 保证满蓄，然后松手释放
		for i in 32:
			await _advance(run, aim_point, aim_angle, false, true, "charge", "charging")
		for k in 60:
			await _advance(run, aim_point, aim_angle, false, false, "cast", "charged_release k=%02d" % k)
			if not run.swing.active and run.waves.is_empty() and k > 12:
				break
	else:
		# 第三式「剑气·大劈」：首帧按下攻击，之后看真实挥砍 → 出剑气 → 飞行
		for k in 70:
			await _advance(run, aim_point, aim_angle, k == 0, false, "cast", "attack k=%02d" % k)
			if k > 20 and not run.swing.active and run.waves.is_empty():
				break
	for i in POST_IDLE:
		await _advance(run, aim_point, aim_angle, false, false, "idle_post", "post")
	var f := FileAccess.open(out_dir + "/log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	print("DONE frames=%d dir=%s" % [frame_no, out_dir])
	quit(0)
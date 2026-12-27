extends SceneTree
## 葬刀蛛实战演示：真实规则，主角由脚本操作，只把血调厚。需要 Spine 运行库（docs/spine-runtime.md）。
## Godot --path Godot --resolution 960x600 --fixed-fps 60 [--write-movie 出.avi] --script res://tests/spider_reaper_show.gd -- [--from=0] [--to=7] [--shots=目录] [--play]
## --play：不跑脚本，自己拿键鼠打一场（打完或按 Esc 走游戏原来的流程）

const Main = preload("res://Main.tscn")
const Run = preload("res://run.gd")
const Data = preload("res://data_registry.gd")
## [标题, 秒数, 招式, 主角相对 Boss 的（前, 右）骨架单位, 朝向, 二阶段, 主角怎么办]
const ACTS := [
	["横向剪切：前方 180°", 2.4, "scissor", Vector2(34, 6), 1, false, "stand"],
	["右爪前刺 → 向左横扫 90°", 2.3, "thrust_sweep_R", Vector2(52, -4), 0, false, "stand"],
	["左爪前刺 → 向右横扫 90°", 2.3, "thrust_sweep_L", Vector2(52, 4), 3, false, "stand"],
	["远程：跃起扑来，落地接 180° 横剪", 2.9, "leap_scissor", Vector2(88, 0), 1, false, "stand"],
	["跃斩：绕到背后躲开", 2.9, "leap_scissor", Vector2(88, 0), 4, false, "behind"],
	["半血：双爪渗毒", 2.8, "phase2_enter", Vector2(60, 10), 2, false, "stand"],
	["二阶段跃斩：快 1.2 倍、带毒", 2.5, "p2_leap_scissor", Vector2(88, 0), 7, true, "stand"],
	["投技：钉住 → 左爪三连 → 甩飞", 4.4, "grab_thrust", Vector2(50, 0), 1, true, "stand"],
	["投技被躲开：刀卡住，反击窗口", 2.6, "grab_thrust", Vector2(50, 0), 5, true, "dodge"],
	["自由对打", 24.0, "", Vector2(80, 0), 1, false, "fight"]]

var game: Node
var run: Run
var boss: Run.Enemy
var label := Label.new()
var act := -1
var left := 0.0
var clock := 0.0
var going := false
var last := ACTS.size()
var shots := ""
var frame := 0
var playing := false
var slow := PackedFloat32Array()


func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
	preload("res://tests/test_saves.gd").isolate("spider_reaper_show")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--from="): act = int(arg.trim_prefix("--from=")) - 1
		elif arg.begins_with("--to="): last = int(arg.trim_prefix("--to="))
		elif arg.begins_with("--shots="): shots = arg.trim_prefix("--shots=")
		elif arg == "--play": playing = true
	if not ReaperTroop.supported():
		print("没有 Spine 运行库，见 docs/spine-runtime.md")
	game = Main.instantiate()
	root.add_child(game)
	ReaperTroop.preload_bones()
	for i in 90:
		await process_frame
	run = game.run
	run.meta.persist = false
	run.start(5, 1)
	run.ui_confirm_latch = false
	var room := range(run.dungeon.rooms.size()).filter(func(i: int) -> bool: return run.dungeon.rooms[i].kind == run.Dungeon.Kind.FIGHT)
	run._enter_room(room[0], run.dungeon.center(room[0]))
	run.enemies.clear()
	run.dungeon.rooms[run.dungeon.index].cleared = true
	if playing:
		var gate: int = run.dungeon.gate               # 和正常流程一样：第 1 层守关房，从门口进，3 点血
		var side: Vector2i = run.dungeon.rooms[run.dungeon.rooms[gate].links[0]].cell - run.dungeon.rooms[gate].cell
		run.dungeon.enter(gate)
		run._enter_room(gate, run.dungeon.door_bounds(side).get_center() - Vector2(side) * 60.0)
		return
	game.set_physics_process(false)
	var layer := CanvasLayer.new()
	layer.layer = 120
	root.add_child(layer)
	label.position = Vector2(110, 556)
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)
	_next()
	going = true


func _spawn(at: Vector2, octant: int) -> void:
	run.enemies.clear()
	boss = run.spawn_enemy(Data.enemy_index("spider_reaper") as Run.EnemyType, run.dungeon.center())
	boss.display_name = Data.enemy(boss.type).name
	boss.charge_angle = wrapf(octant * PI / 4.0, -PI, PI)
	var spec := ReaperAi.spec_of(boss)
	var gap := ReaperAi.to_map(at.rotated(boss.charge_angle) * spec.scale, spec)
	boss.pos -= gap * 0.5
	run.player.pos = boss.pos + gap


func _next() -> bool:
	act += 1
	if act >= last:
		return false
	var spec: Array = ACTS[act]
	left = spec[1]
	clock = 0.0
	label.text = spec[0]
	run.player.ailments.clear()
	run.player.held = false
	run.player.input_lock = 0.0
	_spawn(spec[3], spec[4])
	if spec[5]:
		boss.raged = true
		boss.hp = boss.max_hp * 0.48
	boss.shoot = 0.25
	return true


func _physics_process(dt: float) -> bool:
	if not going:
		return false
	left -= dt
	clock += dt
	frame += 1
	if left <= 0.0:
		return not _next()
	var spec: Array = ACTS[act]
	var p := run.player
	p.max_hp = 6.0
	p.hp = maxf(p.hp, 3.0)
	run.mode = Run.Mode.PLAY
	if spec[2] != "":
		if clock >= 0.3 and clock - dt < 0.3:
			if spec[2] == "phase2_enter":
				boss.hp = boss.max_hp * 0.49
				boss.raged = true
			for i in ReaperAi.spec_of(boss).attacks.size():
				if str(spec[2]).contains(ReaperAi.spec_of(boss).attacks[i].act):
					boss.attack = i
			ReaperAi._enter(boss, spec[2])
		elif boss.phase == 0:
			boss.shoot = 9.0
			boss.speed = 0.0
	var move := Vector2.ZERO
	var hit := false
	var dash := false
	var away := boss.pos - p.pos
	match spec[6]:
		"behind":
			var up := ReaperAi.time_of("leap_scissor", "leap")
			var over := ReaperAi.time_of("leap_scissor", "hit_off")
			if boss.act == "leap_scissor" and boss.act_age > up - 0.06 and boss.act_age < over:
				move = (boss.leap_to + (boss.leap_to - boss.leap_from).normalized() * -120.0 + Vector2(0, 60) - p.pos)
				dash = boss.act_age > up and boss.act_age < up + 0.08
			hit = boss.act_age > over + 0.05 and away.length() < 95.0
			if boss.act_age > over and away.length() > 85.0: move = away
		"dodge":
			dash = boss.act == "grab_thrust" and boss.act_age > ReaperAi.time_of("grab_thrust", "hit_on") - 0.05
			if boss.act == "grab_thrust" and boss.act_age > ReaperAi.time_of("grab_thrust", "hit_on") - 0.09: move = away.orthogonal()
			if boss.act == "grab_miss":
				hit = away.length() < 95.0
				move = Vector2.ZERO if hit else away
		"fight":
			var danger := boss.phase != 0 and boss.act_age > 0.28 and boss.act_age < 0.9
			move = away.orthogonal() - away * 0.4 if danger else (away if away.length() > 80.0 else Vector2.ZERO)
			dash = danger and frame % 50 == 0
			hit = away.length() < 95.0 and not danger
			if clock > 9.0 and not boss.raged: boss.hp = minf(boss.hp, boss.max_hp * 0.49)
			if clock > 21.0: boss.hp = minf(boss.hp, 6.0)
	run.tick(game.combat_feedback.advance(dt), move.normalized(), boss.pos, hit, false, false, false, false, 0, dash)
	if shots != "" and frame % 6 == 0:
		_shoot()
	return false


func _shoot() -> void:
	var tag := "%s/%02d_%05.2f.png" % [shots, act, clock]
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(tag)

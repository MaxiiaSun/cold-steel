extends SceneTree
## 负岳蛛实战演示：真实规则，主角由脚本操作，只把血调厚。需要 Spine 运行库（docs/spine-runtime.md）。
## Godot --path Godot --resolution 960x600 --fixed-fps 60 [--write-movie 出.avi] --script res://tests/spider_colossus_show.gd -- [--from=0] [--to=8] [--shots=目录] [--play]
## --play：不跑脚本，自己拿键鼠打一场

const Main = preload("res://Main.tscn")
const Run = preload("res://run.gd")
const Data = preload("res://data_registry.gd")
## [标题, 秒数, 第一段动作, 主角离 Boss（右, 下）地图像素, 朝第几个方向, 二阶段, 主角怎么办, 先破哪个部位]
const ACTS := [
	["走路和转身：慢、沉", 6.0, "", Vector2(-280, -90), 0, false, "circle", ""],
	["冲锋：0.35 秒定死目标，之后留 0.8 秒跑开", 3.4, "charge_windup", Vector2(300, -70), 0, false, "flee", ""],
	["冲锋：撞穿路上的石头", 3.4, "charge_windup", Vector2(300, 0), 0, false, "stand", "wall"],
	["冲锋：站着不动，冲到就震", 3.4, "charge_windup", Vector2(-300, -60), 4, false, "stand", ""],
	["投石：落地炸开 → 接冲锋", 6.4, "rock_throw", Vector2(290, -80), 0, false, "side", ""],
	["跃击震地：天花板落石，预警圈铺满时落地", 7.0, "quake_leap", Vector2(-230, -90), 1, false, "circle", ""],
	["打碎右臂：只碎这一块 → 僵直 4.5 秒 → 石头一块块长回来", 9.0, "break", Vector2(140, -50), 7, false, "stand", "arm_r"],
	["打碎腹部：身形小一圈，石刺一起碎", 9.0, "break", Vector2(-150, -40), 0, false, "stand", "abdomen"],
	["四成血：憋劲 1.9 秒，把石头全炸开（跑出圈）", 4.8, "rage", Vector2(110, -50), 7, false, "away", ""],
	["炸开时没跑远", 3.6, "rage", Vector2(110, -50), 7, false, "stand", ""],
	["遁地：只探出头和前爪，连咬三口再爬出来", 10.6, "burrow_in", Vector2(120, -40), 0, true, "stand", ""],
	["遁地：远处破土跃击", 4.6, "burrow_in", Vector2(330, -40), 0, true, "stand", ""],
	["地下挨致命一击：留一口气，爬出来再死", 8.5, "burrow_in", Vector2(120, -40), 0, true, "kill", ""],
	["蜕壳后：走路、转身和葬刀蛛一样快", 6.0, "", Vector2(-280, -90), 0, true, "circle", ""],
	["蜕壳后：冲锋再快 1.2 倍", 3.2, "charge_windup", Vector2(300, -70), 0, true, "flee", ""],
	["自由对打", 30.0, "", Vector2(260, 40), 1, false, "fight", ""]]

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
var told := ""


func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
	preload("res://tests/test_saves.gd").isolate("spider_colossus_show")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--from="): act = int(arg.trim_prefix("--from=")) - 1
		elif arg.begins_with("--to="): last = int(arg.trim_prefix("--to="))
		elif arg.begins_with("--shots="): shots = arg.trim_prefix("--shots=")
		elif arg == "--play": playing = true
	if not ReaperTroop.supported():
		print("没有 Spine 运行库，见 docs/spine-runtime.md")
	game = Main.instantiate()
	root.add_child(game)
	ReaperTroop.preload_bones("spider_colossus")
	for i in 90:
		await process_frame
	run = game.run
	run.meta.persist = false
	run.start(5, 1)
	run.ui_confirm_latch = false
	var gate: int = run.dungeon.gate                   # 借第 1 层的守关房：地方够大
	run._enter_room(gate, run.dungeon.center(gate))
	run.enemies.clear()
	run.banner_time = 0.0
	if playing:
		_spawn(Vector2(240, 60), 1)
		boss.shoot = 1.5
		return
	run.dungeon.rooms[run.dungeon.index].cleared = true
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


func _spawn(gap: Vector2, octant: int) -> void:
	run.enemies.clear()
	run.rocks.clear()
	boss = run.spawn_enemy(Data.enemy_index("spider_colossus") as Run.EnemyType, run.dungeon.center())
	boss.display_name = Data.enemy(boss.type).name
	boss.charge_angle = wrapf(octant * PI / 4.0, -PI, PI)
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
	run.player.input_lock = 0.0
	_spawn(spec[3], spec[4])
	if spec[7] == "wall":                              # 找一处中间夹着岩块的地方
		for i in 6000:
			var from := run.dungeon.center() + Vector2(randf_range(-420, 420), randf_range(-260, 260))
			var to := from + Vector2(300 * (1 if i % 2 else -1), randf_range(-60, 60))
			var middle := from.lerp(to, 0.5)
			if not run.dungeon.blocks_circle(from, boss.radius) and not run.dungeon.blocks_circle(to, boss.radius) and run.dungeon.blocks_circle(middle, 4.0):
				boss.pos = from
				run.player.pos = to
				boss.charge_angle = 0.0 if to.x > from.x else PI
				break
	if spec[5]:
		boss.raged = true
		boss.hp = boss.max_hp * 0.35
		for part: String in boss.armor:
			boss.armor[part] = 0.0
	boss.shoot = 0.25 if spec[6] == "fight" else 99.0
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
	if clock >= 0.4 and clock - dt < 0.4:
		match spec[2]:
			"": pass
			"rage": boss.hp = boss.max_hp * 0.39
			"break":
				for zone: Dictionary in ReaperAi.spec_of(boss).hitzones:
					if zone.id == spec[7]:
						run.damage_enemy(boss, boss.armor[zone.id] * 0.7, Vector2.UP, false, false, true, ColossusAi.zone_now(boss, zone, boss.pos))
			_:
				if spec[2] == "charge_windup":
					boss.attack = 0
				ColossusAi._enter(boss, spec[2])
	if spec[2] == "break" and clock >= 1.4 and clock - dt < 1.4:
		for zone: Dictionary in ReaperAi.spec_of(boss).hitzones:
			if zone.id == spec[7]:
				run.damage_enemy(boss, 999.0, Vector2.UP, false, false, true, ColossusAi.zone_now(boss, zone, boss.pos))
	if spec[6] == "fight" and boss.act != told:
		told = boss.act
		print("%5.1f %s 血 %.0f 石甲 %s" % [clock, told if told != "" else "走位", boss.hp, boss.armor.values().map(func(v: float) -> int: return roundi(v))])
	if spec[6] == "kill" and boss.act == "burrow_bite" and boss.act_age > 1.05 and boss.hp > 1.0:
		run.damage_enemy(boss, 99999.0, Vector2.UP, false)
	var away := boss.pos - p.pos
	var move := Vector2.ZERO
	var hit := false
	var dash := false
	match spec[6]:
		"circle": move = away.orthogonal() * (0.55 if act == 0 else 1.0)
		"side": move = Vector2(0, 1) if boss.act == "rock_throw" and boss.act_age > 1.45 or boss.act == "charge_windup" and boss.act_age < 0.3 else Vector2.ZERO
		"flee": move = away.orthogonal() if boss.act.begins_with("charge") and boss.act_age > 0.35 or boss.act == "charge_run" else Vector2.ZERO
		"away": move = -away * Vector2(1.0, 0.3) if boss.act == "shed" and not boss.raged else Vector2.ZERO
		"fight":
			var danger := boss.act in ["charge_windup", "charge_run", "shed", "quake_leap", "burrow_in", "burrow_bite", "burrow_leap"] or run.rocks.size() > 0
			move = away.orthogonal() - away * 0.3 if danger else (away if away.length() > 85.0 else Vector2.ZERO)
			dash = danger and frame % 60 == 0
			hit = away.length() < 100.0 and not danger
			if clock > 14.0 and not boss.raged: boss.hp = minf(boss.hp, boss.max_hp * 0.39)
			if clock > 26.0: boss.hp = minf(boss.hp, 6.0)
	run.tick(game.combat_feedback.advance(dt), move.normalized(), boss.pos, hit, false, false, false, false, 0, dash)
	if shots != "" and frame % 6 == 0:
		_shoot()
	return false


func _shoot() -> void:
	var tag := "%s/%02d_%05.2f.png" % [shots, act, clock]
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(tag)

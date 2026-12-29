extends SceneTree
## 葬刀蛛画面的衔接测试，要开窗口、要 Spine 运行库。
## Godot --path Godot --resolution 960x600 --fixed-fps 60 --script res://tests/spider_reaper_view_test.gd [-- --shots=目录]

const Main = preload("res://Main.tscn")
const Data = preload("res://data_registry.gd")
const DT := 1.0 / 60.0
var failed := 0
var run
var boss
var show
var troop
var shots := ""


func _initialize() -> void:
	call_deferred("_go")


func _check(ok: bool, text: String) -> void:
	if not ok:
		failed += 1
		push_error(text)
		print("失败 ", text)


## 走一帧：不跑规则，只推进时间，让画面跟上
func _frame(tag := "") -> void:
	run.mode = run.Mode.PLAY
	run.time += DT
	if boss.act != "":
		boss.act_age += DT
	boss.hurt = maxf(0.0, boss.hurt - DT)
	await process_frame
	if shots != "" and tag != "":
		await RenderingServer.frame_post_draw
		show.outer.get_texture().get_image().save_png("%s/%s.png" % [shots, tag])


func _go() -> void:
	preload("res://tests/test_saves.gd").isolate("spider_reaper_view_test")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="): shots = arg.trim_prefix("--shots=")
	if not ReaperTroop.supported():
		push_error("Use the desktop renderer with the Spine runtime")
		quit(1)
		return
	var game := Main.instantiate()
	root.add_child(game)
	ReaperTroop.preload_bones()
	for i in 90:
		await process_frame
	run = game.run
	run.meta.persist = false
	run.start(5, 1)
	run.ui_confirm_latch = false
	run.enemies.clear()
	game.set_physics_process(false)
	troop = game.battlefield.reapers
	boss = run.spawn_enemy(Data.enemy_index("spider_reaper"), run.dungeon.center())
	boss.charge_angle = 0.0
	run.player.pos = boss.pos + Vector2(200, 0)
	var since := Time.get_ticks_msec()                 # 骨架在线程里读，按真实时间等，不按帧数
	while show == null and Time.get_ticks_msec() - since < 15000:
		await _frame()
		if troop.ready_for(boss):
			show = troop._shows[boss]
	for i in 20:
		await _frame()
	_check(show != null, "骨架没显示出来")
	if show == null:
		quit(1)
		return
	# 待机和出招时各转一次 180°
	for act in ["", "scissor"]:
		var goal := 4 if act == "" else 0
		boss.charge_angle = goal * PI / 4.0
		boss.act = act
		boss.act_age = 0.0
		var seen := [show.facing]
		for i in 24:
			await _frame("turn_%s_%02d" % [act, i])
			if show.facing != seen[-1]:
				_check(absi(posmod(show.facing - seen[-1] + 4, 8) - 4) == 1, "转身跳了格：%d → %d" % [seen[-1], show.facing])
				seen.append(show.facing)
			var visible: Array = show.sprites.values().filter(func(s): return s.visible)
			_check(visible.size() == 1, "同时显示了 %d 副骨架" % visible.size())
			if show.facing == goal and act != "":
				_check(boss.act_age < 0.4, "转到位太晚")
		_check(seen.size() == 5 and seen[-1] == goal, "转 180° 应经过 5 个朝向，实际 %s" % str(seen))
	# 挨打：晃得出来，不超限，能停住
	boss.act = ""
	for i in 40:
		await _frame()
	boss.hurt = 0.22
	var peak := 0.0
	var bulge := 0.0
	var body: Object = show.sprites[show.view]
	var rest: float = body.call("get_global_bone_transform", "belly_tail").origin.x - body.call("get_global_bone_transform", "abdomen").origin.x
	for i in 60:
		await _frame()
		peak = maxf(peak, absf(show.lean.x))
		bulge = maxf(bulge, absf(body.call("get_global_bone_transform", "belly_tail").origin.x - body.call("get_global_bone_transform", "abdomen").origin.x - rest))
	_check(peak > 0.02 and peak <= ReaperTroop.LEAN + 0.001, "挨打晃动幅度 %.3f" % peak)
	_check(absf(show.lean.x) < 0.006 and absf(show.lean.y) < 0.006, "一秒后还没停稳 %s" % show.lean)
	_check(bulge > 3.0 and bulge < 14.0, "挨打时肚子偏了 %.1f 像素" % bulge)
	for i in 60:                                       # 晃动不能越积越多
		await _frame()
	var after: float = body.call("get_global_bone_transform", "belly_tail").origin.x - body.call("get_global_bone_transform", "abdomen").origin.x
	_check(absf(after - rest) < 1.5, "肚子没有回到原位，差 %.1f 像素" % (after - rest))
	# 每一招都从头播到尾：没有坏姿势
	for act: String in Data.spider_boss().moves:
		boss.act = act
		boss.act_age = 0.0
		for i in 20:
			boss.act_age = Data.spider_boss().moves[act].seconds * i / 20.0
			await _frame()
		var where: Transform2D = show.sprites[show.view].call("get_global_bone_transform", "body")
		_check(where.origin.is_finite(), "%s 姿势无效" % act)
	print("葬刀蛛画面：失败 %d，挨打最大晃动 %.3f，肚子偏 %.1f 像素" % [failed, peak, bulge])
	quit(1 if failed else 0)

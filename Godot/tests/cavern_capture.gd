extends SceneTree
## 蛛巢大房间截图自检：按种子开局，逐间进房截图，并量帧时间。
## Godot --path Godot --resolution 1600x1000 --script res://tests/cavern_capture.gd -- <输出目录> [--seed=7] [--rooms=0,1] [--spots] [--find=nests,column] [--floor=4] [--at=0,13;0,4]
## --find：不带界面和怪物，逐个走到巢（nests）、卵（eggs）或某种摆件跟前拍近景，每种每间房最多两张。--floor：第几层；--at：再站到离房间中心这几格的地方各拍一张

const Main = preload("res://Main.tscn")
const Run = preload("res://run.gd")
const Dungeon = preload("res://dungeon.gd")

var game: Node


func _initialize() -> void:
	call_deferred("_go")


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)


func _go() -> void:
	preload("res://tests/test_saves.gd").isolate("cavern_capture")
	var out := "user://"
	var seed_value := 7
	var only := []
	var spots := false
	var find := PackedStringArray()
	var floor_number := 1
	var stands := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed_value = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--rooms="):
			only = Array(arg.trim_prefix("--rooms=").split(",")).map(func(s: String) -> int: return int(s))
		elif arg.begins_with("--find="):
			find = arg.trim_prefix("--find=").split(",")
		elif arg.begins_with("--floor="):
			floor_number = int(arg.trim_prefix("--floor="))
		elif arg.begins_with("--at="):
			stands = arg.trim_prefix("--at=").split(";")
		elif arg == "--spots":
			spots = true
		elif not arg.begins_with("--"):
			out = arg
	game = Main.instantiate()
	root.add_child(game)
	await _wait(3)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	game.set_physics_process(false)
	var run: Run = game.run
	run.meta.persist = false
	run.start(seed_value)
	if floor_number > 1:
		run._start_floor(floor_number - 1)
	run.ui_confirm_latch = false
	for i in run.dungeon.rooms.size():
		if not only.is_empty() and not i in only:
			continue
		run.dungeon.rooms[i].spawned = false
		run.dungeon.rooms[i].pickups.clear()
		var t0 := Time.get_ticks_usec()
		run._enter_room(i, run.dungeon.center(i) + Vector2(0, 70))
		var logic := Time.get_ticks_usec() - t0
		if run.mode == Run.Mode.EVENT:
			run.mode = Run.Mode.PLAY
		if not find.is_empty():
			await _close_ups(run, find, "%s/s%d_r%d" % [out, seed_value, i])
			continue
		game.battlefield.update_walk_animation(-1)
		t0 = Time.get_ticks_usec()
		game.battlefield.refresh(0.016)
		var build := Time.get_ticks_usec() - t0
		await _wait(40)
		t0 = Time.get_ticks_usec()
		await _wait(60)
		var frame := (Time.get_ticks_usec() - t0) / 60000.0
		var layout := run.dungeon.layout
		print("room %d kind=%d %s size=%s floor=%d enemies=%d solids=%d eggs=%d decor=%d logic=%.1fms build=%.1fms frame=%.1fms gpu=%.1fms" % [i, run.dungeon.rooms[i].kind,
			layout.shape, layout.size, layout.floor_cells, run.enemies.size(), layout.obstacles.size(), run.dungeon.rooms[i].eggs.size(), layout.decor.size(),
			logic / 1000.0, build / 1000.0, frame, RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())])
		await _shot("%s/s%d_r%d.png" % [out, seed_value, i])
		for n in stands.size():
			var step := stands[n].split_floats(",")
			run.player.pos = run.dungeon.center() + Vector2(step[0], step[1]) * Dungeon.TILE_SIZE
			await _wait(75)
			await _shot("%s/s%d_f%d_at%d.png" % [out, seed_value, floor_number, n])
		if spots:                                 # 四角和各扇门口
			var at := 0
			for direction: Vector2i in Dungeon.DIRECTIONS:
				if run.dungeon.neighbor_in(direction) < 0:
					continue
				run.player.pos = run.dungeon.door_bounds(direction).get_center() - Vector2(direction) * 60.0
				await _wait(70)
				await _shot("%s/s%d_r%d_d%d.png" % [out, seed_value, i, at])
				at += 1
	quit()


func _close_ups(run: Run, find: PackedStringArray, path: String) -> void:
	run.enemies.clear()
	game.hud.visible = false
	var layout := run.dungeon.layout
	for kind in find:
		var spots: Array[Vector2] = []
		if kind == "nests":
			spots.assign(layout.nests)
		elif kind == "eggs":
			for egg in run.dungeon.rooms[run.dungeon.index].eggs:
				spots.append((egg.pos - Dungeon.ORIGIN) / Dungeon.TILE_SIZE)
		for ob in layout.obstacles:
			if ob.kind == kind:
				spots.append(Vector2(ob.area.position) + Vector2(ob.area.size) * 0.5)
		for item in layout.decor:
			if item.kind == kind:
				spots.append(item.pos)
		for n in mini(2, spots.size()):
			run.player.pos = Dungeon.ORIGIN + (spots[n] + Vector2(0.0, 1.9)) * Dungeon.TILE_SIZE
			await _wait(50)
			await _shot("%s_%s%d.png" % [path, kind, n])

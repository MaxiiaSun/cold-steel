extends SceneTree
const Run = preload("res://run.gd")
const Dungeon = preload("res://dungeon.gd")
func _initialize() -> void:
	call_deferred("_go")
func _go() -> void:
	preload("res://tests/test_saves.gd").isolate("qi_spot_%d" % OS.get_process_id())
	var game = preload("res://Main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false); game.set_physics_process(false)
	game.run.start(4567, 1)
	var run: Run = game.run
	var layout = run.dungeon.layout
	var sz: Vector2i = layout.size
	var dirs := [Vector2(1,0), Vector2(1,1).normalized(), Vector2(0,1), Vector2(-1,1).normalized(), Vector2(-1,0), Vector2(-1,-1).normalized(), Vector2(0,-1), Vector2(1,-1).normalized()]
	var best := []
	var floor := func(gx: int, gy: int) -> bool:
		return gx >= 0 and gy >= 0 and gx < sz.x and gy < sz.y and layout.floor_mask[gy * sz.x + gx] == 1
	for gy in range(1, sz.y - 1):
		for gx in range(1, sz.x - 1):
			if not floor.call(gx, gy): continue
			var mn := 1e9
			for d in dirs:
				var dist := 0.0
				var x := float(gx) + 0.5; var y := float(gy) + 0.5
				var cx := x; var cy := y
				for step in 80:
					x += d.x; y += d.y
					if not floor.call(int(floor(x)), int(floor(y))):
						break
					dist += 1.0
				mn = minf(mn, dist)
			best.append([mn, gx, gy])
	best.sort_custom(func(a, b): return a[0] > b[0])
	print("SIZE=", sz, " player cell=", (run.player.pos - Dungeon.ORIGIN) / 38.0)
	for i in mini(12, best.size()):
		var b = best[i]
		var mp := Dungeon.ORIGIN + (Vector2(b[1], b[2]) + Vector2(0.5, 0.5)) * 38.0
		print("spot min_tiles=%.1f (%.0fpx) cell=(%d,%d) map=%s" % [b[0], b[0] * 38.0, b[1], b[2], str(mp)])
	quit(0)

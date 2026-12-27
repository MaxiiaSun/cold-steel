extends SceneTree
## 找蛛巢深渊第 1 层（seed 4567）里八向都有足够净空、适合采集剑气预览的位置（无渲染，headless 跑）

const Run = preload("res://run.gd")


func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
	preload("res://tests/test_saves.gd").isolate("qi_room_probe_%d" % OS.get_process_id())
	var run: Run = Run.new()
	run.start(4567, 1)
	var dg = run.dungeon
	var bounds: Rect2 = dg.bounds()
	print("bounds=", bounds)
	var ts: float = dg.TILE_SIZE
	# 清空房间里会挡路的东西：只按地砖算
	var best: Array = []
	var y: float = bounds.position.y + 90.0
	while y < bounds.end.y - 90.0:
		var x: float = bounds.position.x + 90.0
		while x < bounds.end.x - 90.0:
			var p := Vector2(x, y)
			if not _open(dg, p, 14.0):
				x += 19.0
				continue
			var score := 9999.0
			var score_n := 9999.0
			for k in 8:
				var ang := deg_to_rad(45.0 * k)
				score = minf(score, _reach(dg, p, ang, 1.65))
				score_n = minf(score_n, _reach(dg, p, ang, 1.0))
			best.append([score + score_n * 0.4, p, score, score_n])
			x += 19.0
		y += 19.0
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for i in mini(12, best.size()):
		print("SCORE %.1f  pos=%s  charged_min=%.0f  normal_min=%.0f" % [best[i][0], str(best[i][1]), best[i][2], best[i][3]])
	quit(0)


func _open(dg, p: Vector2, r: float) -> bool:
	return not dg.blocks_circle(p, r)


## 从 p 朝 ang 放满蓄剑气（width 1.65）能飞多远才碰到实心墙（按刀弧整体轮廓：±1.22rad、1.3R）
func _reach(dg, p: Vector2, ang: float, width: float) -> float:
	var radius: float = 44.0 * width
	var span: float = 1.22
	var dirv := Vector2.from_angle(ang)
	var d := 0.0
	while d < 260.0:
		var pos: Vector2 = p + dirv * d
		var center: Vector2 = pos - dirv * radius * 0.84
		for rr in [radius * 1.3, radius * 1.15, radius, radius - 19.0 * 1.5]:
			for i in 17:
				var axis := Vector2.from_angle(ang - span + 2.0 * span * float(i) / 16.0)
				if dg.solid(dg.cell_at(center + axis * rr)):
					return d
		d += 4.0
	return 260.0
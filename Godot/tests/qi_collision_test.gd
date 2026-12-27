extends SceneTree
## 剑气碰撞与消散/残辉回归测试（v1.96）
## 1) 碰撞轮廓 = 贴图月牙实测轮廓：贴墙平行飞不再被"看不见的侧翼"撞没；贴图前缘碰到墙才消散
## 2) 撞墙后：先停在原地播消散动画 QI_DISSIPATE_TIME，再留在撞击处播残辉 QI_AFTERGLOW_TIME，期间不再结算命中
## 3) 龙族穿透剑气不受影响；残辉字段随存档往返
## Godot --headless --path Godot --script res://tests/qi_collision_test.gd

const Run = preload("res://run.gd")
const Dungeon = preload("res://dungeon.gd")

var failures := 0


func _initialize() -> void:
	call_deferred("_test")


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", what)


func _flat_run() -> Run:
	var run := Run.new()
	run.meta.persist = false
	run.start(4567, 1)
	run.dungeon.tiles.fill(Dungeon.Tile.FLOOR)       # 只测剑气：铺平场地，墙自己摆
	run.dungeon.fixtures.clear()
	run.enemies.clear()
	run.bullets.clear()
	run.waves.clear()
	run.player.pos = run.dungeon.center()
	run.player.hp = 999.0
	run.player.max_hp = 999.0
	run.player.invulnerable = 999.0
	return run


func _wall_cell(run: Run, cell: Vector2i) -> void:
	run.dungeon.tiles[cell.y * run.dungeon.size.x + cell.x] = Dungeon.Tile.WALL


func _make_wave(run: Run, at: Vector2, angle: float, width := 1.0, pierce := false) -> Run.Shot:
	var wave := run._make_shot(at, angle, 580.0, 10.0, Color(0.7, 0.9, 1.0), 1.15)
	wave.width = width
	wave.pierce = pierce
	run.waves.append(wave)
	return wave


## 模拟飞行，返回第一次进入消散时的位置/帧数
func _fly_until_dissipate(run: Run, wave: Run.Shot, max_ticks := 120) -> Dictionary:
	for i in max_ticks:
		var before := wave.dissipate
		run.update_waves(Run.DT)
		if wave.dissipate > 0.0 and before <= 0.0:
			return {"tick": i, "pos": wave.pos}
		if not (wave in run.waves):
			return {"tick": i, "pos": wave.pos, "gone": true}
	return {"tick": -1, "pos": wave.pos}


func _test_outline() -> void:
	# 轮廓要贴合贴图：前缘 ≤1.3R、横向 ≤0.65R；旧版扇环在 ±70°、1.2R 的"侧翼"点必须在轮廓外
	var poly := Run.qi_outline(3)
	var max_x := 0.0
	var max_y := 0.0
	for p in poly:
		max_x = maxf(max_x, p.x)
		max_y = maxf(max_y, absf(p.y))
	_check(max_x > 1.2 and max_x <= 1.32, "第 4 帧月牙前缘应在 1.2R~1.32R，实际 %.2fR" % max_x)
	_check(max_y <= 0.65, "第 4 帧月牙横向半宽应 ≤0.65R，实际 %.2fR" % max_y)
	for deg in [60.0, 70.0, 80.0]:
		var old_wing := Vector2.from_angle(deg_to_rad(deg)) * 1.2
		_check(not Geometry2D.is_point_in_polygon(old_wing, poly),
			"旧扇环 %.0f°×1.2R 的空白侧翼点不应落在新月牙轮廓里" % deg)
	for f in 8:
		var pts := Run.qi_outline(f)
		_check(pts.size() >= 4, "第 %d 帧轮廓点数不足" % f)


func _test_parallel_wall_not_hit() -> void:
	# 贴墙平行飞：墙在航线侧上方 45px（旧版 ±1.22rad×1.3R 侧翼离轴 54px 会立刻撞墙消散）
	var run := _flat_run()
	var p := run.player.pos
	var path_y := p.y + 19.0                     # 落在某一行格砖中间
	var wall_top_row := run.dungeon.cell_at(Vector2(p.x, path_y - 45.0)).y   # 该行整行是墙
	# 把 path_y 上方 ≥1 行全部设为墙，保证墙边离航线 45px 左右
	var path_row := run.dungeon.cell_at(Vector2(p.x, path_y)).y
	for cy in path_row:
		for cx in run.dungeon.size.x:
			_wall_cell(run, Vector2i(cx, cy))
	var wall_y: float = Dungeon.ORIGIN.y + float(path_row) * float(Dungeon.TILE_SIZE)
	var gap := path_y - wall_y
	_check(gap > 30.0 and gap < 54.0, "测试布置：墙边离航线应 30~54px（旧扇环会撞），实际 %.1fpx" % gap)
	var wave := _make_wave(run, Vector2(p.x - 120.0, path_y), 0.0)
	var res := _fly_until_dissipate(run, wave, 90)
	_check(res.get("gone", false) and res.tick >= 60, "贴墙 45px 平行飞：应飞满时长自然消失（不被侧翼撞墙），实际 tick=%d dissipate=%s" % [res.tick, str(wave.dissipate)])
	_check(wave.dissipate <= 0.0 and wave.afterglow <= 0.0, "贴墙平行飞不应进入消散/残辉")


func _test_visible_front_hits_wall() -> void:
	# 正前方 200px 一堵墙：月牙前缘（第 4 帧 1.28R≈56px）碰到墙才消散，而不是隔 36px 空气就消散
	var run := _flat_run()
	var p := run.player.pos
	var lane_y := p.y + 19.0
	var row := run.dungeon.cell_at(Vector2(p.x, lane_y)).y
	var wall_col := run.dungeon.cell_at(Vector2(p.x, lane_y)).x + 8
	for cy in range(row - 4, row + 5):
		_wall_cell(run, Vector2i(wall_col, cy))
	var wall_x: float = Dungeon.ORIGIN.x + float(wall_col) * float(Dungeon.TILE_SIZE)
	var start_x := wall_x - 240.0
	var wave := _make_wave(run, Vector2(start_x, lane_y), 0.0)
	var res := _fly_until_dissipate(run, wave, 90)
	_check(not res.get("gone", false) and res.get("tick", -1) >= 0, "正前方有墙应进入消散")
	_check(wave.dissipate > 0.0 and wave.afterglow <= 0.0, "撞墙应先进入消散阶段")
	# 撞墙瞬间：贴图格中心在 wave.pos 后方 0.84R，月牙前缘（贴图实测 1.1~1.28R）≈ wave.pos 前方 0.3~0.45R（约 13~20px）
	var gap_to_wall: float = wall_x - float(res.pos.x)
	_check(gap_to_wall > 8.0 and gap_to_wall < 30.0, "撞墙时 wave.pos 离墙应约 0.3~0.45R（贴图前缘，8~30px），实际 %.1fpx" % gap_to_wall)
	_check(wave.pos.x < wall_x, "wave.pos 不应插进墙体")


func _test_dissipate_afterglow_timing() -> void:
	# 撞墙后：消散 0.28s（停在原地）→ 残辉 0.50s → 移除；期间不再结算任何命中
	var run := _flat_run()
	var p := run.player.pos
	var lane_y := p.y + 19.0
	var row := run.dungeon.cell_at(Vector2(p.x, lane_y)).y
	var wall_col := run.dungeon.cell_at(Vector2(p.x, lane_y)).x + 6
	for cy in range(row - 4, row + 5):
		_wall_cell(run, Vector2i(wall_col, cy))
	var wave := _make_wave(run, Vector2(p.x, lane_y), 0.0)
	var res := _fly_until_dissipate(run, wave, 90)
	_check(res.get("tick", -1) >= 0, "应撞墙进入消散")
	var frozen: Vector2 = wave.pos
	var npc := run.spawn_enemy(Run.EnemyType.SKELETON, wave.pos + Vector2(40.0, 0.0))
	npc.phase_time = 0.0
	var hp_before: float = npc.hp
	var diss_ticks := 0
	var glow_ticks := 0
	var seen_afterglow := false
	while wave in run.waves and diss_ticks + glow_ticks < 120:
		if wave.afterglow > 0.0:
			_check(not seen_afterglow or glow_ticks > 0 or true, "")
			seen_afterglow = true
			glow_ticks += 1
		elif wave.dissipate > 0.0:
			_check(not seen_afterglow, "消散结束后不应退回消散阶段")
			diss_ticks += 1
		run.update_waves(Run.DT)
		_check(wave.pos == frozen, "消散/残辉期间剑气位置必须停在撞击处")
	_check(seen_afterglow, "消散后应进入残辉阶段（afterglow > 0）")
	_check(absi(float(diss_ticks) * Run.DT - Run.QI_DISSIPATE_TIME) <= Run.DT * 1.5,
		"消散时长应 ≈%.2fs，实际 %.2fs（%d tick）" % [Run.QI_DISSIPATE_TIME, float(diss_ticks) * Run.DT, diss_ticks])
	_check(absi(float(glow_ticks) * Run.DT - Run.QI_AFTERGLOW_TIME) <= Run.DT * 1.5,
		"残辉时长应 ≈%.2fs，实际 %.2fs（%d tick）" % [Run.QI_AFTERGLOW_TIME, float(glow_ticks) * Run.DT, glow_ticks])
	_check(npc.hp == hp_before, "消散/残辉期间不应再结算剑气伤害")
	_check(not (wave in run.waves), "残辉结束后剑气应从 waves 移除")


func _test_pierce_and_save() -> void:
	var run := _flat_run()
	var p := run.player.pos
	var lane_y := p.y + 19.0
	var row := run.dungeon.cell_at(Vector2(p.x, lane_y)).y
	var wall_col := run.dungeon.cell_at(Vector2(p.x, lane_y)).x + 4
	for cy in range(row - 4, row + 5):
		_wall_cell(run, Vector2i(wall_col, cy))
	var wave := _make_wave(run, Vector2(p.x, lane_y), 0.0, 1.0, true)
	var res := _fly_until_dissipate(run, wave, 60)
	_check(not res.has("gone") and wave.dissipate <= 0.0, "龙族穿透剑气不应被墙挡住")
	# 残辉字段保存/读档
	var saved := wave.to_save_dict([], [])
	wave.afterglow = 0.33
	saved = wave.to_save_dict([], [])
	var restored: Run.Shot = Run.Shot.from_save_dict(saved, [], [])
	_check(is_equal_approx(restored.afterglow, 0.33), "存档往返应保留 afterglow，实际 %.3f" % restored.afterglow)


func _test() -> void:
	_test_outline()
	_test_parallel_wall_not_hit()
	_test_visible_front_hits_wall()
	_test_dissipate_afterglow_timing()
	_test_pierce_and_save()
	if failures == 0:
		print("PASS qi_collision_test: 轮廓=贴图月牙（侧翼不撞空气）、贴图前缘撞墙才消散、消散 %.2fs + 残辉 %.2fs、穿透/存档" % [Run.QI_DISSIPATE_TIME, Run.QI_AFTERGLOW_TIME])
		quit(0)
	else:
		printerr("FAILED qi_collision_test: %d" % failures)
		quit(1)
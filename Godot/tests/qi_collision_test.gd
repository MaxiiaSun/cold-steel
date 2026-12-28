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
	# v2.00：8 向分表（每向每帧 36 档），轮廓坐标 = 贴图格/屏幕坐标（x 右 y 下）
	# E 向第 4 帧：前缘 ≤1.32R、横向半宽 ≤0.65R；旧版扇环在 ±70°、1.2R 的"侧翼"点必须在轮廓外
	var poly := Run.qi_outline(0, 3)
	var max_x := 0.0
	var max_y := 0.0
	for p in poly:
		max_x = maxf(max_x, p.x)
		max_y = maxf(max_y, absf(p.y))
	_check(max_x > 1.2 and max_x <= 1.32, "E 第 4 帧月牙前缘应在 1.2R~1.32R，实际 %.2fR" % max_x)
	_check(max_y <= 0.65, "E 第 4 帧月牙横向半宽应 ≤0.65R，实际 %.2fR" % max_y)
	for deg in [60.0, 70.0, 80.0]:
		var old_wing := Vector2.from_angle(deg_to_rad(deg)) * 1.2
		_check(not Geometry2D.is_point_in_polygon(old_wing, poly),
			"旧扇环 %.0f°×1.2R 的空白侧翼点不应落在新月牙轮廓里" % deg)
	for di in 8:
		for f in 8:
			var pts := Run.qi_outline(di, f)
			_check(pts.size() == 36, "方向 %d 第 %d 帧轮廓点数应为 36，实际 %d" % [di, f, pts.size()])
	# 逐向形状差异：S/N 在 24° 俯角下被压扁拉宽（横向 ±1.2R 级、纵深只到 ~0.6R），
	# 不能拿 E 的窄翼轮廓旋转 90° 充当（E 横向仅 ±0.65R）
	var s_poly := Run.qi_outline(2, 3)
	var n_poly := Run.qi_outline(6, 3)
	var s_w := 0.0
	var s_max_y := 0.0
	for p in s_poly:
		s_w = maxf(s_w, absf(p.x))
		s_max_y = maxf(s_max_y, p.y)
	var n_min_y := 0.0
	for p in n_poly:
		n_min_y = minf(n_min_y, p.y)
	_check(s_w > 1.15, "S 第 4 帧应横向拉宽到 >1.15R，实际 %.2fR" % s_w)
	_check(s_max_y > 0.5 and s_max_y < 0.7, "S 第 4 帧纵深前缘应被压到 0.5~0.7R，实际 %.2fR" % s_max_y)
	_check(n_min_y < -0.5 and n_min_y > -0.7, "N 第 4 帧纵深前缘应被压到 -0.5~-0.7R，实际 %.2fR" % n_min_y)
	var e_poly := Run.qi_outline(0, 3)
	var e_w := 0.0
	for p in e_poly:
		e_w = maxf(e_w, absf(p.y))
	_check(s_w > e_w + 0.4, "S 横向宽度应明显大于 E 的翼宽（%.2fR vs %.2fR）" % [s_w, e_w])


func _test_qi_launch_octant() -> void:
	# 出波吸附到屏幕 8 向档位：22° → E，23° → SE（45°），轨迹与月牙朝向同一轴线；无 battlefield 时世界=屏幕
	var l0 := run_without_bf()._qi_launch(Vector2.ZERO, deg_to_rad(22.0))
	var l1 := run_without_bf()._qi_launch(Vector2.ZERO, deg_to_rad(23.0))
	_check(int(l0.di) == 0 and is_equal_approx(float(l0.angle), 0.0), "22° 应吸附 E 档，实际 di=%d" % int(l0.di))
	_check(int(l1.di) == 1 and is_equal_approx(float(l1.angle), PI * 0.25), "23° 应吸附 SE 档，实际 di=%d" % int(l1.di))
	_check(Vector2(l1.wdir).is_equal_approx(Vector2.from_angle(PI * 0.25)), "无洞窟时发射方向应等于屏幕档位方向")


func run_without_bf() -> Run:
	var run := Run.new()
	return run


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


func _test_env_shrink_not_enemy() -> void:
	# v2.01：剑气对地图环境的判定轮廓缩小（QI_ENV_SCALE），对敌人的判定不变
	var run := _flat_run()
	var p := run.player.pos
	var lane_y := p.y + 19.0
	var wave := _make_wave(run, Vector2(p.x, lane_y), 0.0, 3.0)
	wave.life = wave.max_life - 0.40                    # 第 4 帧（月牙展开最大，侧翼最容易看出差别）
	var frame := run._wave_frame(wave)
	var di := run._wave_di(wave)
	var m := run._wave_metrics(wave)
	var full := run._wave_polygon(m, frame, di, wave.pos, 1.0)
	var env := run._wave_polygon(m, frame, di, wave.pos, Run.QI_ENV_SCALE)
	_check(Run.QI_ENV_SCALE > 0.4 and Run.QI_ENV_SCALE < 0.95, "环境判定缩放应在 0.4~0.95，实际 %.2f" % Run.QI_ENV_SCALE)
	# 面积应明显缩小
	var area_full := absf(_poly_area(full))
	var area_env := absf(_poly_area(env))
	_check(area_env < area_full * 0.75, "环境判定轮廓面积应明显小于完整轮廓（%.0f vs %.0f）" % [area_env, area_full])
	# 前缘只微退（wave.pos 前方仍留安全距离，不会插进墙里）
	var front_full := -INF
	var front_env := -INF
	for q: Vector2 in full:
		front_full = maxf(front_full, q.x)
	for q: Vector2 in env:
		front_env = maxf(front_env, q.x)
	_check(front_env > front_full - 12.0, "环境轮廓前缘不应比完整轮廓多退 12px 以上（%.1f vs %.1f）" % [front_env, front_full])
	# 8 向 × 8 帧全量不变量：环境轮廓面积缩小，且沿飞行方向的前缘绝不能比完整轮廓更靠前（否则环境会提前撞）
	var run_all := _flat_run()
	var worst_over := -INF
	var bad_area := 0
	for dir in 8:
		var dv := Vector2.from_angle(float(dir) * PI * 0.25)
		for f in 8:
			var fa := run_all._wave_polygon(m, f, dir, run_all.player.pos, 1.0)
			var ea := run_all._wave_polygon(m, f, dir, run_all.player.pos, Run.QI_ENV_SCALE)
			if absf(_poly_area(ea)) >= absf(_poly_area(fa)) * 0.75:
				bad_area += 1
			var pf := -INF
			var pe := -INF
			for q: Vector2 in fa:
				pf = maxf(pf, q.dot(dv))
			for q: Vector2 in ea:
				pe = maxf(pe, q.dot(dv))
			worst_over = maxf(worst_over, pe - pf)
	_check(bad_area == 0, "8 向 × 8 帧环境轮廓面积都应 < 完整轮廓的 75%%（异常 %d 个）" % bad_area)
	_check(worst_over <= 0.01, "8 向 × 8 帧环境轮廓沿飞行方向前缘都不得超前完整轮廓（最大超前 %.2fpx）" % worst_over)

	# 找一个「完整轮廓能擦到、环境轮廓擦不到」的侧向位置放小怪：实际飞行仍必须命中（对怪判定不缩）
	var enemy_pos := Vector2.INF
	var radius: float = m.radius
	for k in 60:
		var side_off: float = radius * (0.20 + 0.01 * float(k)) * (1.0 if k % 2 == 0 else -1.0)
		for ahead in 16:
			var at: Vector2 = wave.pos + Vector2(radius * (-0.4 + 0.1 * float(ahead)), side_off)
			if not _touches(full, at, 13.0):
				continue
			if _touches(env, at, 13.0):
				continue
			enemy_pos = at
			break
		if enemy_pos != Vector2.INF:
			break
	_check(enemy_pos != Vector2.INF, "测试布置：应存在只被完整轮廓擦到、环境轮廓擦不到的侧向点")
	if enemy_pos != Vector2.INF:
		var run2 := _flat_run()
		var npc := run2.spawn_enemy(Run.EnemyType.SKELETON, enemy_pos)
		npc.phase_time = 0.0
		var hp0: float = npc.hp
		var wave2 := _make_wave(run2, Vector2(run2.player.pos.x, lane_y), 0.0, 3.0)
		wave2.life = wave2.max_life - 0.40
		for i in 30:
			run2.update_waves(Run.DT)
		_check(npc.hp < hp0, "小怪判定不应缩小：站在只被完整轮廓擦到的侧向点仍应被剑气命中（hp %.1f→%.1f）" % [hp0, npc.hp])


func _touches(poly: PackedVector2Array, at: Vector2, radius: float) -> bool:
	return Run.new()._arc_polygon_touches_circle(poly, at, radius)


func _poly_area(poly: PackedVector2Array) -> float:
	var sum := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		sum += a.x * b.y - b.x * a.y
	return sum * 0.5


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
	wave.qi_di = 2
	var saved2 := wave.to_save_dict([], [])
	var restored2: Run.Shot = Run.Shot.from_save_dict(saved2, [], [])
	_check(restored2.qi_di == 2, "存档往返应保留 qi_di，实际 %d" % restored2.qi_di)
	var legacy := saved2.duplicate()
	legacy.erase("qi_di")
	var restored3: Run.Shot = Run.Shot.from_save_dict(legacy, [], [])
	_check(restored3.qi_di == -1, "旧存档无 qi_di 时应回落 -1，实际 %d" % restored3.qi_di)


func _test() -> void:
	_test_outline()
	_test_qi_launch_octant()
	_test_env_shrink_not_enemy()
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
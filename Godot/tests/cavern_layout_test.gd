extends SceneTree
## 蛛巢大房间：种子可复现、面积达标、每扇门都通、怪物和玩家不会刷进岩壁、存档能还原、旧存档照旧。
## Godot --headless --path Godot --script res://tests/cavern_layout_test.gd

const Run = preload("res://run.gd")
const Dungeon = preload("res://dungeon.gd")
const Data = preload("res://data_registry.gd")
const CavernLayout = preload("res://cavern_layout.gd")
const Battlefield = preload("res://battlefield.gd")
const OLD_FLOOR := 190.0

var failures := 0


func _initialize() -> void:
	call_deferred("_test")


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		if failures < 25:
			push_error(what)


## 半径 radius 的圆从房间中心能走到哪些格
func _reach(d: Dungeon, radius: float) -> Dictionary:
	var start := d.cell_at(d.center())
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		for step: Vector2i in Dungeon.DIRECTIONS:
			var next := cell + step
			if seen.has(next) or d.tile_at(next) == Dungeon.Tile.WALL:
				continue
			if d.blocks_circle(Dungeon.ORIGIN + (Vector2(next) + Vector2(0.5, 0.5)) * Dungeon.TILE_SIZE, radius):
				continue
			seen[next] = true
			queue.append(next)
	return seen


func _test() -> void:
	preload("res://tests/test_saves.gd").isolate("cavern_layout")
	_check(Data.validate().is_empty(), "Data must validate: %s" % [Data.validate()])
	var rooms := 0
	var shapes := {}
	var fills := {}                              ## 外形 → 地面占外框的几成 [最少, 最多]
	var ratio := {"fight": [9.0, 0.0], "small": [9.0, 0.0], "boss": [9.0, 0.0]}
	for turn in 70:                              # 60 个种子的第 1 层，再抽 10 个种子看第 2、3 层
		var seed_value := turn + 1 if turn < 60 else turn - 59
		var floor_index := 0 if turn < 60 else 1 + turn % 2
		var run := Run.new()
		run.meta.persist = false
		run.start(seed_value)
		if floor_index > 0:
			run._start_floor(floor_index)
		var d := run.dungeon
		_check(d.theme == 1 and not d.has_boss(), "Cobweb floors 1-3 must be free floors without a boss")
		var here := {}
		var order := range(d.rooms.size())
		if d.rooms[d.gate].guard != "":          # 守关房先挑外形，照发牌的次序看有没有重复
			order.erase(d.gate)
			order.push_front(d.gate)
		for i: int in order:
			d.door_open = true
			run._enter_room(i, d.center(i))
			d.door_open = true
			rooms += 1
			var tag := "seed %d floor %d room %d" % [seed_value, floor_index + 1, i]
			_check(d.rooms[i].kind != Dungeon.Kind.BOSS, tag + " must not be a boss room")
			if here.size() == 8:                 # 八种都用过一轮，才允许重复
				here.clear()
			var layout := d.layout
			_check(layout != null, tag + " must be a cavern room")
			shapes[layout.shape] = int(shapes.get(layout.shape, 0)) + 1
			_check(not here.has(layout.shape), tag + " repeats shape %s on the same floor" % layout.shape)
			here[layout.shape] = true
			var fill := layout.floor_cells / float(layout.size.x * layout.size.y)
			var span: Array = fills.get(layout.shape, [1.0, 0.0])
			fills[layout.shape] = [minf(span[0], fill), maxf(span[1], fill)]
			if layout.shape == "ring":
				_check(not layout.open(layout.size / 2), tag + " ring must have rock in the middle")
			for direction: Vector2i in Dungeon.DIRECTIONS:
				if d.neighbor_in(direction) >= 0:
					_check(layout.open(d._door_cells(direction)[0]), tag + " door must join the floor")
			var role := d._room_role(d.rooms[i])
			var k := layout.floor_cells / OLD_FLOOR
			ratio[role] = [minf(ratio[role][0], k), maxf(ratio[role][1], k)]
			_check((role == "boss") == (floor_index != 1 and i == d.gate), tag + " only the guarded gate room is boss-sized")
			_check(k >= 2.95 and k <= 4.05 if role == "boss" else k >= 1.95 and k <= 3.05, tag + " floor is %.2f x of the old room" % k)
			_check(not d.blocks_circle(d.center(), 40.0), tag + " center must be free")
			_check(not d.blocks_circle(d.start_position(), 12.0) and not run._egg_blocks(d.start_position()), tag + " start must be free")
			var walk := _reach(d, Run.PLAYER_RADIUS)
			for direction: Vector2i in Dungeon.DIRECTIONS:
				var next := d.neighbor_in(direction)
				if next < 0:
					continue
				var inside: Vector2i = d._door_cells(direction)[0] - direction
				_check(walk.has(inside), tag + " door %s must be reachable" % direction)
				var spawn := Dungeon.ORIGIN + (Vector2(inside) + Vector2(0.5, 0.5)) * Dungeon.TILE_SIZE
				_check(not run._egg_blocks(spawn), tag + " door must not be blocked by eggs")
				# 过门：到达点在对面房间的门内侧
				var arrival := d.arrival_position(-direction, d.door_bounds(direction).get_center(), Run.PLAYER_RADIUS)
				d.enter(next)
				_check(not d.blocks_circle(arrival, Run.PLAYER_RADIUS) and d.door_destination(arrival) == -1, tag + " arrival must be clear")
				d.enter(i)
			_check_growth(layout, tag)
			for enemy in run.enemies:
				_check(not d.blocks_circle(enemy.pos, enemy.radius), tag + " enemy in rock")
				_check(walk.has(d.cell_at(enemy.pos)) or enemy.type == Run.EnemyType.BOSS, tag + " enemy unreachable")
				if enemy.id in ["spider_reaper", "spider_colossus"]:
					var body := _reach(d, enemy.radius)
					for direction: Vector2i in Dungeon.DIRECTIONS:
						if d.neighbor_in(direction) >= 0:
							var door: Vector2i = d._door_cells(direction)[0]
							_check(body.keys().any(func(c: Vector2i) -> bool: return (c - door).length() < 6.0), tag + " the guard cannot get near door %s" % direction)
				if enemy.type == Run.EnemyType.BOSS or enemy.id in ["spider_reaper", "spider_colossus"]:
					var big := _reach(d, enemy.radius)
					_check(big.size() > layout.floor_cells * 0.35, tag + " boss is boxed in: %d of %d" % [big.size(), layout.floor_cells])
			_check(d.rooms[i].obstacles.size() + d.rooms[i].eggs.size() + layout.decor.size() + run.enemies.size() >= layout.floor_cells / 14, tag + " looks empty")
	print("shapes ", shapes)
	print("fill ", fills)
	for shape: String in ["cross", "ring", "twin", "gallery"]:
		_check(fills[shape][1] < 0.60, "%s must be carved deep enough to read: %s" % [shape, fills[shape]])
	_check(shapes.size() == 8, "All shapes should appear, got %s" % [shapes.keys()])
	_test_lair()
	_test_old_boss_room()
	_test_repeat()
	_test_wake_and_chase()
	_test_saves()
	_test_projection()
	if failures == 0:
		print("PASS cavern_layout_test: %d rooms, floor vs old room %s" % [rooms, ratio])
	else:
		print("FAIL cavern_layout_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


## 卵、挂茧、菌瓣必须背靠北边的岩壁；带柄的蘑菇长在岩壁、石柱附近的地上，但不能贴着岩石
func _check_growth(layout: Dungeon.CavernLayout.Layout, tag: String) -> void:
	for item in layout.decor:
		var pos: Vector2 = item.pos
		var cell := Vector2i(pos.floor())
		if item.kind in ["eggs", "eggs_wall", "mush_wall", "cocoon_hang"]:
			_check(not layout.open(cell + Vector2i.UP) or not layout.open(cell), "%s %s at %s hangs in the open" % [tag, item.kind, pos])
		elif item.kind in ["mushroom", "mushroom2", "mush_tree"]:
			var near := false
			for y in range(-2, 3):
				for x in range(-2, 3):
					var other := cell + Vector2i(x, y)
					near = near or (not layout.open(other) and pos.distance_to(pos.clamp(Vector2(other), Vector2(other) + Vector2.ONE)) < 1.6)
			for ob in layout.obstacles:
				var area := Rect2(ob.area)
				near = near or pos.distance_to(pos.clamp(area.position, area.end)) < 1.6
			_check(near, "%s %s at %s grows in the open" % [tag, item.kind, pos])
			_check(CavernLayout._off_rock(layout, pos), "%s %s at %s is stuck to the rock" % [tag, item.kind, pos])
	for spot in layout.egg_spots:
		_check(not layout.open(spot.position + Vector2i.UP), "%s big egg %s has no rock behind it" % [tag, spot])


## 第 4 层：只有一间固定的正圆巨厅，每一局都一样；进出口通，正中的占位挡路
func _test_lair() -> void:
	var first := []
	for seed_value in [3, 99]:
		var run := Run.new()
		run.meta.persist = false
		run.start(seed_value)
		_check(run.dungeon.floor_count() == 4 and run.dungeon.theme_order == [1, 1, 1, 1], "Cobweb must be 4 floors and nothing else")
		run._start_floor(3)
		var d := run.dungeon
		_check(d.rooms.size() == 1 and d.rooms[0].lair and d.rooms[0].kind == Dungeon.Kind.BOSS and d.has_boss(), "Floor 4 must be the single lair")
		var eggs := d.rooms[0].eggs.map(func(e: Dungeon.Egg) -> Array: return [e.pos, e.side])
		var now := [d.size, d.tiles.duplicate(), d.layout.obstacles.duplicate(true), d.layout.decor.duplicate(true), eggs]
		if first.is_empty():
			first = now
		_check(now == first, "The lair must not depend on the run seed")
		var least := 99.0
		var most := 0.0
		for i in 72:                             # 从正中往四面量到岩壁
			var way := Vector2.from_angle(i / 72.0 * TAU)
			var far := 0.0
			while d.layout.open(Vector2i((d.layout.heart + way * far).floor())):
				far += 0.1
			least = minf(least, far)
			most = maxf(most, far)
		_check(least > 17.0 and most - least < 3.0, "The lair must be round: radius %.1f to %.1f" % [least, most])
		_check(run.enemies.is_empty() and d.door_open and d.rooms[0].cleared, "The lair has no fight yet")
		_check(d.blocks_circle(d.center(), 12.0), "The stand-in must hold the middle")
		var walk := {}
		var queue: Array[Vector2i] = [d.cell_at(d.start_position())]
		while not queue.is_empty():
			var cell: Vector2i = queue.pop_back()
			if walk.has(cell) or d.blocks_circle(Dungeon.ORIGIN + (Vector2(cell) + Vector2(0.5, 0.5)) * Dungeon.TILE_SIZE, Run.PLAYER_RADIUS):
				continue
			walk[cell] = true
			for step: Vector2i in Dungeon.DIRECTIONS:
				queue.append(cell + step)
		_check(walk.size() > d.layout.floor_cells * 0.75 and walk.has(d.cell_at(d.lair_point("exit"))), "The lair exit must be reachable: %d of %d" % [walk.size(), d.layout.floor_cells])
		_check_growth(d.layout, "lair")
		var saved: Dictionary = JSON.parse_string(JSON.stringify(d.to_save_dict()))
		var back := Dungeon.new()
		_check(back.from_save_dict(saved) and back.rooms[0].lair and back.tiles == d.tiles and back.layout.decor == d.layout.decor, "Lair save must restore the same room")
		run.player.pos = d.lair_point("exit")
		run.tick(Run.DT, Vector2.ZERO, Vector2.ZERO, false, false, false, false, false, 0)
		_check(run.mode == Run.Mode.WIN and run.dungeon.theme == 1, "The lair exit must finish the run")
		print("lair radius %.1f-%.1f, floor %d, walkable %d" % [least, most, d.layout.floor_cells if d.layout != null else 0, walk.size()])


## 改版前的存档里，蛛巢还是一层、Boss 房是普通大房间：照旧刷 Boss，打完就回小镇
func _test_old_boss_room() -> void:
	var run := Run.new()
	run.meta.persist = false
	run.start(5)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(run.dungeon.to_save_dict()))
	var same := Dungeon.new()
	_check(run.dungeon.gate > 0 and same.from_save_dict(saved) and same.gate == run.dungeon.gate, "The gate room must survive a save")
	saved.erase("gate")
	saved.theme_order = [1, 0, 0, 0, 2, 3, 4, 5, 6]
	saved.rooms[-1].kind = Dungeon.Kind.BOSS
	saved.rooms[-1].spawned = false
	for room: Dictionary in saved.rooms:
		room.erase("lair")
	_check(run.dungeon.from_save_dict(saved) and run.dungeon.has_boss() and run.dungeon.floor_count() == 1 and run.dungeon.gate == -1, "Old saves must end with the dungeon they are in")
	run._enter_room(run.dungeon.rooms.size() - 1, run.dungeon.center(run.dungeon.rooms.size() - 1))
	_check(run.enemies.size() == 1 and run.enemies[0].type == Run.EnemyType.BOSS, "Old boss rooms must still spawn the boss")
	saved.depth = 2                              # 旧路线打到血石第 2 层：打完血石就到头
	saved.theme = 0
	_check(run.dungeon.from_save_dict(saved) and run.dungeon.theme_order == [1, 0, 0, 0] and not run.dungeon.has_boss(), "Old mid-route saves must stop after their dungeon")


func _snapshot(seed_value: int) -> Array:
	var run := Run.new()
	run.meta.persist = false
	run.start(seed_value)
	var out := []
	for i in run.dungeon.rooms.size():
		run.dungeon.enter(i)
		out.append([run.dungeon.size, run.dungeon.tiles.duplicate(), run.dungeon.layout.decor.duplicate(true)])
	return out


func _test_repeat() -> void:
	_check(_snapshot(42) == _snapshot(42), "Same seed must give the same rooms")
	_check(_snapshot(42) != _snapshot(43), "Different seeds must differ")


func _test_wake_and_chase() -> void:
	var stuck := 0
	var chased := 0
	for seed_value in range(1, 25):
		var run := Run.new()
		run.meta.persist = false
		run.start(seed_value)
		var far := run.enemies.filter(func(e: Run.Enemy) -> bool: return e.pos.distance_to(run.player.pos) > 345.0)
		var before := far.map(func(e: Run.Enemy) -> Vector2: return e.pos)
		run.update_enemies(Run.DT)
		for i in far.size():
			if far[i].asleep:
				_check(far[i].pos == before[i], "Sleeping enemies must stay put")
		var last := run.enemies[0]
		run.damage_enemy(last, 0.5, Vector2.ZERO, false)
		_check(not last.asleep, "Hitting an enemy must wake it")
		for enemy in run.enemies:
			enemy.asleep = false
		run.player.max_hp = 1e6
		run.player.hp = 1e6
		for i in 1500:
			run.time += Run.DT
			run.update_enemies(Run.DT)
		for enemy in run.enemies:
			if enemy.ai in ["chaser", "wisp", "spider"]:
				chased += 1
				var stance: float = Data.enemy(enemy.type).get("spider", {}).get("far", 0.0)
				if enemy.pos.distance_to(run.player.pos) > maxf(110.0, stance + 60.0):   # 蜘蛛在自己的站位附近就算追到了
					stuck += 1
	_check(chased > 40 and stuck <= chased / 20, "Chasers must find their way around rock: %d of %d stuck" % [stuck, chased])


func _test_saves() -> void:
	var run := Run.new()
	run.meta.persist = false
	run.start(77)
	run.dungeon.door_open = true
	run._enter_room(run.dungeon.rooms[0].links[0], run.dungeon.center(run.dungeon.rooms[0].links[0]))
	var saved: Dictionary = JSON.parse_string(JSON.stringify(run.dungeon.to_save_dict()))
	var back := Dungeon.new()
	_check(back.from_save_dict(saved), "Cavern save must load")
	_check(back.size == run.dungeon.size and back.tiles == run.dungeon.tiles and back.layout.decor == run.dungeon.layout.decor, "Cavern save must restore the same room")
	# 旧格局的存档：地形按新规则重算，人和怪不能陷在岩壁里
	run.save_crash_snapshot()
	var crash: Dictionary = JSON.parse_string(JSON.stringify(run.meta.crash_run))
	crash.dungeon.erase("cavern_version")
	var rock := Vector2(run.dungeon.ORIGIN) + Vector2(0.5, 0.5) * Dungeon.TILE_SIZE
	var moved := Run.new()
	moved.meta.persist = false
	moved.meta.crash_run = crash
	for raw: Dictionary in crash.enemies:
		raw.asleep = true
	_check(moved.restore_from_crash_save(), "Old layout save must load")
	moved.player.pos = rock
	crash.player = moved.player.to_save_dict()
	var again := Run.new()
	again.meta.persist = false
	again.meta.crash_run = crash
	_check(again.restore_from_crash_save() and again.dungeon.relaid and not again.dungeon.blocks_circle(again.player.pos, 4.0), "Player must be moved out of rock")
	_check(again.dungeon.tiles == run.dungeon.tiles, "Old layout save must be rebuilt")
	for enemy in again.enemies:
		_check(not again.dungeon.blocks_circle(enemy.pos, 4.0), "Enemies must be moved out of rock")
	# 旧存档：房间没有 size，仍是 21×12
	for room: Dictionary in saved.rooms:
		room.erase("size")
		room.eggs = []                             # 小房间的旧存档里不会有大房间坐标的卵
	saved.tiles = ""
	var old := Dungeon.new()
	_check(old.from_save_dict(saved) and old.size == Dungeon.SIZE and old.layout == null and not old.blocks_circle(Dungeon.START, 12.0), "Old saves must keep the single-screen room")


## 鼠标瞄准的坐标换算与画面透视互逆
func _test_projection() -> void:
	var field := Battlefield.new()
	field.cavern = Battlefield.Cavern.new()
	field.position = Vector2(-210, 95)
	for p: Vector2 in [Vector2(480, 300), Vector2(20, 40), Vector2(930, 580), Vector2(700, 90)]:
		_check(field.to_screen(field.to_map(p)).distance_to(p) < 0.05, "Aim mapping must invert the view at %s" % p)
	field.cavern.free()
	field.cavern = null
	field.free()

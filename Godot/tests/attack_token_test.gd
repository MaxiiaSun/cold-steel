extends SceneTree
## 怪物攻击令牌：初始近战 2 / 远程 1，出手占用、结束归还，每首次经过 5 个房间总令牌 +1 随机分给近战或远程。
## Godot --headless --path Godot --script res://tests/attack_token_test.gd

const Run = preload("res://run.gd")
const Dungeon = preload("res://dungeon.gd")
const Data = preload("res://data_registry.gd")

var failures := 0


func _initialize() -> void:
	call_deferred("_test")


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", what)


func _open_run() -> Run:
	var run := Run.new()
	run.meta.persist = false
	for seed_value in range(1, 80):
		run.start(seed_value, 1)
		var d := run.dungeon
		if range(-30, 31).all(func(i: int) -> bool: return not d.blocks_circle(d.center() + Vector2(i, 0), 24.0)):
			return run
	return run


func _test_initial_and_soldiers() -> void:
	var run := _open_run()
	_check(run.attack_tokens_melee == 2 and run.attack_tokens_ranged == 1,
		"开局令牌应为近战 2 / 远程 1，实际 %d/%d" % [run.attack_tokens_melee, run.attack_tokens_ranged])
	_check(run.rooms_passed == 1, "初始房应计为经过 1 间，实际 %d" % run.rooms_passed)
	run.enemies.clear()
	run.bullets.clear()
	run.hazards.clear()
	var p := run.player
	p.pos = run.dungeon.center()
	p.hp = 999.0
	p.max_hp = 999.0
	p.invulnerable = 999.0
	var soldiers: Array[Run.Enemy] = []
	for offset in [Vector2(-36, 0), Vector2(36, 0), Vector2(0, -36)]:
		var enemy := run.spawn_enemy(Run.EnemyType.SKELETON, p.pos + offset)
		enemy.phase_time = 0.0
		enemy.contact = 0.0
		soldiers.append(enemy)
	var max_melee := 0
	var touched := {}
	for i in 420:
		run.update_enemies(1.0 / 60.0)
		var used := run.attack_tokens_in_use(Run.ATTACK_TOKEN_MELEE)
		max_melee = maxi(max_melee, used)
		_check(used <= 2, "近战令牌同时在用超过 2：%d" % used)
		for s in soldiers:
			if s.phase != 0 and s.attack_token_kind == Run.ATTACK_TOKEN_MELEE:
				touched[s.get_instance_id()] = true
	_check(max_melee == 2, "三只近战怪的令牌上限应能让 2 只同时出手，实际最多 %d" % max_melee)
	_check(touched.size() == 3, "2 枚近战令牌应在攻击结束后轮到三只怪，实际出手 %d 只" % touched.size())


func _test_ranged() -> void:
	var run := _open_run()
	run.enemies.clear()
	run.bullets.clear()
	var p := run.player
	p.pos = run.dungeon.center()
	p.hp = 999.0
	p.max_hp = 999.0
	p.invulnerable = 999.0
	var casters: Array[Run.Enemy] = []
	for offset in [Vector2(-180, 0), Vector2(180, 0)]:
		var enemy := run.spawn_enemy(Run.EnemyType.CASTER, p.pos + offset)
		enemy.age = 0.0
		enemy.telegraph = 0.0
		casters.append(enemy)
	var max_ranged := 0
	var touched := {}
	var seen_bullets := 0
	for i in 480:
		run.update_enemies(1.0 / 60.0)
		var used := run.attack_tokens_in_use(Run.ATTACK_TOKEN_RANGED)
		max_ranged = maxi(max_ranged, used)
		_check(used <= 1, "远程令牌同时在用超过 1：%d" % used)
		if run.bullets.size() > seen_bullets:
			seen_bullets = run.bullets.size()
			for c in casters:
				if c.attack_token_kind == Run.ATTACK_TOKEN_RANGED:
					touched[c.get_instance_id()] = true
	_check(max_ranged == 1, "两只远程怪应共用 1 枚远程令牌，实际最多同时 %d" % max_ranged)
	_check(touched.size() == 2 or run.bullets.size() >= 2, "远程令牌应回收后再发放，实际出手节奏未轮到两只术士")


func _next_unvisited(run: Run) -> int:
	var d := run.dungeon
	var queue: Array[int] = [d.index]
	var seen := {d.index: true}
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		for nxt in d.rooms[cur].links:
			if seen.has(nxt):
				continue
			seen[nxt] = true
			if not d.rooms[nxt].visited:
				return nxt
			queue.append(nxt)
	return -1


func _test_room_progress() -> void:
	var run := _open_run()
	var before_sum := run.attack_tokens_melee + run.attack_tokens_ranged
	var entered := 0
	while run.rooms_passed < 5 and entered < 20:
		var nxt := _next_unvisited(run)
		if nxt < 0:
			break
		run._enter_room(nxt, run.dungeon.center(nxt))
		entered += 1
	_check(run.rooms_passed == 5, "连续首次进入 5 间后 rooms_passed 应为 5，实际 %d" % run.rooms_passed)
	var after_sum := run.attack_tokens_melee + run.attack_tokens_ranged
	_check(after_sum == before_sum + 1, "满 5 间应只增加 1 枚总令牌：%d -> %d" % [before_sum, after_sum])
	_check(run.attack_tokens_melee >= 2 and run.attack_tokens_ranged >= 1, "随机分配后两类令牌不能低于初始值")
	var again := run.dungeon.index
	run._enter_room(0, run.dungeon.center(0))
	run._enter_room(again, run.dungeon.center(again))
	_check(run.rooms_passed == 5 and run.attack_tokens_melee + run.attack_tokens_ranged == after_sum,
		"重复进入已访问房间不应再次计数或加令牌")
	var save := run.to_crash_save_dict()
	_check(int(save.get("attack_tokens_melee", -1)) == run.attack_tokens_melee
		and int(save.get("attack_tokens_ranged", -1)) == run.attack_tokens_ranged
		and int(save.get("rooms_passed", -1)) == run.rooms_passed, "令牌容量与房间计数未写入崩溃存档")


func _test_kinds() -> void:
	var run := _open_run()
	var caster := run.spawn_enemy(Run.EnemyType.CASTER, run.player.pos + Vector2(120, 0))
	var skeleton := run.spawn_enemy(Run.EnemyType.SKELETON, run.player.pos + Vector2(-120, 0))
	_check(run.attack_kind_for(caster) == Run.ATTACK_TOKEN_RANGED, "术士应归类为远程")
	_check(run.attack_kind_for(skeleton) == Run.ATTACK_TOKEN_MELEE, "骷髅剑盾兵应归类为近战")
	for id in ["spider_basic", "spider_silk", "spider_rock", "spider_fire", "spider_venom"]:
		var sp := run.spawn_enemy(Data.enemy_index(id) as Run.EnemyType, run.player.pos + Vector2(160, 0))
		var attacks: Array = Data.enemy(sp.type).spider.attacks
		for i in attacks.size():
			var expect := Run.ATTACK_TOKEN_RANGED if not str(attacks[i].get("shot", "")).is_empty() else Run.ATTACK_TOKEN_MELEE
			_check(run.attack_kind_for(sp, i) == expect, "%s 第 %d 招令牌类型分类错误" % [id, i])


func _test() -> void:
	preload("res://tests/test_saves.gd").isolate("attack_token_test")
	_test_initial_and_soldiers()
	_test_ranged()
	_test_room_progress()
	_test_kinds()
	if failures > 0:
		printerr("attack_token_test: %d failures" % failures)
	else:
		print("PASS attack_token_test: 初始 2/1、出手占用与回收、远程上限、5 房随机扩容、保存字段、招式分类")
	quit(1 if failures > 0 else 0)

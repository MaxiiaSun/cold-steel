class_name ColossusLook
extends RefCounted
## 负岳蛛独有的画面：部位的石甲 / 血肉配色、抱着和落下的石头、地上的预警圈。骨架本身由 ReaperTroop 画。只读 run 的状态。
## 部件有岩石、血肉两套（art/spider-boss/tools/parts_colossus.py 出），哪个部位画哪一套由 colossus_pixel.gdshader 按槽位颜色挑。

const RISE := 0.9135                                   # 离地 1 单位在画面上多高（镜头俯角 24 度的余弦）
const HOLE := {"bite": [27.0, 7.0], "dig": [62.0, 0.0]}   # 两种洞口：[半径（特效像素，1 个合 2 游戏单位）, 中心在身子前面多远（骨架单位）]
const RIM_OUT := 0.35                                  # 洞口土圈塌掉多久
const KICK := 52.0                                     # 冲锋每冲出这么远（像素）蹬起一股土
const FALL := 0.42                                     # 天花板落石只在最后这么久露面
const CEILING := 560.0                                 # 从多高掉下来（像素）
## 特效 → 它画的一圈有多大（地图像素）。招式的半径和它一样时正好 1 倍，像素不走样
const FX_RADIUS := {"ground_slam": 244.0, "slam_shock": 150.0, "charge_shock": 150.0, "rock_pop": 55.0, "rock_blast": 110.0, "stone_burst": 250.0}
const TRAIL := 0.11                                    # 地下移动时隔多久冒一股土
const HIT_SHOW := 0.12                                 # 命中后预警圈再红多久
const ART := preload("res://spiders2d/colossus/boulder.png")
const BIG := Rect2(0, 0, 48, 42)                       # 石头图里的两块：抱着扔的、天花板掉的
const SMALL := Rect2(48, 0, 26, 24)

var troop: ReaperTroop
var _parts := {}                                       # 骨架 → [[槽位, 部位, 明暗], ……]
var _belly := {}                                       # 骨架 → [[腹部质点的骨头], 腹部的骨头]
var _landed := {}                                      # 已经放过落地特效的石头
var _trail := {}                                       # 敌人 → 离下一股土还有多久
var _kicked := {}                                      # 敌人 → 上一股土在哪
var _worn := {}                                        # 敌人 → 上一帧各部位的石甲
var _rims := {}                                        # 敌人 → 洞口土圈 {at, age, gone}


static func part_of(slot: String) -> String:
	if slot == "abdomen":
		return "abdomen"
	if slot.begins_with("fang") or slot in ["head", "thorax"]:
		return "head"
	var side := "_r" if slot.contains("_R") else "_l"
	for limb in ["femur", "tibia", "claw"]:
		if slot.begins_with(limb):
			return "legs" + side
	for limb in ["arm", "forearm", "scythe"]:
		if slot.begins_with(limb):
			return "arm" + side
	return ""


## 给每个部件上色。颜色不是颜色，是给着色器的三个数：明暗、石甲还剩几成、是石头（1）还是血肉（0）
func paint(skeleton: Object, enemy) -> void:
	if not _parts.has(skeleton):
		var rows := []
		for slot: Object in skeleton.call("get_slots"):
			var name: String = slot.call("get_data").call("get_slot_name") if slot.call("get_data").has_method("get_slot_name") else slot.call("get_data").call("get_name")
			var part := part_of(name)
			if part != "":
				rows.append([slot, part, 0.72 if name.ends_with("_L1") or name.ends_with("_L2") or name.ends_with("_L3") else 1.0])
		_parts[skeleton] = rows
	var left := {}
	for zone: Dictionary in ReaperAi.spec_of(enemy).hitzones:
		left[zone.id] = clampf(float(enemy.armor.get(zone.id, 0.0)) / ColossusAi.armor_full(enemy, zone), 0.0, 1.0)
	var strain := 0.0                                  # 炸石头前裂缝越来越多、越来越亮
	if enemy.act == "shed":
		strain = clampf(enemy.act_age / ReaperAi.time_of("shed", "blast", ReaperAi.spec_of(enemy)), 0.01, 1.0)
	var grown := growth(enemy)
	for row: Array in _parts[skeleton]:
		var whole: float = left[row[1]]
		if ColossusAi.hidden(enemy, row[1]):           # 在土里
			row[0].call("get_pose").call("set_color", Color(1.0, 1.0, 1.0, 0.0))
			continue
		if whole <= 0.0 and grown > 0.0:               # 正在一块一块结壳
			row[0].call("get_pose").call("set_color", Color(row[2], grown, 0.35, 1.0))
			continue
		row[0].call("get_pose").call("set_color", Color(row[2], whole * (1.0 - strain * 0.55), 0.0 if whole <= 0.0 else 0.75 if strain > 0.0 else 1.0, 1.0))


## 腹部有多硬：裹着石头是 1，一点不晃不变形；露出血肉是 0，软着晃；结壳时一点点变硬
static func hardness(enemy) -> float:
	return 1.0 if float(enemy.armor.get("abdomen", 0.0)) > 0.0 else growth(enemy)


## 软肚子的晃动和胀缩（动画里烘的、挨打时加的）按硬度收掉。要在别处都写完骨头以后叫
func stiffen(skeleton: Object, enemy) -> void:
	var hard := hardness(enemy)
	if hard <= 0.0:
		return
	if not _belly.has(skeleton):
		var bones := []
		for name: String in ReaperTroop.BELLY:
			bones.append(skeleton.call("find_bone", name))
		_belly[skeleton] = [bones, skeleton.call("find_bone", "abdomen")]
	for bone: Object in _belly[skeleton][0]:
		var pose: Object = bone.call("get_pose")
		var rest: Object = bone.call("get_data").call("get_setup_pose")
		pose.call("set_x", lerpf(pose.call("get_x"), rest.call("get_x"), hard))
		pose.call("set_y", lerpf(pose.call("get_y"), rest.call("get_y"), hard))
	var body: Object = _belly[skeleton][1].call("get_pose")
	var still: Object = _belly[skeleton][1].call("get_data").call("get_setup_pose")
	body.call("set_scale_x", lerpf(body.call("get_scale_x"), still.call("get_scale_x"), hard))
	body.call("set_scale_y", lerpf(body.call("get_scale_y"), still.call("get_scale_y"), hard))


## 重新结壳结到几成；没在结壳是 0
static func growth(enemy) -> float:
	if enemy.act != "regrow":
		return 0.0
	var spec := ReaperAi.spec_of(enemy)
	var from := ReaperAi.time_of("regrow", "ooze", spec)
	return clampf((enemy.act_age - from) / (ReaperAi.time_of("regrow", "harden", spec) - from), 0.0, 1.0)


## 正在往土里钻、或刚钻出来时，画布上沿洞口前沿裁掉土里的部分。返回画布坐标的多边形（原点在脚下），不用裁就是空的
static func cut_of(enemy, size: Vector2, anchor: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if enemy.hp <= 0.0 or not str(enemy.act).begins_with("burrow"):
		return out
	var spec := ReaperAi.spec_of(enemy)
	var burst := ReaperAi.time_of(enemy.act, "burst", spec)
	var digs := -1.0
	for e: Dictionary in ReaperAi.move_of(enemy.act, spec).events:
		if e.name == "dig":
			digs = e.t
	if not (enemy.act_age < burst + 0.10 or (digs >= 0.0 and enemy.act_age >= digs)):
		return out
	var hole: Array = HOLE.bite if enemy.act in ColossusAi.PEEK else HOLE.dig
	var fine := ReaperTroop.DOT / float(spec.dot)          # 1 个特效像素合几个画布像素
	var middle: Vector2 = _mouth(enemy, hole[1]) / float(spec.dot)
	out = [Vector2(-anchor.x, -anchor.y), Vector2(size.x - anchor.x, -anchor.y), Vector2(size.x - anchor.x, middle.y)]
	for i in 17:
		out.append(middle + Vector2.from_angle(PI * i / 16.0) * Vector2(hole[0], hole[0] * ReaperTroop.TILT) * fine)
	out.append(Vector2(-anchor.x, middle.y))
	return out


## 洞口中心离脚下多远（画面像素）
static func _mouth(enemy, ahead: float) -> Vector2:
	return (Vector2.from_angle(ReaperTroop.facing_of(enemy) * PI / 4.0) * ahead * float(ReaperAi.spec_of(enemy).scale) * Vector2(1.0, ReaperTroop.TILT)).round()


## 招式事件带起的特效。土的前后两半分别盖在身子前面、垫在后面，接缝埋在中间
func cue(enemy, event: String) -> void:
	var spec := ReaperAi.spec_of(enemy)
	var c: Dictionary = spec.colossus
	match [str(enemy.act), event]:
		["charge_slam", "slam"]:
			_ring_fx("slam_shock", enemy.pos, c.charge.radius)
			_ring_fx("charge_shock", enemy.pos, c.charge.radius, true)
		["quake_leap", "land"]:
			_ring_fx("ground_slam", enemy.pos, spec.slam_wave.radius)
		["burrow_leap", "land"]:
			_ring_fx("slam_shock", enemy.pos, c.burrow.leap_radius)
		["shed", "blast"]:
			_ring_fx("ground_slam", enemy.pos, c.blast.radius)
			_ring_fx("stone_burst", enemy.pos, c.blast.radius, true)         # 盖在身上：白光里石头换成血肉
		["regrow", "harden"]:
			troop.burst("rock_pop", enemy.pos)
		["burrow_bite", "burst"], ["burrow_bite", "dig"], ["burrow_bite_end", "burst"], ["burrow_bite_end", "dig"]:
			var mouth := _mouth(enemy, HOLE.bite[1])
			troop.burst("bite_burst_back", enemy.pos, 1.0, mouth * 0.5)
			troop.burst("bite_burst_front", enemy.pos, 1.0, mouth * 0.5, true)
			if event == "burst":
				troop.burst("quake_small", enemy.pos)
				_rims[enemy] = {"at": enemy.pos, "off": mouth * 0.5, "age": 0.0, "gone": -1.0}
		[_, "burst"], [_, "dig"]:
			troop.burst("quake_big", enemy.pos)
			troop.burst("dig_burst_back", enemy.pos)
			troop.burst("dig_burst_front", enemy.pos, 1.0, Vector2.ZERO, true)
		[_, "drop"], [_, "lift"]:
			troop.burst("rock_slam", enemy.pos)


func _ring_fx(fx: String, at: Vector2, radius: float, over := false) -> void:
	troop.burst(fx, at, radius / FX_RADIUS[fx], Vector2.ZERO, over)


func tick(dt: float) -> void:
	var run = troop.field.run
	for rock in run.rocks:
		if rock.landed and not _landed.has(rock):
			_landed[rock] = true
			var fx := "rock_blast" if rock.thrown else "rock_pop"
			troop.burst(fx, rock.at, rock.radius / FX_RADIUS[fx])
			troop.sound.follow("rock_blast" if rock.thrown else "rock_slam", [rock], 0.0, rock.at, true)
	for rock in _landed.keys():
		if not run.rocks.has(rock):
			_landed.erase(rock)
	_tick_rims(dt)
	_tick_breaks(run)
	for enemy in run.enemies:
		if enemy.ai == "colossus" and enemy.hp > 0.0 and ColossusAi.buried(enemy):
			_trail[enemy] = float(_trail.get(enemy, 0.0)) - dt
			if _trail[enemy] <= 0.0:
				_trail[enemy] = TRAIL
				troop.burst("dig_trail", enemy.pos, 1.0, Vector2.from_angle(run.time * 7.0) * 4.0)
		elif enemy.ai == "colossus" and enemy.hp > 0.0 and enemy.act.begins_with("charge_") and enemy.act != "charge_windup":
			_kick_up(enemy, run)
		else:
			_trail.erase(enemy)
			_kicked.erase(enemy)


## 哪块石甲刚碎，就在哪块身上炸开碎石。只是好看，不伤人；转阶段的自爆有自己的一整圈
func _tick_breaks(run) -> void:
	for enemy in _worn.keys():
		if not run.enemies.has(enemy):
			_worn.erase(enemy)
	for enemy in run.enemies:
		if enemy.ai != "colossus":
			continue
		var was: Dictionary = _worn.get(enemy, {})
		if not enemy.raged:
			for zone: Dictionary in ReaperAi.spec_of(enemy).hitzones:
				if float(was.get(zone.id, 0.0)) > 0.0 and float(enemy.armor[zone.id]) <= 0.0:
					_break_open(enemy, zone, run.time)
		_worn[enemy] = enemy.armor.duplicate()


func _break_open(enemy, zone: Dictionary, now: float) -> void:
	var spec := ReaperAi.spec_of(enemy)
	var frame := ReaperAi._pose_frame(enemy)
	if frame.is_empty():
		return
	if zone.shape == "point":
		troop.burst("armor_big", ReaperAi._world_joint(frame, int(zone.point), enemy, spec), 1.0, Vector2.ZERO, true)
	else:                                              # 腿和手臂：每条的中段、末段各炸一下
		for group: int in zone.groups:
			for joint in [1, 2]:
				var from := ReaperAi._world_joint(frame, group * ReaperAi.LIMB_JOINTS + joint, enemy, spec)
				var to := ReaperAi._world_joint(frame, group * ReaperAi.LIMB_JOINTS + joint + 1, enemy, spec)
				troop.burst("armor_small", from.lerp(to, 0.5), 1.0, Vector2.ZERO, true)
	troop.sound.follow("rock_blast", [enemy, zone.id, now], 0.0, enemy.pos, true)


## 探头的时候洞口一直围着一圈土，缩回去就塌
func _tick_rims(dt: float) -> void:
	for enemy in _rims.keys():
		var rim: Dictionary = _rims[enemy]
		rim.age += dt
		var up: bool = enemy in troop.field.run.enemies and enemy.hp > 0.0 and enemy.act in ColossusAi.PEEK and not ColossusAi.buried(enemy)
		if not up and rim.gone < 0.0:
			rim.gone = 0.0
		elif rim.gone >= 0.0:
			rim.gone += dt
		if rim.gone > RIM_OUT:
			_rims.erase(enemy)
			continue
		var base: Transform2D = troop.field.spiders.grid_at(rim.at) * Transform2D(0.0, rim.off)
		var blur: float = troop.field.spiders.blur_at(rim.at)
		troop.field.spiders.under.put("bite_rim_back", base, Vector2.RIGHT, rim.age, 1.0, blur, rim.gone)
		troop.field.spiders.over.put("bite_rim_front", base, Vector2.RIGHT, rim.age, 1.0, blur, rim.gone)


## 冲锋一路蹬起土，压着石头的地方崩出碎石。按距离放，冲得再快也不断线
func _kick_up(enemy, run) -> void:
	var at: Vector2 = _kicked.get(enemy, enemy.leap_from)
	if not _kicked.has(enemy):
		troop.burst("dig_burst_front", at)                 # 起步那一蹬
	while at.distance_to(enemy.pos) >= KICK:
		at = at.move_toward(enemy.pos, KICK)
		troop.burst("dig_trail", at, 1.0, Vector2(sin(at.x) * 14.0, cos(at.y) * 5.0))
		if run.dungeon.blocks_circle(at, enemy.radius):
			troop.burst("rock_pop", at, 1.0, Vector2.ZERO, true)
	_kicked[enemy] = at


# ---------- 地上的预警 ----------

## 圈就是伤害范围，和葬刀蛛的预警同一种画法：从中间往外铺，铺满的那一刻落地；progress 到 1 之后是命中的红
func ring_mark(on: Node2D, at: Vector2, radius: float, progress: float, spec: Dictionary) -> void:
	on.plant(at)
	troop.paint_mark(on, _circle(at, radius, spec), _circle(at, radius * clampf(progress, 0.05, 1.0), spec), spec, progress >= 1.0)


static func _circle(at: Vector2, radius: float, spec: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 48:
		out.append(at + ReaperAi.to_map(Vector2.from_angle(TAU * i / 48.0) * radius, spec))
	return out


func draw_rock_marks(on: Node2D) -> void:
	for rock in troop.field.run.rocks:
		if rock.wait > 0.0 or rock.age >= rock.warn + HIT_SHOW or rock.owner == null or rock.owner.hp <= 0.0:
			continue
		var spec := ReaperAi.spec_of(rock.owner)
		on.plant(rock.at)
		var shade := PackedVector2Array()
		for i in 20:
			shade.append(rock.at + ReaperAi.to_map(Vector2.from_angle(TAU * i / 20.0) * rock.radius * lerpf(0.15, 0.62, rock.progress()), spec))
		on.draw_colored_polygon(shade, Color(0.0, 0.0, 0.0, lerpf(0.12, 0.5, rock.progress())))
		ring_mark(on, rock.at, rock.radius, rock.progress(), spec)


## 招式自己的预警：冲锋的路线和终点、自爆和震地的圈、破土的位置
func draw_marks(on: Node2D, enemy) -> void:
	var spec := ReaperAi.spec_of(enemy)
	var c: Dictionary = spec.colossus
	match enemy.act:
		"charge_windup", "charge_run":
			# 锁定前路线跟着主角，里面是空的；锁定后开始铺：路线铺满时起跑、变红，终点的圈铺满时冲到、震开
			var way: Vector2 = ReaperAi.to_ground(enemy.leap_to - enemy.leap_from, spec)
			var lock := ReaperAi.time_of("charge_windup", "lock", spec)
			var whole: float = ReaperAi.move_of("charge_windup", spec).seconds
			var running: bool = enemy.act == "charge_run"
			var fill := 1.0 if running else clampf((enemy.act_age - lock) / (whole - lock), 0.0, 1.0)
			on.plant(enemy.pos)
			troop.paint_mark(on, _lane(enemy, way, spec), _lane(enemy, way * fill, spec) if fill > 0.02 else PackedVector2Array(), spec, running)
			var gone: float = enemy.act_age + (whole if running else 0.0)
			var arrive: float = whole + way.length() / float(c.charge.speed_rage if enemy.raged else c.charge.speed)
			ring_mark(on, enemy.leap_to, c.charge.radius, clampf((gone - lock) / (arrive - lock), 0.0, 0.999), spec)
		"charge_slam":
			_hit_mark(on, enemy, "slam", enemy.pos, c.charge.radius, spec)
		"shed":
			_hit_mark(on, enemy, "blast", enemy.pos, c.blast.radius, spec)
		"quake_leap":
			_hit_mark(on, enemy, "land", enemy.pos, spec.slam_wave.radius, spec)
		"burrow_bite", "burrow_bite_end":
			_hit_mark(on, enemy, "bite", enemy.mark, c.burrow.radius, spec)
		"burrow_leap":
			_hit_mark(on, enemy, "land", enemy.mark, c.burrow.leap_radius, spec)


## 铺到 event 那一刻命中，再红 HIT_SHOW 秒
func _hit_mark(on: Node2D, enemy, event: String, at: Vector2, radius: float, spec: Dictionary) -> void:
	var hit := ReaperAi.time_of(enemy.act, event, spec)
	if enemy.act_age < hit + HIT_SHOW:
		ring_mark(on, at, radius, enemy.act_age / maxf(hit, 0.01), spec)


func _lane(enemy, way: Vector2, spec: Dictionary) -> PackedVector2Array:
	var side: Vector2 = way.normalized().orthogonal() * spec.colossus.charge.half_width
	var out := PackedVector2Array()
	for corner: Vector2 in [-side, side, way + side, way - side]:
		out.append(enemy.leap_from + ReaperAi.to_map(corner, spec))
	return out


# ---------- 石头 ----------

func _stone(on: CanvasItem, at: Vector2, lift: float, cell: Rect2, spin := 0.0, grow := 1.0) -> void:
	var tilt := roundf(spin / (PI / 8.0)) * PI / 8.0   # 转也一格一格转
	on.draw_set_transform_matrix(troop.field.spiders.grid_at(at) * Transform2D(tilt, Vector2.ONE * grow, 0.0, Vector2(0.0, -lift * RISE * 0.5).round()))
	on.draw_texture_rect_region(ART, Rect2((-cell.size * 0.5).round(), cell.size), cell)


## 抱着的石头。背对镜头时石头在身子后面，先画
func draw_held(on: CanvasItem, enemy, behind: bool) -> void:
	if enemy.act != "rock_throw" or enemy.hp <= 0.0 or behind != (sin(enemy.charge_angle) < -0.1):
		return
	var spec := ReaperAi.spec_of(enemy)
	var grab := ReaperAi.time_of("rock_throw", "grab", spec)
	if enemy.act_age < grab or enemy.act_age >= ReaperAi.time_of("rock_throw", "release", spec):
		return
	var hand := ColossusAi.held_at(enemy, spec)
	var out := clampf((enemy.act_age - grab) / (ReaperAi.time_of("rock_throw", "lift", spec) - grab), 0.0, 1.0)
	_stone(on, hand[0], hand[1], BIG, 0.0, lerpf(0.5, 1.0, out))


func draw_rocks(on: CanvasItem) -> void:
	for rock in troop.field.run.rocks:
		if rock.wait > 0.0 or rock.landed:
			continue
		var t: float = rock.progress()
		if rock.thrown:
			_stone(on, rock.from.lerp(rock.at, t), lerpf(rock.lift, 0.0, t) + 4.0 * 85.0 * t * (1.0 - t), BIG, t * TAU)
		elif rock.warn - rock.age < FALL:
			var k: float = 1.0 - (rock.warn - rock.age) / FALL
			_stone(on, rock.at, CEILING * (1.0 - k * k), SMALL, k * 2.0)

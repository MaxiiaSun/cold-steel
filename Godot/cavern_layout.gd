extends RefCounted
## 蛛巢深渊的房间格局：同一个种子、层数、房间坐标永远得到同一间房。
## 只算格子和摆放，不碰节点；碰撞由 dungeon.gd 用，画面由 cavern/cavern.gd 用。
## 参数在 data/dungeon.json 的 cavern 段。

const SHAPES := ["hall", "cavern", "cross", "hourglass", "bend", "ring", "twin", "gallery"]
## 另有 round：正圆的大厅，只给主题末层那间固定的首领房用，不参与发牌
const DIRECTIONS := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
const TRIES := 24
const VERSION := 3                               ## 生成规则改了、同一种子会得到别的房间时加一，旧存档据此重算地形

## 一间房的外形：进房之前就由种子定好，尺寸和门的位置都要看它
class Plan:
	var shape := "hall"
	var side := 1.0                              ## 左右、上下的朝向，1 或 -1
	var lift := 1.0
	var curve := PackedFloat32Array()            ## 长廊中线：每半格一个 y（格，相对房间中心）

## 一格贴着岩壁的地面。side 为岩壁在哪一边（北边优先，镜头只看得见朝南的岩面）
class Rim:
	var cell := Vector2i.ZERO
	var side := Vector2i.ZERO
	var rise := 0                                ## 往北连着几格岩石，越多岩面越高；四周都是地面的孤岛岩石很矮，记 1

const GROUND_FUNGI := ["mushroom", "mushroom2"]     ## 带柄的蘑菇：只从地里长；岩壁上的是 mush_wall
const FUNGI_GAP := 0.8                             ## 它们离岩石至少几格，再近看着就像贴在墙上


class Layout:
	var size := Vector2i.ZERO
	var shape := ""
	var heart := Vector2.ZERO                    ## 房间的中心点（格）：宝箱、货摊、休整点在这里。环形的正中是岩石，要挪开
	var floor_mask := PackedByteArray()          ## 1 = 洞窟地面（含门），0 = 岩石
	var floor_cells := 0
	var obstacles: Array[Dictionary] = []        ## 挡路的摆件：{kind, area}，靠着岩壁的另有 side（岩壁在哪一边）
	var egg_spots: Array[Rect2i] = []            ## 大卵可用的 2×1 位置，背靠北边的岩壁
	var egg_nooks: Array[Vector2] = []           ## 小卵可用的位置（格），紧贴岩壁，离巢近的排前面
	var nests: Array[Vector2] = []               ## 母蛛的巢（格）：卵、茧、尸骨都聚在这几处岩壁下
	var decor: Array[Dictionary] = []            ## 不挡路的摆件：{kind, pos（格）, flip, scale}
	var slabs: Array[Vector3] = []               ## 残留的神殿石板：格坐标圆心和半径
	var gardens: Array[Vector3] = []             ## 苔藓花圃：格坐标圆心和半径，长满矮草和菌菇
	var pools: Array[Vector3] = []               ## 浅水洼：格坐标圆心和半径

	func open(cell: Vector2i) -> bool:
		return cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y \
			and floor_mask[cell.y * size.x + cell.x] == 1

	func open_rect(rect: Rect2i) -> bool:
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				if not open(Vector2i(x, y)):
					return false
		return true


## doors: 方向 → 该侧门的两格；role: fight / boss / small
static func roll_size(rng: RandomNumberGenerator, spec: Dictionary, grow: Array) -> Vector2i:
	return Vector2i(roundi(rng.randi_range(int(spec.width[0]), int(spec.width[1])) * float(grow[0])),
		roundi(rng.randi_range(int(spec.height[0]), int(spec.height[1])) * float(grow[1])))


static func make_plan(shape: String, seed_value: int) -> Plan:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var plan := Plan.new()
	plan.shape = shape
	plan.side = 1.0 if rng.randf() < 0.5 else -1.0
	plan.lift = 1.0 if rng.randf() < 0.5 else -1.0
	return plan


static func _half(size: Vector2i) -> Vector2:
	return Vector2(size) * 0.5 - Vector2(1.5, 1.5)


## 房间中心点，落在外形最宽敞的地方
static func heart(plan: Plan, size: Vector2i) -> Vector2:
	var at := Vector2(size) * 0.5
	var half := _half(size)
	match plan.shape:
		"ring":
			at.y += plan.lift * half.y
		"twin":
			at += Vector2(plan.side * 0.56 * half.x, plan.side * plan.lift * 0.28 * half.y)
		"gallery":
			var x := 0.0 if plan.side < 0.0 else (half.x - LANE) / 3.0
			at += Vector2(x, _curve_y(plan, half, x))
	return Vector2(at.x, clampf(at.y, 5.5, size.y - 5.5))


const LANE := 3.8                                ## 长廊半宽（格）

static func _curve_y(plan: Plan, half: Vector2, x: float) -> float:
	var t := clampf(x / (half.x - LANE), -1.0, 1.0) * PI * 1.5
	return plan.lift * (half.y - LANE) * (sin(t) if plan.side > 0.0 else cos(t))


## 外形本身：小于 1 为地面。q 为离房间中心几格；fat 调过道粗细，让地面大小落进要求的范围
static func _field(plan: Plan, half: Vector2, q: Vector2, fat: float) -> float:
	var p := q / half
	var a := p.abs()
	var all := clampf(fat, 0.86, 1.04)            # 没有过道的外形，整体收放
	match plan.shape:
		"round":
			return q.length() / minf(half.x, half.y) / all
		"cavern":
			return pow(pow(a.x, 2.2) + pow(a.y, 2.2), 1.0 / 2.2) / all
		"cross":
			return minf(maxf(a.x, a.y / (0.38 * fat)), maxf(a.x / (0.27 * fat), a.y))
		"hourglass":
			var waist := 0.48 * fat
			return maxf(a.x, a.y / (waist + (1.0 - waist) * smoothstep(0.08, 0.6, a.x))) / all
		"bend":
			return maxf(maxf(a.x, a.y), 0.62 + minf(p.x * plan.side, p.y * plan.lift) * 2.0) / all
		"ring":
			var rock := (half - Vector2(7.4, 6.4) * fat).max(Vector2(2, 2))
			var outer := pow(pow(a.x, 2.8) + pow(a.y, 2.8), 1.0 / 2.8)
			var inner := pow(pow(absf(q.x) / rock.x, 2.4) + pow(absf(q.y) / rock.y, 2.4), 1.0 / 2.4)
			return maxf(outer, 1.0 + (1.0 - inner) * 1.3)
		"twin":
			var best := maxf(absf(q.y) / (2.9 * fat), a.x / 0.5)
			for s: float in [-1.0, 1.0]:
				var h := Vector2((p.x - s * 0.56) / (0.41 * minf(fat, 1.08)), (p.y - s * plan.lift * 0.28) / 0.70).abs()
				best = minf(best, pow(pow(h.x, 2.6) + pow(h.y, 2.6), 1.0 / 2.6))
			return best
		"gallery":
			if plan.curve.is_empty():
				for i in int(half.x * 4.0) + 1:
					plan.curve.append(_curve_y(plan, half, i * 0.5 - half.x))
			var near := INF
			var mid := roundi((q.x + half.x) * 2.0)
			for i in range(maxi(mid - 9, 0), mini(mid + 10, plan.curve.size())):
				var x := clampf(i * 0.5 - half.x, LANE - half.x, half.x - LANE)
				near = minf(near, Vector2(x - q.x, plan.curve[i] - q.y).length_squared())
			return sqrt(near) / (LANE * fat)
	return maxf(maxf(a.x, a.y), (a.x + a.y) * 0.60) / all


## 从这扇门往里直走几格能踏上外形的地面；走不到为 99
static func _inlet(plan: Plan, size: Vector2i, door: Vector2i, direction: Vector2i) -> int:
	var half := _half(size)
	var across := Vector2(absi(direction.y), absi(direction.x)) * 0.5
	for i in range(1, maxi(size.x, size.y)):
		var cell := door - direction * i
		if not Rect2i(Vector2i.ZERO, size).has_point(cell):
			break
		if _field(plan, half, Vector2(cell) + Vector2(0.5, 0.5) + across - Vector2(size) * 0.5, 1.0) < 0.72:
			return i
	return 99


## 门沿墙错开几格：只挑离地面近的位置，免得长过道把外形抹平
static func door_shift(plan: Plan, size: Vector2i, middle: Vector2i, direction: Vector2i, reach: float, rng: RandomNumberGenerator) -> int:
	var along := Vector2i(absi(direction.y), absi(direction.x))
	var span := int((size.x if along.x == 1 else size.y) * reach)
	var depth := {}
	var least := 99
	for s in range(-span, span + 1):
		var cell := middle + along * s
		if direction.x != 0:
			cell.x = 0 if direction.x < 0 else size.x - 1
		else:
			cell.y = 0 if direction.y < 0 else size.y - 1
		depth[s] = _inlet(plan, size, cell, direction)
		least = mini(least, depth[s])
	var good := depth.keys().filter(func(s: int) -> bool: return depth[s] <= least + 1)
	return good[rng.randi_range(0, good.size() - 1)]


static func build(plan: Plan, size: Vector2i, doors: Dictionary, spec: Dictionary, theme_props: Dictionary, seed_value: int) -> Layout:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var best: Layout = null
	var best_miss := INF
	var want: Array = spec.floor
	var fat := 1.0
	for i in TRIES:
		var layout := _carve(plan, size, doors, maxi(0, rng.randi_range(int(spec.mounds[0]), int(spec.mounds[1])) - i / 6), fat, rng)
		var miss := maxf(float(want[0]) - layout.floor_cells, layout.floor_cells - float(want[1]))
		if miss > 0.0:
			fat = clampf(fat * pow((float(want[0]) + float(want[1])) * 0.5 / layout.floor_cells, 0.7), 0.7, 1.5)
		for direction: Vector2i in doors:            # 哪扇门都得走得到
			if not layout.open(doors[direction][0]):
				miss += 5000.0
		if spec.get("roomy", false):                 # Boss 块头大：岩丘和墙之间不能只剩窄缝
			miss += maxf(0.0, float(spec.get("roomy_share", 0.62)) - _roomy_share(layout)) * 1000.0
		if miss < best_miss:
			best = layout
			best_miss = miss
		if miss <= 0.0:
			break
	_furnish(best, plan, doors, spec, theme_props, rng)
	return best


## 5×5 都空着的地方连成一片，占地面的几成
static func _roomy_share(layout: Layout) -> float:
	var w := layout.size.x
	var row := w + 1
	var sum := PackedInt32Array()                # 前缀和：一次减法就知道 5×5 是否全空
	sum.resize(row * (layout.size.y + 1))
	for y in layout.size.y:
		var run := 0
		for x in w:
			run += layout.floor_mask[y * w + x]
			sum[(y + 1) * row + x + 1] = sum[y * row + x + 1] + run
	var roomy := PackedByteArray()
	roomy.resize(layout.floor_mask.size())
	for y in range(2, layout.size.y - 2):
		for x in range(2, w - 2):
			if sum[(y + 3) * row + x + 3] - sum[(y - 2) * row + x + 3] - sum[(y + 3) * row + x - 2] + sum[(y - 2) * row + x - 2] == 25:
				roomy[y * w + x] = 1
	return _connected(roomy, layout.size, Vector2i(layout.heart)).count(1) / float(layout.floor_cells)


## 房间中部的岩丘：把大空地分成几块，能绕着打；四周留 2 格通路
static func _raise_mounds(mask: PackedByteArray, size: Vector2i, keep: Dictionary, count: int, rng: RandomNumberGenerator) -> void:
	for i in count:
		for attempt in 40:
			var r := Vector2(rng.randf_range(1.4, 2.9), rng.randf_range(1.2, 1.9))
			var at := Vector2(rng.randf_range(5.0, size.x - 5.0), rng.randf_range(5.0, size.y - 5.0))
			var tilt := rng.randf_range(-0.5, 0.5)
			var rock: Array[int] = []
			var fits := true
			for y in range(int(at.y - r.y) - 3, int(at.y + r.y) + 4):
				for x in range(int(at.x - r.x) - 3, int(at.x + r.x) + 4):
					var d := Vector2(x + 0.5, y + 0.5) - at
					d.y -= d.x * tilt * 0.5
					var inside := (d / r).length() < 1.0
					var near := (d / (r + Vector2(2.4, 2.4))).length() < 1.0
					if not near:
						continue
					var cell := Vector2i(x, y)
					if x < 1 or y < 1 or x >= size.x - 1 or y >= size.y - 1 or mask[y * size.x + x] == 0 or (inside and keep.has(cell)):
						fits = false
					elif inside:
						rock.append(y * size.x + x)
			if fits and rock.size() >= 4:
				for k in rock:
					mask[k] = 0
				break


static func _carve(plan: Plan, size: Vector2i, doors: Dictionary, mounds: int, fat: float, rng: RandomNumberGenerator) -> Layout:
	var layout := Layout.new()
	layout.size = size
	layout.shape = plan.shape
	layout.heart = heart(plan, size)
	layout.floor_mask.resize(size.x * size.y)
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.16
	var half := _half(size)
	var rough := 0.06 if plan.shape == "round" else 0.30      # 岩壁凹凸多大；圆厅太毛就看不出圆
	var mask := layout.floor_mask
	for y in range(2, size.y - 2):
		for x in range(2, size.x - 2):
			if _field(plan, half, Vector2(x + 0.5, y + 0.5) - Vector2(size) * 0.5, fat) + noise.get_noise_2d(x, y) * rough < 1.0:
				mask[y * size.x + x] = 1
	# 必须留空的地方：房间中心（宝箱、货摊、休整点）和每扇门通往地面的过道
	var keep := {}
	var middle := Vector2i(layout.heart)
	for y in range(-3, 4):
		for x in range(-4, 5):
			if absf(x) / 4.6 + absf(y) / 3.6 < 1.5:
				keep[middle + Vector2i(x, y)] = true
	if plan.shape == "twin":                      # 两厅之间的窄道不长岩丘
		for y in range(-2, 3):
			for x in range(-int(half.x * 0.3), int(half.x * 0.3) + 1):
				keep[Vector2i(size / 2) + Vector2i(x, y)] = true
	for direction: Vector2i in doors:
		_corridor(keep, plan, size, doors[direction], direction, middle)
	for i in 2:
		for cell: Vector2i in keep:
			mask[cell.y * size.x + cell.x] = 1
		mask = _smooth(mask, size)
	for cell: Vector2i in keep:
		mask[cell.y * size.x + cell.x] = 1
	_raise_mounds(mask, size, keep, mounds, rng)
	layout.floor_mask = _connected(mask, size, middle)
	layout.floor_cells = layout.floor_mask.count(1)
	return layout


## 门内 4 格宽的过道：直着进来，踏上地面后再多留 2 格；这个方向上没有地面才折向中心
static func _corridor(keep: Dictionary, plan: Plan, size: Vector2i, cells: Array, direction: Vector2i, middle: Vector2i) -> void:
	var inward := -direction
	var across := Vector2i(absi(inward.y), absi(inward.x))
	for cell: Vector2i in cells:
		keep[cell] = true
	var at: Vector2i = cells[0] + inward
	var reach := _inlet(plan, size, cells[0], direction)
	var straight := reach + 1
	if reach == 99:
		straight = absi((middle - at).x * inward.x + (middle - at).y * inward.y)
	for i in straight + 1:
		for lane in range(-1, 3):
			keep[at + inward * i + across * lane] = true
	if reach < 99:
		return
	var turn: Vector2i = at + inward * straight
	var gap := (middle - turn).x * across.x + (middle - turn).y * across.y
	for i in absi(gap) + 1:
		for lane in range(-1, 3):
			keep[turn + across * (i * signi(gap)) + inward * -absi(lane)] = true


static func _smooth(mask: PackedByteArray, size: Vector2i) -> PackedByteArray:
	var out := mask.duplicate()
	for y in range(1, size.y - 1):
		for x in range(1, size.x - 1):
			var k := y * size.x + x
			var near := mask[k - 1] + mask[k + 1] + mask[k - size.x] + mask[k + size.x] \
				+ mask[k - size.x - 1] + mask[k - size.x + 1] + mask[k + size.x - 1] + mask[k + size.x + 1]
			if x < 2 or y < 2 or x >= size.x - 2 or y >= size.y - 2:
				continue
			out[k] = 1 if near >= 5 else (0 if near <= 3 else mask[k])
	return out


static func _connected(mask: PackedByteArray, size: Vector2i, from: Vector2i) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(mask.size())
	var queue: Array[int] = [from.y * size.x + from.x]
	out[queue[0]] = 1
	var cursor := 0
	while cursor < queue.size():
		var k := queue[cursor]
		cursor += 1
		var x := k % size.x
		for step: int in [-1, 1, -size.x, size.x]:
			var n := k + step
			if n < 0 or n >= mask.size() or (step == -1 and x == 0) or (step == 1 and x == size.x - 1):
				continue
			if mask[n] == 1 and out[n] == 0:
				out[n] = 1
				queue.append(n)
	return out


# ---------------------------------------------------------------- 摆放

static func _furnish(layout: Layout, plan: Plan, doors: Dictionary, spec: Dictionary, props: Dictionary, rng: RandomNumberGenerator) -> void:
	var middle := Vector2i(layout.heart)
	var lanes := {}                               # 过道和中心不放挡路的东西
	for direction: Vector2i in doors:
		_corridor(lanes, plan, layout.size, doors[direction], direction, middle)
	var used := {}
	# 门两侧各一座火盆：照亮出口，远处也能看见门在哪
	for direction: Vector2i in doors:
		var cells: Array = doors[direction]
		var across := Vector2i(absi(direction.y), absi(direction.x))
		for cell: Vector2i in [cells[0] - across - direction, cells[1] + across - direction]:
			if layout.open(cell):
				layout.obstacles.append({"kind": "brazier", "area": Rect2i(cell, Vector2i.ONE)})
				used[cell] = true
	for item: Array in spec.get("set", []):          # 固定房里写死位置的大件：[种类, 左上角 x, y（离房间中心几格）, 宽, 高, 脚边散哪一组]
		var area := Rect2i(middle + Vector2i(int(item[1]), int(item[2])), Vector2i(int(item[3]), int(item[4])))
		var ob := {"kind": str(item[0]), "area": area}
		if item.size() > 5:
			ob.foot = str(item[5])
		layout.obstacles.append(ob)
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				used[Vector2i(x, y)] = true
	var per := float(layout.floor_cells)
	var clear := Vector2(float(spec.clear[0]), float(spec.clear[1]))
	var gap := int(spec.get("gap", 2))
	# 先定巢：两三处够高的岩壁。卵和茧都靠着岩壁、往巢边聚，背后是岩石，只需前面留出通路
	var rims := _find_rims(layout)
	_place_nests(layout, rims, doors, rng.randi_range(int(spec.nests[0]), int(spec.nests[1])), rng)
	var by_nest := _ranked(rims, layout.nests, 1.0, rng)
	for rim: Rim in by_nest:
		if layout.egg_spots.size() >= roundi(per / float(spec.cells_per_egg_spot)):
			break
		if rim.side == Vector2i.UP and rim.rise >= 3 and _claim_rim(layout, rim, 2, used, lanes, clear, gap):
			layout.egg_spots.append(Rect2i(rim.cell, Vector2i(2, 1)))
	var solids: Dictionary = props.solid
	if spec.has("solids"):                         # 只从这几种里抽
		solids = {}
		for kind: String in spec.solids:
			solids[kind] = props.solid[kind]
	var seen := {}
	for i in roundi(per / float(spec.cells_per_solid)):
		var kind := _pick(solids, rng, seen)
		if solids[kind].has("by"):                 # 茧靠巢，菌菇和晶体从别处的岩壁根长出来
			for rim: Rim in (by_nest if solids[kind].by == "nest" else _ranked(rims, layout.nests, -1.0, rng)):
				if _claim_rim(layout, rim, 1, used, lanes, clear, gap):
					layout.obstacles.append({"kind": kind, "area": Rect2i(rim.cell, Vector2i.ONE), "side": rim.side})
					break
			continue
		var foot: Array = solids[kind].size
		var area := _find_spot(layout, Vector2i(int(foot[0]), int(foot[1])), used, lanes, clear, gap, rng)
		if area.size.x > 0:
			layout.obstacles.append({"kind": kind, "area": area})
	for rim: Rim in by_nest:
		if layout.egg_nooks.size() >= int(spec.egg_nooks):
			break
		if _claim_rim(layout, rim, 1, used, lanes, clear, gap):
			layout.egg_nooks.append(against(rim.cell, rim.side, 0.3))
	for i in rng.randi_range(int(spec.pools[0]), int(spec.pools[1])):
		var cell := _random_floor(layout, rng)
		var wide := rng.randf_range(1.4, 2.7)
		var dry := (Vector2(cell - middle) / clear).length() > 1.0
		for other: Vector2i in used:                  # 卵、石柱、火盆不泡在水里
			dry = dry and Vector2(other - cell).length() > wide + 0.9
		if dry:
			layout.pools.append(Vector3(cell.x + 0.5, cell.y + 0.5, wide))
	for direction: Vector2i in doors:              # 门里一段石板路，场中再剩几块
		var gate: Array = doors[direction]
		var inside := (Vector2(gate[0]) + Vector2(gate[1])) * 0.5 + Vector2(0.5, 0.5) - Vector2(direction) * 1.0
		layout.slabs.append(Vector3(inside.x, inside.y, 3.2))
	for slab: Array in spec.get("slabs", []):       # 固定房的石板写死在数据里：[x, y, 半径]
		layout.slabs.append(Vector3(layout.heart.x + float(slab[0]), layout.heart.y + float(slab[1]), float(slab[2])))
	for i in (0 if spec.has("slabs") else 2):
		var cell := _random_floor(layout, rng)
		layout.slabs.append(Vector3(cell.x, cell.y, rng.randf_range(1.8, 3.0)))
	for i in rng.randi_range(int(spec.gardens[0]), int(spec.gardens[1])):
		var cell := _random_floor(layout, rng)
		var wide := rng.randf_range(1.5, 2.6)
		if (Vector2(cell - middle) / clear).length() > 1.0:
			layout.gardens.append(Vector3(cell.x + 0.5, cell.y + 0.5, wide))
	for pool in layout.pools:                      # 水边总是绿的
		layout.gardens.append(Vector3(pool.x, pool.y, pool.z + 1.3))
	_decorate(layout, spec, props, rims, used, lanes, clear, rng)


static func _find_spot(layout: Layout, foot: Vector2i, used: Dictionary, lanes: Dictionary, clear: Vector2,
		gap: int, rng: RandomNumberGenerator) -> Rect2i:
	var middle := layout.heart
	for attempt in 60:
		var at := Vector2i(rng.randi_range(3, layout.size.x - 3 - foot.x), rng.randi_range(3, layout.size.y - 3 - foot.y))
		var area := Rect2i(at, foot)
		if ((Vector2(at) + Vector2(foot) * 0.5 - middle) / clear).length() < 1.0:
			continue
		if not layout.open_rect(area.grow(gap)):
			continue
		var free := true
		for y in range(at.y - gap, at.y + foot.y + gap):
			for x in range(at.x - gap, at.x + foot.x + gap):
				var cell := Vector2i(x, y)
				if used.has(cell) or (area.has_point(cell) and lanes.has(cell)):
					free = false
		if not free:
			continue
		for y in range(at.y, at.y + foot.y):
			for x in range(at.x, at.x + foot.x):
				used[Vector2i(x, y)] = true
		return area
	return Rect2i()


## 贴着岩壁的地面格。南边的岩壁背对镜头，靠着它的东西看不见，不算
static func _find_rims(layout: Layout) -> Array[Rim]:
	var size := layout.size
	var solid := PackedByteArray()
	solid.resize(layout.floor_mask.size())
	for k in solid.size():
		solid[k] = 1 - layout.floor_mask[k]
	var outer := _connected(solid, size, Vector2i.ZERO)
	var rims: Array[Rim] = []
	for y in range(1, size.y - 1):
		for x in range(1, size.x - 1):
			var cell := Vector2i(x, y)
			if not layout.open(cell):
				continue
			var rim := Rim.new()
			rim.cell = cell
			for side: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
				if rim.side == Vector2i.ZERO and not layout.open(cell + side):
					rim.side = side
			if rim.side == Vector2i.ZERO:
				continue
			if rim.side == Vector2i.UP:
				rim.rise = 1
				if outer[(y - 1) * size.x + x] == 1:
					while rim.rise < 5 and not layout.open(cell + Vector2i.UP * (rim.rise + 1)):
						rim.rise += 1
			rims.append(rim)
	return rims


## 贴着岩壁的点（格）：离岩壁 off 格
static func against(cell: Vector2i, side: Vector2i, off: float) -> Vector2:
	return Vector2(cell) + Vector2(0.5, 0.5) + Vector2(side) * (0.5 - off)


static func _place_nests(layout: Layout, rims: Array[Rim], doors: Dictionary, count: int, rng: RandomNumberGenerator) -> void:
	for high: int in [4, 2]:                      # 先找够高的岩壁，没有再将就矮的
		for rim: Rim in _ranked(rims, [], 0.0, rng):
			if layout.nests.size() >= count:
				return
			var at := against(rim.cell, rim.side, 0.5)
			var fits := rim.side == Vector2i.UP and rim.rise >= high and at.distance_to(layout.heart) > 5.0
			for nest in layout.nests:
				fits = fits and nest.distance_to(at) > 10.0
			for direction: Vector2i in doors:
				fits = fits and Vector2(doors[direction][0]).distance_to(at) > 5.5
			if fits:
				layout.nests.append(at)


## 脚下是空地，而且离四周的岩石都有 FUNGI_GAP 格
static func _off_rock(layout: Layout, at: Vector2) -> bool:
	for y in range(floori(at.y - FUNGI_GAP), floori(at.y + FUNGI_GAP) + 1):
		for x in range(floori(at.x - FUNGI_GAP), floori(at.x + FUNGI_GAP) + 1):
			var cell := Vector2(x, y)
			if not layout.open(Vector2i(cell)) and at.distance_to(at.clamp(cell, cell + Vector2.ONE)) < FUNGI_GAP:
				return false
	return true


static func _nest_gap(layout_nests: Array[Vector2], at: Vector2) -> float:
	var near := 99.0
	for nest in layout_nests:
		near = minf(near, nest.distance_to(at))
	return near


## 打乱岩壁；pull 为 1 时离巢近的排前面，为 -1 时巢附近的排最后
static func _ranked(rims: Array[Rim], nests: Array[Vector2], pull: float, rng: RandomNumberGenerator) -> Array:
	var rows := []
	for i in rims.size():
		var near := _nest_gap(nests, Vector2(rims[i].cell) + Vector2(0.5, 0.5))
		var score := rng.randf()
		if pull > 0.0:
			score = near + score * 5.0
		elif pull < 0.0 and near < 5.0:
			score += 1.0
		rows.append([score, i])
	rows.sort()
	return rows.map(func(row: Array) -> Rim: return rims[row[1]])


## 靠着岩壁占 wide 格宽、1 格深：正前方空出 gap 格，左右不紧挨别的大件。占成返回 true
static func _claim_rim(layout: Layout, rim: Rim, wide: int, used: Dictionary, lanes: Dictionary, clear: Vector2, gap: int) -> bool:
	var out := -rim.side
	var across := Vector2i(absi(rim.side.y), absi(rim.side.x))
	if ((Vector2(rim.cell) + Vector2(0.5, 0.5) - layout.heart) / clear).length() < 1.0:
		return false
	for i in range(-1, wide + 1):
		for deep in gap + 1:
			var cell := rim.cell + across * i + out * deep
			if used.has(cell):
				return false
			if deep == 0 and (i < 0 or i >= wide):
				continue
			if not layout.open(cell) or (deep == 0 and (lanes.has(cell) or layout.open(cell + rim.side))):
				return false
	for i in wide:
		used[rim.cell + across * i] = true
	return true


static func _decorate(layout: Layout, spec: Dictionary, props: Dictionary, rims: Array[Rim], used: Dictionary, lanes: Dictionary,
		clear: Vector2, rng: RandomNumberGenerator) -> void:
	var middle := layout.heart
	var taken: Array[Vector2] = []
	var seen := {}
	# 蛛丝铺在卵和茧的脚下：这里是母蛛存粮的地方
	for spot in layout.egg_spots:
		_add(layout, taken, "web_floor", Vector2(spot.position) + Vector2(1.0, 0.9), rng, 0.0)
	for ob in layout.obstacles.duplicate():
		if ob.kind == "cocoon":
			_add(layout, taken, "web_floor", against(ob.area.position, ob.side, 0.8), rng, 0.0)
	_dress_nests(layout, props.nest, rims, used, lanes, taken, seen, rng)
	# 每件大东西脚边散几样相称的：祭坛石像边是烛火陶罐，岩石边是碎石菌菇，笼子肋骨边是尸骨
	for ob in layout.obstacles.duplicate():
		var group: String = ob.get("foot", props.solid.get(ob.kind, {}).get("foot", ""))
		if group.is_empty():
			continue
		var foot: Dictionary = props.foot[group]
		var area := Rect2(ob.area)
		for i in rng.randi_range(2, 4):
			var side := Vector2.from_angle(rng.randf_range(-0.3, PI + 0.3))
			var at := area.get_center() + side * (area.size * 0.5 + Vector2(0.3, 0.15))
			var kind := _pick(foot, rng, seen)
			if kind in GROUND_FUNGI:                   # 从地里长的，别贴在石柱上
				at += side * Vector2(0.55, 0.55)
				if not _off_rock(layout, at):
					continue
			if layout.open(Vector2i(at)) and not used.has(Vector2i(at)):
				_add(layout, taken, kind, at, rng, 0.55)
	# 花圃：密密一片矮草和蕨
	var garden: Dictionary = props.garden
	for g in layout.gardens:
		for i in roundi(g.z * g.z * float(spec.garden_density)):
			var at := Vector2(g.x, g.y) + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * g.z * 0.92
			if layout.open(Vector2i(at)) and not used.has(Vector2i(at)):
				_add(layout, taken, _pick(garden, rng, {}), at, rng, 0.42)
	# 岩壁：菌菇一片一片地长（damp 高的地方），巢附近只有蛛丝；其余是碎石、石笋、树根、蕨
	var damp := FastNoiseLite.new()
	damp.seed = rng.randi()
	damp.frequency = 0.11
	for rim: Rim in rims:
		var cell := rim.cell
		if used.has(cell):
			continue
		var at := against(cell, rim.side, 0.14)
		var near := _nest_gap(layout.nests, at)
		var wet := damp.get_noise_2d(cell.x, cell.y) > float(spec.damp) and near > 4.0
		var west := not layout.open(cell + Vector2i.LEFT)
		var east := not layout.open(cell + Vector2i.RIGHT)
		if rim.rise >= 4 and (west or east) and rng.randf() < float(spec.corner_webs):
			_add(layout, taken, "web_corner", Vector2(cell) + Vector2(0.0 if west else 1.0, 0.0), rng, 1.6, east and not west)
		elif rim.rise >= 3 and not lanes.has(cell):
			if wet and rng.randf() < 0.6:
				_add(layout, taken, "mush_wall", Vector2(at.x, cell.y), rng, 1.1)
			elif rim.rise >= 4 and rng.randf() < float(spec.wall_webs):
				_add(layout, taken, _pick(props.wall, rng, seen), Vector2(at.x, cell.y), rng, 2.6)
		if not lanes.has(cell) and rng.randf() < float(spec.edge_density):
			var kind := _pick(props.damp if wet else props.edge, rng, seen)
			if kind in GROUND_FUNGI:                   # 离开岩壁，长在前面的泥地上
				at = against(cell, rim.side, rng.randf_range(0.95, 1.5))
				if not _off_rock(layout, at) or used.has(Vector2i(at)) or lanes.has(Vector2i(at)):
					continue
			_add(layout, taken, kind, at, rng, 0.8)
	# 空地：只有碎石、矮草和零星碎骨，不挡路，免得大房间中间发空
	var ground: Dictionary = props.ground
	for i in roundi(layout.floor_cells / float(spec.cells_per_ground)):
		var cell := _random_floor(layout, rng)
		var at := Vector2(cell) + Vector2(rng.randf_range(0.25, 0.75), rng.randf_range(0.25, 0.75))
		if used.has(cell) or ((at - middle) / (clear * 0.75)).length() < 1.0:
			continue
		_add(layout, taken, _pick(ground, rng, seen), at, rng, 1.8)
	# 房间用途
	for item: Array in spec.get("center", []):
		var at := middle + Vector2(float(item[1]), float(item[2]))
		if layout.open(Vector2i(at)):
			layout.decor.append({"kind": str(item[0]), "pos": at, "flip": float(item[1]) > 0.0, "scale": 1.0})


## 巢：岩壁上挂着卵和蛛丝，旁边吊着茧，脚下是蜕壳、卵膜和吃剩的骨头
static func _dress_nests(layout: Layout, table: Dictionary, rims: Array[Rim], used: Dictionary, lanes: Dictionary,
		taken: Array[Vector2], seen: Dictionary, rng: RandomNumberGenerator) -> void:
	for nest in layout.nests:
		var hung := 0
		for rim: Rim in _ranked(rims, [nest], 1.0, rng):
			var off := (Vector2(rim.cell) + Vector2(0.5, 0.5)).distance_to(nest)
			if off > 4.5 or rim.side != Vector2i.UP or rim.rise < 3 or lanes.has(rim.cell):
				continue
			var kind: String = ["eggs_wall", "web_sheet", "eggs_wall", "cocoon_hang", "eggs_wall", "cocoon_hang"][hung % 6]
			if _add(layout, taken, kind, Vector2(rim.cell) + Vector2(0.5, 0.0), rng, 1.3):
				hung += 1
		for i in 9:
			var at := nest + Vector2(rng.randf_range(-4.0, 4.0), absf(rng.randfn(0.0, 1.1)) - 0.2)
			if layout.open(Vector2i(at)) and not used.has(Vector2i(at)) and not lanes.has(Vector2i(at)):
				var kind := _pick(table, rng, seen)
				if kind == "eggs":                     # 卵只堆在墙根，不撒在空地上
					if layout.open(Vector2i(at) + Vector2i.UP):
						continue
					at.y = floorf(at.y) + 0.15
				_add(layout, taken, kind, at, rng, 1.0)


## gap 格内已有别的东西就不摆，返回摆没摆成
static func _add(layout: Layout, taken: Array[Vector2], kind: String, at: Vector2, rng: RandomNumberGenerator,
		gap: float, flip: Variant = null) -> bool:
	for pool in layout.pools:
		if at.distance_to(Vector2(pool.x, pool.y)) < pool.z + 0.5:
			return false
	if gap > 0.0:
		for other in taken:
			if other.distance_to(at) < gap:
				return false
		taken.append(at)
	layout.decor.append({"kind": kind, "pos": at, "flip": rng.randf() < 0.5 if flip == null else bool(flip),
		"scale": rng.randf_range(0.85, 1.15)})
	return true


static func _random_floor(layout: Layout, rng: RandomNumberGenerator) -> Vector2i:
	for i in 200:
		var cell := Vector2i(rng.randi_range(2, layout.size.x - 3), rng.randi_range(2, layout.size.y - 3))
		if layout.open(cell):
			return cell
	return Vector2i(layout.heart)


## 按 weight 抽一种；seen 记着这间房里每种已抽中几次，抽得越多越不容易再中
static func _pick(table: Dictionary, rng: RandomNumberGenerator, seen: Dictionary) -> String:
	var total := 0.0
	for kind: String in table:
		total += float(table[kind].weight) / (1.0 + int(seen.get(kind, 0)))
	var roll := rng.randf() * total
	var picked: String = table.keys().back()
	for kind: String in table:
		roll -= float(table[kind].weight) / (1.0 + int(seen.get(kind, 0)))
		if roll <= 0.0:
			picked = kind
			break
	seen[picked] = int(seen.get(picked, 0)) + 1
	return picked

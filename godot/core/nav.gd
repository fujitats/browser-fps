class_name Nav
extends RefCounted
## ボットの道。マップの上を実際の動き(BodyPhysics.step_body)で試し歩きして、行ける所のつながりを作る。
## 道を手で書かないので、マップや跳ぶ高さを変えても、そのまま合う。JS 版 js/core/nav.js と同じ結果になる。

## ボットが道をたどる速さ(m/秒)。試し歩きも同じ速さで行う。
const TRAVEL_SPEED: float = Rules.WALK_SPEED * 0.7
const JUMP_HEIGHT: float = Rules.JUMP_SPEED * Rules.JUMP_SPEED / (2.0 * Rules.GRAVITY)
const AROUND: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]


class Spot extends RefCounted:
	var index: int
	var x: float
	var y: float
	var z: float
	## 行ける先。to・jump・cost は同じ番号どうしで1組
	var to: PackedInt32Array = PackedInt32Array()
	var jump: Array[bool] = []
	var cost: PackedFloat64Array = PackedFloat64Array()


## 道の1地点。jump はその地点へ跳んで上がること。
class PathPoint extends RefCounted:
	var x: float
	var y: float
	var z: float
	var jump: bool


## これから調べる地点。順位が小さい順、同じなら先に入れた順に取り出す。
class OpenHeap extends RefCounted:
	var _rank: PackedFloat64Array = PackedFloat64Array()
	var _order: PackedInt32Array = PackedInt32Array()
	var _spot: PackedInt32Array = PackedInt32Array()
	var _next_order: int = 0

	func is_empty() -> bool:
		return _rank.is_empty()

	func push(rank: float, spot: int) -> void:
		var i: int = _rank.size()
		_rank.append(rank)
		_order.append(_next_order)
		_spot.append(spot)
		_next_order += 1
		while i > 0: # 入れる所を空けながら上る。新しいものは同じ順位の中で最後なので、順位だけで比べられる
			var parent: int = (i - 1) >> 1
			if _rank[parent] <= rank:
				break
			_move(parent, i)
			i = parent
		_rank[i] = rank
		_order[i] = _next_order - 1
		_spot[i] = spot

	func pop() -> int:
		var first: int = _spot[0]
		var last: int = _rank.size() - 1
		var rank: float = _rank[last]
		var order: int = _order[last]
		var i: int = 0
		while true:
			var child: int = i * 2 + 1
			if child >= last:
				break
			if child + 1 < last and (_rank[child + 1] < _rank[child] or (_rank[child + 1] == _rank[child] and _order[child + 1] < _order[child])):
				child += 1
			if _rank[child] > rank or (_rank[child] == rank and _order[child] > order):
				break
			_move(child, i)
			i = child
		_move(last, i)
		_rank.resize(last)
		_order.resize(last)
		_spot.resize(last)
		return first

	func _move(from: int, to: int) -> void:
		_rank[to] = _rank[from]
		_order[to] = _order[from]
		_spot[to] = _spot[from]


## 1つのマップの道のつながり。
class Roads extends RefCounted:
	var number: int
	var spots: Array[Spot] = []
	## 升目ごとの地点の番号
	var cells: Array[PackedInt32Array] = []
	## マップの中心のまわりに180度回した所にある地点の番号
	var twins: PackedInt32Array = PackedInt32Array()
	## 互いに行き来できる地点(出現地点とつながる、ほとんどの地点)なら 1。そこから行ける地点(降りたら戻れない所も含む)なら 1
	var mutual: PackedByteArray = PackedByteArray()
	var within_reach: PackedByteArray = PackedByteArray()
	## 行けない地点ごとの、最も近づける所までの隔たり。調べ終わるまで探し続けずに済む
	var closest_gap: Dictionary[int, float] = {}
	## 調べ終えた、隣へのつながりの数。1地点につき AROUND の数だけある
	var linked: int = 0
	var ready: bool = false


## 作り終えたか、作りかけの道。マップの番号ごと
static var _made: Dictionary[int, Roads] = {}
## いまのマップの道
static var _roads: Roads = null


## いまのマップの道を用意する。まだなければ、作り終えるまで数秒止まる。試合中に止まって見えないよう、始める前に呼ぶ。
static func prepare() -> void:
	if _roads == null or _roads.number != Arena.number or not _roads.ready:
		_advance(Arena.number, INF)
		_roads = _made[Arena.number]


## 別のマップの道を、budget 秒だけ作り進める。作り終えていれば true。
## 試合中に毎回少しずつ呼んでおけば、マップを切り替えるときに止まらない。
static func prepare_ahead(number: int, budget: float) -> bool:
	if not (_made.has(number) and _made[number].ready):
		_advance(number, budget)
	return _made[number].ready


## 試し歩きはいまのマップの上で行うので、作っている間だけ、そのマップに切り替える。
static func _advance(number: int, budget: float) -> void:
	var playing: int = Arena.number
	var before: Roads = _roads
	Arena.use(number)
	if not _made.has(number):
		_made[number] = Roads.new()
		_made[number].number = number
	_roads = _made[number]
	_build(budget)
	_roads = before
	Arena.use(playing)


## 地点へまっすぐ向かうときの、差分に掛ける倍率。行き過ぎない。
static func _pace(dx: float, dz: float, dt: float) -> float:
	var dist: float = sqrt(dx * dx + dz * dz)
	return minf(TRAVEL_SPEED, dist / dt) / dist if dist > 0.0 else 0.0


## 地点へまっすぐ向かう、水平の速さ(x, z)。
static func toward(body: Body, x: float, z: float, dt: float) -> PackedFloat64Array:
	var dx: float = x - body.x
	var dz: float = z - body.z
	var k: float = _pace(dx, dz, dt)
	return PackedFloat64Array([dx * k, dz * k])


## その地点に着いて立っているか。
static func arrived(body: Body, x: float, y: float, z: float) -> bool:
	var dx: float = x - body.x
	var dz: float = z - body.z
	return body.on_ground and sqrt(dx * dx + dz * dz) < 0.2 and absf(y - body.y) < 0.2


## 何もない地面の上をまっすぐ行けるか。ほとんどの地点がこれで済み、試し歩きを省ける。
static func _open_ground(a: Spot, b: Spot) -> bool:
	if a.y != 0.0 or b.y != 0.0:
		return false
	var r: float = Rules.RADIUS + 0.01
	for box: MapBox in Arena.near(a.x, a.z): # 隣の地点までしか見ないので、近くの箱だけで足りる
		if box.y0 < Rules.HEIGHT and minf(a.x, b.x) - r < box.x1 and maxf(a.x, b.x) + r > box.x0 \
				and minf(a.z, b.z) - r < box.z1 and maxf(a.z, b.z) + r > box.z0:
			return false
	return true


## 隣の地点まで試しに動く。跳ぶなら最初に1回だけ跳ぶ。
static func _reaches(from: Spot, to: Spot, jump: bool) -> bool:
	var body: Body = Body.new()
	body.x = from.x
	body.y = from.y
	body.z = from.z
	var dt: float = 1.0 / 60.0
	for i: int in 60:
		var dx: float = to.x - body.x
		var dz: float = to.z - body.z
		var k: float = _pace(dx, dz, dt)
		var hit: int = BodyPhysics.step_body(body, dx * k, dz * k, jump and i == 0, dt)
		if arrived(body, to.x, to.y, to.z):
			return true
		if body.on_ground and hit != BodyPhysics.HIT_NONE: # 壁に止められた
			return false
	return false


static func _build(budget: float) -> void:
	var until: float = Time.get_ticks_usec() + budget * 1e6
	while _roads.cells.size() < Arena.SIZE * Arena.SIZE:
		_find_spots(_roads.cells.size())
		if Time.get_ticks_usec() >= until:
			return
	if _roads.twins.is_empty():
		for spot: Spot in _roads.spots:
			_roads.twins.append(_twin_of(spot))
	while _roads.linked < _roads.spots.size() * AROUND.size():
		_link_toward(_roads.spots[floori(float(_roads.linked) / AROUND.size())], AROUND[_roads.linked % AROUND.size()])
		_roads.linked += 1
		if Time.get_ticks_usec() >= until:
			return
	if not _roads.ready:
		_mark_reach()
		_roads.ready = true


## i 番目の升目で、立てる高さを探す。
static func _find_spots(i: int) -> void:
	var x: float = i % Arena.SIZE - Arena.HALF + 0.5
	var z: float = floori(float(i) / Arena.SIZE) - Arena.HALF + 0.5
	var floors: PackedFloat64Array = PackedFloat64Array([0.0])
	for b: MapBox in Arena.near(x, z):
		if b.under(x, z) and not floors.has(b.y1):
			floors.append(b.y1)
	var cell: PackedInt32Array = PackedInt32Array()
	for y: float in floors:
		if not BodyPhysics.fits(x, y, z, 0.0):
			continue
		var spot: Spot = Spot.new()
		spot.index = _roads.spots.size()
		spot.x = x
		spot.y = y
		spot.z = z
		cell.append(spot.index)
		_roads.spots.append(spot)
	_roads.cells.append(cell)


static func _link_toward(spot: Spot, d: Vector2i) -> void:
	var cx: float = spot.x + d.x
	var cz: float = spot.z + d.y
	if absf(cx) > Arena.HALF or absf(cz) > Arena.HALF:
		return
	for index: int in _roads.cells[Arena.cell_of(cz) * Arena.SIZE + Arena.cell_of(cx)]:
		_link(spot, _roads.spots[index], sqrt(float(d.x * d.x + d.y * d.y)))


## マップは180度回しても同じなので、回した所にある地点が必ずある。
static func _twin_of(spot: Spot) -> int:
	for index: int in _roads.cells[Arena.cell_of(-spot.z) * Arena.SIZE + Arena.cell_of(-spot.x)]:
		if _roads.spots[index].y == spot.y:
			return index
	return -1


## 行き来できる地点の印を付ける。
static func _mark_reach() -> void:
	var back: Array[PackedInt32Array] = []
	back.resize(_roads.spots.size())
	var ahead: Array[PackedInt32Array] = []
	for spot: Spot in _roads.spots:
		ahead.append(spot.to)
		for to: int in spot.to:
			back[to].append(spot.index)
	var start: int = _nearest(Arena.spawns[0].x, 0.0, Arena.spawns[0].y).index
	_roads.within_reach = _flood(start, ahead)
	_roads.mutual = _flood(start, back)
	for i: int in _roads.mutual.size():
		_roads.mutual[i] &= _roads.within_reach[i]


static func _flood(start: int, links: Array[PackedInt32Array]) -> PackedByteArray:
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(links.size())
	seen[start] = 1
	var open: PackedInt32Array = PackedInt32Array([start])
	while not open.is_empty():
		var at: int = open[-1]
		open.resize(open.size() - 1)
		for to: int in links[at]:
			if not seen[to]:
				seen[to] = 1
				open.append(to)
	return seen


static func _link(from: Spot, to: Spot, length: float) -> void:
	var rise: float = to.y - from.y
	if rise > JUMP_HEIGHT:
		return
	var jump: bool
	var twin: int = _roads.twins[from.index]
	if twin >= 0 and twin < from.index and _roads.twins[to.index] >= 0: # 回した所はもう試し歩きをしたので、結果を写す
		var found: int = _roads.spots[twin].to.find(_roads.twins[to.index])
		if found < 0:
			return
		jump = _roads.spots[twin].jump[found]
	else:
		jump = not _open_ground(from, to) and not _reaches(from, to, false)
		if jump and (rise <= Rules.STEP_HEIGHT or not _reaches(from, to, true)):
			return
	from.to.append(to.index)
	from.jump.append(jump)
	from.cost.append(length + (1.0 if jump else 0.0))


static func _nearest(x: float, y: float, z: float) -> Spot:
	var cx: int = Arena.cell_of(x)
	var cz: int = Arena.cell_of(z)
	var best: Spot = null
	var best_score: float = INF
	for iz: int in range(maxi(0, cz - 2), mini(Arena.SIZE - 1, cz + 2) + 1):
		for ix: int in range(maxi(0, cx - 2), mini(Arena.SIZE - 1, cx + 2) + 1):
			for index: int in _roads.cells[iz * Arena.SIZE + ix]:
				var spot: Spot = _roads.spots[index]
				# 高さの違いを重く見て、別の階の地点を選ばないようにする。跳んでいる途中に、横の木箱の上なども選ばない
				var higher: float = 10.0 if spot.y > y + Rules.STEP_HEIGHT else 0.0
				var score: float = _flat_distance(spot, x, z) + absf(spot.y - y) * 3.0 + higher
				if score < best_score:
					best = spot
					best_score = score
	return best


static func _gap(spot: Spot, goal: Spot) -> float:
	return _flat_distance(spot, goal.x, goal.z) + absf(spot.y - goal.y)


## start から goal へ行けないと分かっているときの、最も近づける所の隔たり。行けるか、分からなければ -1。
static func _least_gap(start: Spot, goal: Spot) -> float:
	if not _roads.mutual[start.index] or _roads.within_reach[goal.index]:
		return -1.0
	if not _roads.closest_gap.has(goal.index):
		var least: float = INF
		for spot: Spot in _roads.spots:
			if _roads.within_reach[spot.index]:
				least = minf(least, _gap(spot, goal))
		_roads.closest_gap[goal.index] = least
	return _roads.closest_gap[goal.index]


static func _flat_distance(spot: Spot, x: float, z: float) -> float:
	var dx: float = spot.x - x
	var dz: float = spot.z - z
	return sqrt(dx * dx + dz * dz)


## (x, y, z) から goal までに通る地点の列。行けない所へは、最も近づける所まで。
static func find_path(x: float, y: float, z: float, goal_x: float, goal_y: float, goal_z: float) -> Array[PathPoint]:
	prepare()
	var start: Spot = _nearest(x, y, z)
	var goal: Spot = _nearest(goal_x, goal_y, goal_z)
	var cost: PackedFloat64Array = PackedFloat64Array()
	cost.resize(_roads.spots.size())
	cost.fill(INF)
	var came: PackedInt32Array = PackedInt32Array()
	came.resize(_roads.spots.size())
	came.fill(-1)
	var came_jump: PackedByteArray = PackedByteArray()
	came_jump.resize(_roads.spots.size())
	var done: PackedByteArray = PackedByteArray()
	done.resize(_roads.spots.size())
	var open: OpenHeap = OpenHeap.new()
	var end: Spot = start
	var end_gap: float = _gap(start, goal)
	var least_gap: float = _least_gap(start, goal)
	cost[start.index] = 0.0
	open.push(0.0, start.index)
	while not open.is_empty():
		var spot: Spot = _roads.spots[open.pop()]
		if done[spot.index]:
			continue
		var gap: float = _gap(spot, goal)
		if gap < end_gap:
			end = spot
			end_gap = gap
		if spot == goal:
			end = goal
			break
		if gap == least_gap: # これより近づける所はない
			break
		done[spot.index] = 1
		for i: int in spot.to.size():
			var to: int = spot.to[i]
			var next: float = cost[spot.index] + spot.cost[i]
			if next >= cost[to]:
				continue
			cost[to] = next
			came[to] = spot.index
			came_jump[to] = 1 if spot.jump[i] else 0
			open.push(next + _flat_distance(_roads.spots[to], goal.x, goal.z), to)
	var path: Array[PathPoint] = []
	var at: int = end.index
	while at >= 0:
		var point: PathPoint = PathPoint.new()
		point.x = _roads.spots[at].x
		point.y = _roads.spots[at].y
		point.z = _roads.spots[at].z
		point.jump = came_jump[at] == 1
		path.append(point)
		at = came[at]
	path.reverse()
	return path

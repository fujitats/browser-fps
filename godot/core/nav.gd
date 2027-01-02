class_name Nav
extends RefCounted
## ボットの道案内。行ける所のつながり(RoadData)から、通る地点の列を探す。
## つながりは、作るのに数秒かかるので、前もって作ったものを読む(tests/export_roads.gd)。


class Spot extends RefCounted:
	var index: int
	var x: float
	var y: float
	var z: float
	## 行ける先。to・jump・cost は同じ番号どうしで1組
	var to: PackedInt32Array = PackedInt32Array()
	var jump: PackedByteArray = PackedByteArray()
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
	## 互いに行き来できる地点(出現地点とつながる、ほとんどの地点)なら 1。そこから行ける地点(降りたら戻れない所も含む)なら 1
	var mutual: PackedByteArray
	var within_reach: PackedByteArray
	## 行けない地点ごとの、最も近づける所までの隔たり。調べ終わるまで探し続けずに済む
	var closest_gap: Dictionary[int, float] = {}


## 読み終えた道。マップの番号ごと
static var _read: Dictionary[int, Roads] = {}
## いまのマップの道
static var _roads: Roads = null


static func jump_height() -> float:
	return Rules.JUMP_SPEED * Rules.JUMP_SPEED / (2.0 * Rules.GRAVITY)


## いまのマップの道を用意する。
static func prepare() -> void:
	if _roads == null or _roads.number != Arena.number:
		_roads = _roads_of(Arena.number)


## すべてのマップの道を読んでおく。試合中の切り替えで止まらないよう、始める前に呼ぶ。
static func prepare_all() -> void:
	for i: int in Arena.COUNT:
		_roads_of(Arena.FIRST + i)


static func _roads_of(number: int) -> Roads:
	if not _read.has(number):
		_read[number] = _unpack(number, load(RoadData.path_of(number)) as RoadData)
	return _read[number]


static func _unpack(number: int, data: RoadData) -> Roads:
	var roads: Roads = Roads.new()
	roads.number = number
	roads.mutual = data.mutual
	roads.within_reach = data.within_reach
	var link: int = 0
	for i: int in data.x.size():
		var spot: Spot = Spot.new()
		spot.index = i
		spot.x = data.x[i]
		spot.y = data.y[i]
		spot.z = data.z[i]
		spot.to = data.to.slice(link, data.links_end[i])
		spot.jump = data.jump.slice(link, data.links_end[i])
		spot.cost = data.cost.slice(link, data.links_end[i])
		link = data.links_end[i]
		roads.spots.append(spot)
	var first: int = 0
	for end: int in data.cells_end:
		roads.cells.append(PackedInt32Array(range(first, end)))
		first = end
	return roads


## 跳んで次の地点へ移るときに、ボットが進む速さ(m/秒)。走ったまま跳ぶと乗れない所があるので、ゆっくり進む。道を作るときの試し歩きも、この速さで行う
const HOP_SPEED: float = 4.2


## 地点へまっすぐ向かうときの、差分に掛ける倍率。行き過ぎない。
static func _pace(dx: float, dz: float, speed: float, dt: float) -> float:
	var dist: float = sqrt(dx * dx + dz * dz)
	return minf(speed, dist / dt) / dist if dist > 0.0 else 0.0


## 地点へまっすぐ speed m/秒で向かう、水平の速さ(x, z)。
static func toward(body: Body, x: float, z: float, speed: float, dt: float) -> PackedFloat64Array:
	var dx: float = x - body.x
	var dz: float = z - body.z
	var k: float = _pace(dx, dz, speed, dt)
	return PackedFloat64Array([dx * k, dz * k])


## その地点に着いて立っているか。
static func arrived(body: Body, x: float, y: float, z: float) -> bool:
	var dx: float = x - body.x
	var dz: float = z - body.z
	return body.on_ground and sqrt(dx * dx + dz * dz) < 0.2 and absf(y - body.y) < 0.2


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
			came_jump[to] = spot.jump[i]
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

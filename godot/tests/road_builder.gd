class_name RoadBuilder
extends RefCounted
## ボットの道(RoadData)を作る。マップの上を実際の動き(BodyPhysics.step_body)で試し歩きして、行ける所のつながりを調べる。
## 道を手で書かないので、マップや跳ぶ高さを変えても、作り直せばそのまま合う。1つのマップに数秒かかる。

const AROUND: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]


var spots: Array[Nav.Spot] = []
## 升目ごとの地点の番号
var cells: Array[PackedInt32Array] = []
## マップの中心のまわりに180度回した所にある地点の番号
var twins: PackedInt32Array = PackedInt32Array()
var mutual: PackedByteArray
var within_reach: PackedByteArray


## number のマップの道を作る。いまのマップは変えない。
static func build(number: int) -> RoadData:
	var playing: int = Arena.number
	Arena.use(number)
	var builder: RoadBuilder = RoadBuilder.new()
	builder._build()
	Arena.use(playing)
	return builder._pack()


func _build() -> void:
	for i: int in Arena.SIZE * Arena.SIZE:
		_find_spots(i)
	for spot: Nav.Spot in spots:
		twins.append(_twin_of(spot))
	for spot: Nav.Spot in spots:
		for d: Vector2i in AROUND:
			_link_toward(spot, d)
	_mark_reach()


func _pack() -> RoadData:
	var data: RoadData = RoadData.new()
	for spot: Nav.Spot in spots:
		data.x.append(spot.x)
		data.y.append(spot.y)
		data.z.append(spot.z)
		data.to.append_array(spot.to)
		data.jump.append_array(spot.jump)
		data.cost.append_array(spot.cost)
		data.links_end.append(data.to.size())
	var end: int = 0
	for cell: PackedInt32Array in cells:
		end += cell.size()
		data.cells_end.append(end)
	data.mutual = mutual
	data.within_reach = within_reach
	return data


## 何もない地面の上をまっすぐ行けるか。ほとんどの地点がこれで済み、試し歩きを省ける。
func _open_ground(a: Nav.Spot, b: Nav.Spot) -> bool:
	if a.y != 0.0 or b.y != 0.0:
		return false
	var r: float = Rules.RADIUS + 0.01
	for box: MapBox in Arena.near(a.x, a.z): # 隣の地点までしか見ないので、近くの箱だけで足りる
		if box.y0 < Rules.HEIGHT and minf(a.x, b.x) - r < box.x1 and maxf(a.x, b.x) + r > box.x0 \
				and minf(a.z, b.z) - r < box.z1 and maxf(a.z, b.z) + r > box.z0:
			return false
	return true


## 隣の地点まで試しに動く。跳ぶなら最初に1回だけ跳ぶ。
func _reaches(from: Nav.Spot, to: Nav.Spot, jump: bool) -> bool:
	var body: Body = Body.new()
	body.x = from.x
	body.y = from.y
	body.z = from.z
	var dt: float = 1.0 / 60.0
	for i: int in 60:
		var dx: float = to.x - body.x
		var dz: float = to.z - body.z
		var k: float = Nav._pace(dx, dz, Nav.HOP_SPEED, dt)
		var hit: int = BodyPhysics.step_body(body, dx * k, dz * k, jump and i == 0, dt)
		if Nav.arrived(body, to.x, to.y, to.z):
			return true
		if body.on_ground and hit != BodyPhysics.HIT_NONE: # 壁に止められた
			return false
	return false


## i 番目の升目で、立てる高さを探す。
func _find_spots(i: int) -> void:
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
		var spot: Nav.Spot = Nav.Spot.new()
		spot.index = spots.size()
		spot.x = x
		spot.y = y
		spot.z = z
		cell.append(spot.index)
		spots.append(spot)
	cells.append(cell)


func _link_toward(spot: Nav.Spot, d: Vector2i) -> void:
	var cx: float = spot.x + d.x
	var cz: float = spot.z + d.y
	if absf(cx) > Arena.HALF or absf(cz) > Arena.HALF:
		return
	for index: int in cells[Arena.cell_of(cz) * Arena.SIZE + Arena.cell_of(cx)]:
		_link(spot, spots[index], sqrt(float(d.x * d.x + d.y * d.y)))


## マップは180度回しても同じなので、回した所にある地点が必ずある。
func _twin_of(spot: Nav.Spot) -> int:
	for index: int in cells[Arena.cell_of(-spot.z) * Arena.SIZE + Arena.cell_of(-spot.x)]:
		if spots[index].y == spot.y:
			return index
	return -1


## 行き来できる地点の印を付ける。
func _mark_reach() -> void:
	var back: Array[PackedInt32Array] = []
	back.resize(spots.size())
	var ahead: Array[PackedInt32Array] = []
	for spot: Nav.Spot in spots:
		ahead.append(spot.to)
		for to: int in spot.to:
			back[to].append(spot.index)
	var start: int = cells[Arena.cell_of(Arena.spawns[0].y) * Arena.SIZE + Arena.cell_of(Arena.spawns[0].x)][0] # 出現地点の地面
	within_reach = _flood(start, ahead)
	mutual = _flood(start, back)
	for i: int in mutual.size():
		mutual[i] &= within_reach[i]


func _flood(start: int, links: Array[PackedInt32Array]) -> PackedByteArray:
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


func _link(from: Nav.Spot, to: Nav.Spot, length: float) -> void:
	var rise: float = to.y - from.y
	if rise > Nav.jump_height():
		return
	var jump: bool
	var twin: int = twins[from.index]
	if twin >= 0 and twin < from.index and twins[to.index] >= 0: # 回した所はもう試し歩きをしたので、結果を写す
		var found: int = spots[twin].to.find(twins[to.index])
		if found < 0:
			return
		jump = spots[twin].jump[found] == 1
	else:
		jump = not _open_ground(from, to) and not _reaches(from, to, false)
		if jump and (rise <= Rules.STEP_HEIGHT or not _reaches(from, to, true)):
			return
	from.to.append(to.index)
	from.jump.append(1 if jump else 0)
	from.cost.append(length + (1.0 if jump else 0.0))

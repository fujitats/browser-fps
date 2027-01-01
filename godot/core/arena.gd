class_name Arena
extends RefCounted
## いま使っているマップ。当たり判定・道・表示はここからマップを読むので、どのマップかを知らずに動く。
## マップは番号(1 から COUNT)で選び、use() で切り替える。形は map_….gd にある。
## どのマップも 62m 四方で、中心のまわりに180度回しても同じ形(どちらの側でも有利不利がない)。

## 中心から端まで。もとのマップの 22 から広げてあり、面積は (31 / 22)² = 1.99 倍
const HALF: float = 31.0
## 最初のマップの番号と、マップの数
const FIRST: int = 1
const COUNT: int = 6
## 画面に出すマップの名前。番号ごと
const NAMES: Dictionary[int, String] = {1: "屋上の町", 2: "塩の段丘", 3: "織り路地", 4: "渦巻きの塔", 5: "千本柱の庭", 6: "割れ谷の渡し"}

## 近くの箱を引く升目(1m ごと)に、余分に含める幅。体の半径と、1回の更新で動く距離の合計より大きくする
const NEAR_MARGIN: float = 1.5
const SIZE: int = int(HALF) * 2
## 弾や視線が通る箱を引く升目の幅(m)と、1辺の数。箱を探す範囲が、マップの広さによらず通り道だけで済む
const RAY_CELL: float = 2.0
const RAY_SIZE: int = int(HALF * 2.0 / RAY_CELL)


class BoxList extends RefCounted:
	var items: Array[MapBox] = []


## 1つのマップの中身。
class Layout extends RefCounted:
	var boxes: Array[MapBox]
	var spawns: Array[Vector2i]
	var waypoints: PackedFloat64Array
	var near: Array[BoxList]
	var on_ray: Array[BoxList]


## 一度作ったマップ。番号ごと
static var _layouts: Dictionary[int, Layout] = {}
## いまのマップの番号
static var number: int = 0
static var boxes: Array[MapBox]
## 人とボットが出る所(x, z)。どれも地面の上
static var spawns: Array[Vector2i]
## ボットが巡回で向かう地点。3つで1組の x, y, z
static var waypoints: PackedFloat64Array
static var _near: Array[BoxList]
static var _on_ray: Array[BoxList]


static func _static_init() -> void:
	use(FIRST)


## マップを切り替える。人やボットは動かさない。試合中は GameWorld.change_map() から呼ぶ。
static func use(p_number: int) -> void:
	if p_number == number:
		return
	var layout: Layout = _layout(p_number)
	number = p_number
	boxes = layout.boxes
	spawns = layout.spawns
	waypoints = layout.waypoints
	_near = layout.near
	_on_ray = layout.on_ray


static func _layout(p_number: int) -> Layout:
	assert(has(p_number))
	if not _layouts.has(p_number):
		_layouts[p_number] = _make(p_number)
	return _layouts[p_number]


## いまのマップを変えずに、番号のマップの箱を見る。
static func boxes_of(p_number: int) -> Array[MapBox]:
	return _layout(p_number).boxes


## 登録されているマップの番号。
static func numbers() -> Array[int]:
	var all: Array[int] = []
	all.assign(range(FIRST, FIRST + COUNT))
	return all


static func name_of(p_number: int) -> String:
	return NAMES.get(p_number, "マップ %d" % p_number)


static func has(p_number: int) -> bool:
	return p_number >= FIRST and p_number < FIRST + COUNT


## 次のマップの番号。最後の次は最初に戻る。
static func after(p_number: int) -> int:
	return p_number + 1 if has(p_number + 1) else FIRST


static func _make(p_number: int) -> Layout:
	var layout: Layout = Layout.new()
	match p_number:
		1:
			layout.boxes = RooftopsMap.boxes()
			layout.spawns = RooftopsMap.SPAWNS
			layout.waypoints = RooftopsMap.waypoints()
		2:
			layout.boxes = TerracesMap.boxes()
			layout.spawns = TerracesMap.SPAWNS
			layout.waypoints = TerracesMap.waypoints()
		3:
			layout.boxes = WeaveMap.boxes()
			layout.spawns = WeaveMap.SPAWNS
			layout.waypoints = WeaveMap.waypoints()
		4:
			layout.boxes = SpiralMap.boxes()
			layout.spawns = SpiralMap.SPAWNS
			layout.waypoints = SpiralMap.waypoints()
		5:
			layout.boxes = PillarsMap.boxes()
			layout.spawns = PillarsMap.SPAWNS
			layout.waypoints = PillarsMap.waypoints()
		6:
			layout.boxes = RavineMap.boxes()
			layout.spawns = RavineMap.SPAWNS
			layout.waypoints = RavineMap.waypoints()
	layout.near = _build_cells(layout.boxes, SIZE, 1.0, NEAR_MARGIN)
	# 境目を通る線を取りこぼさないよう、わずかに広げて入れる
	layout.on_ray = _build_cells(layout.boxes, RAY_SIZE, RAY_CELL, 1e-3)
	return layout


## (x, z) のそばにある箱。並び順は boxes と同じ。
static func near(x: float, z: float) -> Array[MapBox]:
	return _near[cell_of(z) * SIZE + cell_of(x)].items


## 弾や視線の升目 (ix, iz) に触れる箱。
static func on_ray(ix: int, iz: int) -> Array[MapBox]:
	return _on_ray[iz * RAY_SIZE + ix].items


static func ray_cell_of(v: float) -> int:
	return clampi(floori((v + HALF) / RAY_CELL), 0, RAY_SIZE - 1)


static func cell_of(v: float) -> int:
	return clampi(floori(v + HALF), 0, SIZE - 1)


## 幅 side の升目ごとに、margin だけ広げた範囲に触れる箱を集める。count は1辺の升目の数。
## 試合中にも作るので、箱ごとに、触れうる升目だけを見る。
static func _build_cells(all: Array[MapBox], count: int, side: float, margin: float) -> Array[BoxList]:
	var cells: Array[BoxList] = []
	for i: int in count * count:
		cells.append(BoxList.new())
	for b: MapBox in all:
		for iz: int in _touched(b.z0, b.z1, count, side, margin):
			var z: float = iz * side - HALF
			for ix: int in _touched(b.x0, b.x1, count, side, margin):
				var x: float = ix * side - HALF
				if b.x0 < x + side + margin and b.x1 > x - margin and b.z0 < z + side + margin and b.z1 > z - margin:
					cells[iz * count + ix].items.append(b)
	return cells


static func _touched(low: float, high: float, count: int, side: float, margin: float) -> Array:
	return range(maxi(0, floori((low - margin + HALF) / side) - 1), mini(count - 1, floori((high + margin + HALF) / side) + 1) + 1)

class_name Arena
extends RefCounted
## マップ。西側だけを書き、東側は中心のまわりに180度回して作る(どちらの側でも有利不利がない)。
## JS 版 js/core/map.js と同じ形・同じ並び順。並び順は当たり判定の結果に効くので変えない。

const HALF: float = 22.0

const WALL: int = 0x46536e
const CRATE: int = 0xb9824a
const BLOCK: int = 0x6f8f9f
const TOWER: int = 0x8a6fa8
const HOUSE: int = 0xa9a08c
const ROOF: int = 0x9a5a48
const STAIR: int = 0x8c94a3
const DECK: int = 0x7d6a52

const CEILING: float = 3.0
const ROOF_TOP: float = 3.3
const THICK: float = 0.4
const STEPS: int = 10

const SPAWNS: Array[Vector2i] = [
	Vector2i(-18, -18), Vector2i(18, 18), Vector2i(18, -18), Vector2i(-18, 18),
	Vector2i(0, -18), Vector2i(0, 18), Vector2i(-18, 0), Vector2i(18, 0),
]

## 近くの箱を引く升目(1m ごと)に、余分に含める幅。体の半径と、1回の更新で動く距離の合計より大きくする
const NEAR_MARGIN: float = 1.5
const SIZE: int = 44

static var boxes: Array[MapBox] = _build_boxes()
## ボットが巡回で向かう地点。3つで1組の x, y, z
static var waypoints: PackedFloat64Array = _build_waypoints()
static var _near: Array[BoxList] = _build_near()


class BoxList extends RefCounted:
	var items: Array[MapBox] = []


## (x, z) のそばにある箱。並び順は boxes と同じ。
static func near(x: float, z: float) -> Array[MapBox]:
	return _near[cell_of(z) * SIZE + cell_of(x)].items


static func cell_of(v: float) -> int:
	return clampi(floori(v + HALF), 0, SIZE - 1)


static func _box(x: float, z: float, w: float, d: float, h: float, color: int, y: float = 0.0) -> MapBox:
	return MapBox.new(x - w / 2.0, x + w / 2.0, z - d / 2.0, z + d / 2.0, y, y + h, color)


static func _span(x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, color: int) -> MapBox:
	return MapBox.new(x0, x1, z0, z1, y0, y1, color)


## 壁の1切れ。along_x なら x 方向に伸びる壁。
static func _piece(along_x: bool, at: float, a: float, b: float, y0: float, y1: float) -> MapBox:
	if along_x:
		return _span(a, b, at - THICK / 2.0, at + THICK / 2.0, y0, y1, HOUSE)
	return _span(at - THICK / 2.0, at + THICK / 2.0, a, b, y0, y1, HOUSE)


## 開口部つきの壁。openings は [始点, 終点, 下端, 上端] を位置の順に並べたもの。
static func _wall(along_x: bool, at: float, from: float, to: float, openings: Array[PackedFloat64Array]) -> Array[MapBox]:
	var pieces: Array[MapBox] = []
	var cursor: float = from
	for o: PackedFloat64Array in openings:
		pieces.append(_piece(along_x, at, cursor, o[0], 0.0, CEILING))
		pieces.append(_piece(along_x, at, o[0], o[1], o[3], CEILING))
		if o[2] > 0.0:
			pieces.append(_piece(along_x, at, o[0], o[1], 0.0, o[2]))
		cursor = o[1]
	pieces.append(_piece(along_x, at, cursor, to, 0.0, CEILING))
	return pieces


static func _window(a: float, b: float) -> PackedFloat64Array:
	return PackedFloat64Array([a, b, 1.0, 2.0])


static func _door(a: float, b: float) -> PackedFloat64Array:
	return PackedFloat64Array([a, b, 0.0, 2.3])


static func _build_west() -> Array[MapBox]:
	var west: Array[MapBox] = []
	# 屋根付きの建物(x -15〜-8、z -5〜5)。出入り口が3つ、窓が3つ
	west.append_array(_wall(false, -8.2, -5.0, 5.0, [_window(-4.0, -2.5), _door(-1.0, 1.0), _window(2.5, 4.0)]))
	west.append_array(_wall(false, -14.8, -5.0, 5.0, [_window(-1.5, 1.5)]))
	west.append_array(_wall(true, 4.8, -14.6, -8.4, [_door(-13.6, -11.9)]))
	west.append_array(_wall(true, -4.8, -14.6, -8.4, [_door(-11.1, -9.4)]))
	west.append(_span(-15.0, -8.0, -5.0, 5.0, CEILING, ROOF_TOP, ROOF))
	west.append(_box(-13.4, -3.0, 1.6, 1.6, 1.0, CRATE))
	# 屋上の低い壁。階段(z = 5 の東寄り)と橋(x = -8 の中央)の所は空けてある
	west.append(_span(-15.0, -14.7, -5.0, 5.0, ROOF_TOP, ROOF_TOP + 0.9, HOUSE))
	west.append(_span(-14.7, -8.0, -5.0, -4.7, ROOF_TOP, ROOF_TOP + 0.9, HOUSE))
	west.append(_span(-14.7, -10.2, 4.7, 5.0, ROOF_TOP, ROOF_TOP + 0.9, HOUSE))
	west.append(_span(-8.3, -8.0, -4.7, -2.0, ROOF_TOP, ROOF_TOP + 0.9, HOUSE))
	west.append(_box(-12.0, 1.0, 1.5, 1.5, 1.0, CRATE, ROOF_TOP))
	# 屋上への階段。z = 11 から北へ上る
	for i: int in STEPS:
		west.append(_span(-10.0, -8.0, 11.0 - (i + 1) * 0.6, 11.0 - i * 0.6, 0.0, ((i + 1) * ROOF_TOP) / STEPS, STAIR))
	# 低い通路。中はしゃがまないと通れず、上には木箱から上がれる
	west.append(_span(-4.0, 4.0, -11.4, -11.0, 0.0, 1.4, BLOCK))
	west.append(_span(-4.0, 4.0, -9.0, -8.6, 0.0, 1.4, BLOCK))
	west.append(_span(-4.0, 4.0, -11.4, -8.6, 1.4, 1.7, BLOCK))
	west.append(_box(0.0, -7.8, 1.6, 1.6, 0.9, CRATE))
	# 木箱
	west.append(_box(-3.0, 0.0, 2.0, 2.0, 1.0, CRATE))
	west.append(_box(-6.0, 5.0, 1.5, 1.5, 1.0, CRATE))
	west.append(_box(-8.0, -15.0, 2.0, 2.0, 1.0, CRATE))
	west.append(_box(-15.0, 8.0, 2.0, 2.0, 1.0, CRATE))
	west.append(_box(-13.0, -13.0, 3.0, 3.0, 1.8, CRATE))
	west.append(_box(-13.0, 13.0, 3.0, 3.0, 1.8, CRATE))
	# 橋の手すり(片側ずつ。もう片側は回した方が受け持つ)
	west.append(_span(-8.0, 8.0, -1.25, -1.1, ROOF_TOP, ROOF_TOP + 0.6, DECK))
	return west


static func _build_boxes() -> Array[MapBox]:
	var all: Array[MapBox] = [
		# 外周
		_box(0.0, -HALF - 0.5, HALF * 2.0 + 2.0, 1.0, 4.0, WALL), _box(0.0, HALF + 0.5, HALF * 2.0 + 2.0, 1.0, 4.0, WALL),
		_box(-HALF - 0.5, 0.0, 1.0, HALF * 2.0, 4.0, WALL), _box(HALF + 0.5, 0.0, 1.0, HALF * 2.0, 4.0, WALL),
		# 屋上どうしをつなぐ橋と、その支え
		_span(-8.0, 8.0, -1.25, 1.25, CEILING, ROOF_TOP, DECK),
		_box(0.0, 0.0, 2.5, 2.5, CEILING, TOWER),
	]
	var west: Array[MapBox] = _build_west()
	all.append_array(west)
	for b: MapBox in west:
		all.append(b.turned())
	return all


static func _build_waypoints() -> PackedFloat64Array:
	var west: PackedFloat64Array = PackedFloat64Array([
		-18, 0, -18, -18, 0, 18, 0, 0, -18, -18, 0, 0, -18, 0, -9, -18, 0, 9, -9, 0, -18, -9, 0, 18,
		-6, 0, -6, 0, 0, -5, -6, 0, 2, -6, 0, -13, -6, 0, 8,
		# 建物の中と出入り口
		-6, 0, 0, -10, 0, 0, -12.75, 0, 3, -12.75, 0, 6.5, -10.25, 0, -3, -10.25, 0, -6.5,
		# 階段・屋上・橋
		-9, 0, 12.2, -9, ROOF_TOP, 3.5, -13, ROOF_TOP, -3, -9.5, ROOF_TOP, 0, -4, ROOF_TOP, 0,
	])
	var all: PackedFloat64Array = west.duplicate()
	for i: int in range(0, west.size(), 3):
		all.append_array(PackedFloat64Array([-west[i], west[i + 1], -west[i + 2]]))
	return all


static func _build_near() -> Array[BoxList]:
	var cells: Array[BoxList] = []
	for i: int in SIZE * SIZE:
		var x: float = i % SIZE - HALF
		var z: float = floori(float(i) / SIZE) - HALF
		var list: BoxList = BoxList.new()
		for b: MapBox in boxes:
			if b.x0 < x + 1.0 + NEAR_MARGIN and b.x1 > x - NEAR_MARGIN and b.z0 < z + 1.0 + NEAR_MARGIN and b.z1 > z - NEAR_MARGIN:
				list.items.append(b)
		cells.append(list)
	return cells

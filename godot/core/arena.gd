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

## 1階ぶんの高さと、壁の厚さ
const FLOOR: float = 3.3
const THICK: float = 0.4
## 2階の床・橋と、いちばん高い屋上
const LEVEL2: float = FLOOR
const TOP: float = FLOOR * 2.0
const SLAB: float = 0.3
const DECK_THICK: float = 0.4
const STEP_DEPTH: float = 0.6
const STEP_RISE: float = FLOOR / 10.0
## いちばん高い所は、立つと下から撃たれるように低くする
const HIGH_RAIL: float = 0.6
const TUNNEL_TOP: float = 1.7

## 階段が上る向き
enum Toward { X_PLUS, X_MINUS, Z_PLUS, Z_MINUS }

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


## 開口部つきの、1階ぶんの壁。openings は [始点, 終点, 下端, 上端] を位置の順に並べたもの。base は床の高さ。
static func _wall(along_x: bool, at: float, from: float, to: float, openings: Array[PackedFloat64Array], base: float = 0.0) -> Array[MapBox]:
	var ceiling: float = FLOOR - SLAB
	var pieces: Array[MapBox] = []
	var cursor: float = from
	for o: PackedFloat64Array in openings:
		if o[0] > cursor:
			pieces.append(_piece(along_x, at, cursor, o[0], base, base + ceiling))
		pieces.append(_piece(along_x, at, o[0], o[1], base + o[3], base + ceiling))
		if o[2] > 0.0:
			pieces.append(_piece(along_x, at, o[0], o[1], base, base + o[2]))
		cursor = o[1]
	if to > cursor:
		pieces.append(_piece(along_x, at, cursor, to, base, base + ceiling))
	return pieces


## 階段。範囲を toward へ向かって from から to まで上る。
## 上り始めの床から見て、下を立って通れる高さになった段は板だけにする。solid なら、どの段も床まで詰める。
static func _stairs(x0: float, x1: float, z0: float, z1: float, toward: Toward, from: float, to: float, solid: bool = false) -> Array[MapBox]:
	var steps: Array[MapBox] = []
	var count: int = roundi((to - from) / STEP_RISE)
	for i: int in count:
		var top: float = from + ((i + 1) * (to - from)) / count
		var near_edge: float = i * STEP_DEPTH
		var far_edge: float = near_edge + STEP_DEPTH
		var bottom: float = top - DECK_THICK if not solid and top - DECK_THICK - from >= 1.9 else from
		match toward:
			Toward.X_PLUS:
				steps.append(_span(x0 + near_edge, x0 + far_edge, z0, z1, bottom, top, STAIR))
			Toward.X_MINUS:
				steps.append(_span(x1 - far_edge, x1 - near_edge, z0, z1, bottom, top, STAIR))
			Toward.Z_PLUS:
				steps.append(_span(x0, x1, z0 + near_edge, z0 + far_edge, bottom, top, STAIR))
			Toward.Z_MINUS:
				steps.append(_span(x0, x1, z1 - far_edge, z1 - near_edge, bottom, top, STAIR))
	return steps


static func _deck(x0: float, x1: float, z0: float, z1: float, top: float) -> MapBox:
	return _span(x0, x1, z0, z1, top - DECK_THICK, top, DECK)


## 床の縁の低い壁。
static func _rail(x0: float, x1: float, z0: float, z1: float, floor_y: float, height: float, color: int = HOUSE) -> MapBox:
	return _span(x0, x1, z0, z1, floor_y, floor_y + height, color)


static func _window(a: float, b: float) -> PackedFloat64Array:
	return PackedFloat64Array([a, b, 1.0, 2.0])


static func _door(a: float, b: float) -> PackedFloat64Array:
	return PackedFloat64Array([a, b, 0.0, 2.3])


static func _build_west() -> Array[MapBox]:
	var west: Array[MapBox] = []
	# ---- 2階建ての建物(x -15〜-8、z -5〜5)。1階は出入り口が3つ、窓が3つ ----
	west.append_array(_wall(false, -8.2, -5.0, 5.0, [_window(-4.0, -2.5), _door(-1.0, 1.0), _window(2.5, 4.0)]))
	west.append_array(_wall(false, -14.8, -5.0, 5.0, [_window(-1.5, 1.5)]))
	west.append_array(_wall(true, 4.8, -14.6, -8.4, [_door(-13.6, -11.9)]))
	west.append_array(_wall(true, -4.8, -14.6, -8.4, [_door(-11.1, -9.4)]))
	west.append(_span(-15.0, -8.0, -5.0, 5.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	west.append(_box(-13.4, -3.0, 1.6, 1.6, 1.0, CRATE))
	# 2階。東は中央の橋、西は屋上への階段、南は見張り台と地上への階段、北は離れへ出る
	west.append_array(_wall(false, -8.2, -5.0, 5.0, [_window(-4.0, -2.5), _door(-1.0, 1.0), _window(2.5, 4.0)], LEVEL2))
	west.append_array(_wall(false, -14.8, -5.0, 5.0, [_window(-4.4, -2.9), _door(2.9, 4.4)], LEVEL2))
	west.append_array(_wall(true, 4.8, -14.6, -8.4, [_door(-13.6, -11.9), _door(-10.0, -8.4)], LEVEL2))
	west.append_array(_wall(true, -4.8, -14.6, -8.4, [_door(-11.1, -9.4)], LEVEL2))
	west.append(_span(-15.0, -8.0, -5.0, 5.0, TOP - SLAB, TOP, ROOF))
	west.append(_box(-12.0, 1.0, 1.5, 1.5, 1.0, CRATE, LEVEL2))
	# 屋上。上り口は西の階段・離れからの階段・上の橋の3つ
	west.append(_rail(-15.0, -14.7, -3.4, 5.0, TOP, HIGH_RAIL))
	west.append(_rail(-14.7, -8.0, 4.7, 5.0, TOP, HIGH_RAIL))
	west.append(_rail(-12.6, -8.0, -5.0, -4.7, TOP, HIGH_RAIL))
	west.append(_rail(-8.3, -8.0, -4.7, 2.6, TOP, HIGH_RAIL))
	west.append(_box(-11.2, 0.0, 1.6, 2.0, 1.8, BLOCK, TOP))
	west.append(_box(-9.5, -3.5, 1.0, 1.0, 1.0, CRATE, TOP))
	# 地上から2階への階段。z = 11 から北へ上る
	west.append_array(_stairs(-10.0, -8.0, 5.0, 11.0, Toward.Z_MINUS, 0.0, LEVEL2, true))
	# 2階の西の踊り場から屋上への階段
	west.append(_deck(-16.5, -15.0, 2.6, 4.8, LEVEL2))
	west.append_array(_stairs(-16.5, -15.0, -3.4, 2.6, Toward.Z_MINUS, LEVEL2, TOP))
	west.append(_deck(-16.5, -15.0, -5.0, -3.4, TOP))
	# ---- 離れ(x -14〜-7、z -14.5〜-9)。1階建てで、上は広場 ----
	west.append_array(_wall(false, -7.2, -14.5, -9.0, [_door(-13.1, -11.5)]))
	west.append_array(_wall(false, -13.8, -14.5, -9.0, [_door(-11.5, -9.9)]))
	west.append_array(_wall(true, -9.2, -13.6, -7.4, [_door(-12.4, -10.7)]))
	west.append_array(_wall(true, -14.3, -13.6, -7.4, []))
	west.append(_span(-14.0, -7.0, -14.5, -9.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	west.append(_box(-8.2, -10.2, 1.2, 1.2, 1.0, CRATE))
	west.append(_rail(-14.0, -13.7, -14.5, -11.0, LEVEL2, 0.9))
	west.append(_rail(-13.7, -13.4, -14.5, -14.2, LEVEL2, 0.9))
	west.append(_rail(-12.0, -7.0, -14.5, -14.2, LEVEL2, 0.9))
	west.append(_rail(-7.3, -7.0, -14.2, -11.4, LEVEL2, 0.9))
	west.append(_rail(-7.3, -7.0, -10.0, -9.0, LEVEL2, 0.9))
	west.append(_rail(-9.4, -7.3, -9.3, -9.0, LEVEL2, 0.9))
	west.append(_box(-9.3, -12.7, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	# 地上から離れの上への階段(北側を西へ上る)と、離れの上から建物の屋上への階段、2階どうしの橋
	west.append_array(_stairs(-12.0, -6.0, -15.9, -14.5, Toward.X_MINUS, 0.0, LEVEL2, true))
	west.append(_span(-13.4, -12.0, -15.9, -14.5, 0.0, LEVEL2, STAIR))
	west.append_array(_stairs(-14.0, -12.6, -11.0, -5.0, Toward.Z_PLUS, LEVEL2, TOP))
	west.append(_deck(-11.1, -9.4, -9.0, -5.0, LEVEL2))
	# ---- 見張り台(x -14.5〜-11、z 8〜11.7)。建物の2階から渡る ----
	west.append(_deck(-13.6, -11.9, 5.0, 8.0, LEVEL2))
	west.append(_deck(-14.5, -11.0, 8.0, 11.7, LEVEL2))
	west.append(_span(-14.5, -14.1, 11.3, 11.7, 0.0, LEVEL2 - DECK_THICK, BLOCK))
	west.append(_span(-11.4, -11.0, 11.3, 11.7, 0.0, LEVEL2 - DECK_THICK, BLOCK))
	west.append(_span(-11.4, -11.0, 8.0, 8.4, 0.0, LEVEL2 - DECK_THICK, BLOCK))
	west.append(_rail(-14.5, -14.2, 8.0, 11.7, LEVEL2, 0.9))
	west.append(_rail(-14.2, -11.0, 11.4, 11.7, LEVEL2, 0.9))
	west.append(_rail(-11.3, -11.0, 8.0, 10.0, LEVEL2, 0.9))
	# ---- 低い通路。中はしゃがまないと通れず、上には木箱から上がれる ----
	west.append(_span(-4.0, 4.0, -11.4, -11.0, 0.0, 1.4, BLOCK))
	west.append(_span(-4.0, 4.0, -9.0, -8.6, 0.0, 1.4, BLOCK))
	west.append(_span(-4.0, 4.0, -11.4, -8.6, 1.4, TUNNEL_TOP, BLOCK))
	west.append(_box(0.0, -7.8, 1.6, 1.6, 0.9, CRATE))
	# 通路の上から、西の離れと東の見張り台へ上る階段と橋
	west.append_array(_stairs(-4.0, -1.0, -11.4, -10.0, Toward.X_MINUS, TUNNEL_TOP, LEVEL2))
	west.append(_deck(-7.0, -4.0, -11.4, -10.0, LEVEL2))
	west.append_array(_stairs(1.0, 4.0, -11.4, -10.0, Toward.X_PLUS, TUNNEL_TOP, LEVEL2))
	# 地上からの階段の上を横切る。上る人の頭がつかえないよう、階段の下の端に寄せる
	west.append(_deck(4.0, 11.0, -11.7, -10.3, LEVEL2))
	west.append(_rail(4.0, 11.0, -11.7, -11.55, LEVEL2, 0.6, DECK))
	# ---- 中央。地上から橋への階段と、屋上どうしをつなぐ折れた上の橋 ----
	west.append_array(_stairs(-5.5, -4.0, 1.25, 7.25, Toward.Z_MINUS, 0.0, LEVEL2))
	west.append(_rail(-8.0, -5.5, 1.1, 1.25, LEVEL2, 0.6, DECK))
	west.append(_rail(-4.0, 8.0, 1.1, 1.25, LEVEL2, 0.6, DECK))
	west.append(_deck(-8.0, -1.6, 2.6, 4.2, TOP))
	west.append(_rail(-8.0, -1.6, 4.05, 4.2, TOP, HIGH_RAIL, DECK))
	west.append(_span(-1.45, -0.95, 3.35, 3.85, 0.0, TOP - DECK_THICK, TOWER))
	west.append(_span(0.95, 1.45, 3.35, 3.85, 0.0, TOP - DECK_THICK, TOWER))
	# 上の橋の真ん中の目隠し。もう片方は回した方が受け持つ
	west.append(_span(-1.6, -0.2, 1.1, 1.4, TOP, TOP + 1.8, BLOCK))
	# ---- 木箱と、外側の通り道の見通しを切る箱 ----
	west.append(_box(-3.0, 0.0, 2.0, 2.0, 1.0, CRATE))
	west.append(_box(-2.3, 6.0, 1.5, 1.5, 1.0, CRATE))
	west.append(_box(-15.0, 8.0, 2.0, 2.0, 1.0, CRATE))
	west.append(_box(-13.0, 14.5, 3.0, 3.0, 1.8, CRATE))
	west.append(_box(-20.9, 9.0, 2.2, 2.0, 1.8, BLOCK))
	west.append(_box(-20.9, -8.0, 2.2, 2.0, 1.8, BLOCK))
	west.append(_box(-9.0, -20.9, 2.0, 2.2, 1.8, BLOCK))
	west.append(_box(-6.0, 20.9, 2.0, 2.2, 1.8, BLOCK))
	west.append(_box(3.2, -15.9, 2.0, 1.6, 1.8, BLOCK))
	west.append(_box(-15.9, -8.6, 1.6, 1.6, 1.8, BLOCK))
	return west


static func _build_boxes() -> Array[MapBox]:
	var all: Array[MapBox] = [
		# 外周
		_box(0.0, -HALF - 0.5, HALF * 2.0 + 2.0, 1.0, 8.0, WALL), _box(0.0, HALF + 0.5, HALF * 2.0 + 2.0, 1.0, 8.0, WALL),
		_box(-HALF - 0.5, 0.0, 1.0, HALF * 2.0, 8.0, WALL), _box(HALF + 0.5, 0.0, 1.0, HALF * 2.0, 8.0, WALL),
		# 2階どうしをつなぐ橋と、その支え。真上に、上の橋の真ん中の床
		_deck(-8.0, 8.0, -1.25, 1.25, LEVEL2),
		_box(0.0, 0.0, 2.5, 2.5, LEVEL2 - DECK_THICK, TOWER),
		_deck(-1.6, 1.6, -4.2, 4.2, TOP),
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
		# 階段・2階・橋
		-9, 0, 12.2, -9, LEVEL2, 3.5, -13, LEVEL2, -3, -9.5, LEVEL2, 0, -4, LEVEL2, 0,
		# 離れの中と上・見張り台・見張り台からの橋
		-10.5, 0, -11.5, -11, LEVEL2, -11.5, -12.5, LEVEL2, 9.5, -6, LEVEL2, 10.7,
		# 屋上・上の橋
		-9.5, TOP, 2.5, -13.5, TOP, -2, -1, TOP, 3,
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

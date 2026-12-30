class_name Arena
extends RefCounted
## マップ。西側だけを書き、東側は中心のまわりに180度回して作る(どちらの側でも有利不利がない)。
## 広さは JS 版 js/core/map.js の約2倍で、Godot 版だけの地形。真ん中(もとの 44m 四方)は JS 版と同じ形で、そのまわりに外側の区画を足す。
## 並び順は当たり判定の結果に効く。形か順を変えたら、tests/export_arena.gd と tools/golden.mjs で記録を作り直す。

## 中心から端まで。JS 版は 22 で、面積は (31 / 22)² = 1.99 倍
const HALF: float = 31.0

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
	# 外側の区画
	Vector2i(-29, -29), Vector2i(29, 29), Vector2i(29, -29), Vector2i(-29, 29),
	Vector2i(-9, -29), Vector2i(9, 29), Vector2i(-28, -10), Vector2i(28, 10),
]

## 近くの箱を引く升目(1m ごと)に、余分に含める幅。体の半径と、1回の更新で動く距離の合計より大きくする
const NEAR_MARGIN: float = 1.5
const SIZE: int = int(HALF) * 2
## 弾や視線が通る箱を引く升目の幅(m)と、1辺の数。箱を探す範囲が、マップの広さによらず通り道だけで済む
const RAY_CELL: float = 2.0
const RAY_SIZE: int = int(HALF * 2.0 / RAY_CELL)

static var boxes: Array[MapBox] = _build_boxes()
## ボットが巡回で向かう地点。3つで1組の x, y, z
static var waypoints: PackedFloat64Array = _build_waypoints()
static var _near: Array[BoxList] = _build_cells(SIZE, 1.0, NEAR_MARGIN)
## 境目を通る線を取りこぼさないよう、わずかに広げて入れる
static var _on_ray: Array[BoxList] = _build_cells(RAY_SIZE, RAY_CELL, 1e-3)


class BoxList extends RefCounted:
	var items: Array[MapBox] = []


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


## 外側の区画の西半分と北。真ん中の建物とは、2階の高さの橋でつながる。
static func _build_outer() -> Array[MapBox]:
	var outer: Array[MapBox] = []
	# ---- 北西の倉庫(x -27〜-20、z -27〜-21)。北の階段と、離れからの橋で屋上に上がる ----
	outer.append_array(_wall(false, -20.2, -27.0, -21.0, [_door(-25.0, -23.3)]))
	outer.append_array(_wall(false, -26.8, -27.0, -21.0, [_window(-25.0, -23.0)]))
	outer.append_array(_wall(true, -21.2, -26.6, -20.4, [_door(-25.0, -23.3)]))
	outer.append_array(_wall(true, -26.8, -26.6, -20.4, []))
	outer.append(_span(-27.0, -20.0, -27.0, -21.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	outer.append(_box(-25.5, -25.4, 1.4, 1.4, 1.0, CRATE))
	outer.append_array(_stairs(-26.0, -20.0, -28.6, -27.0, Toward.X_MINUS, 0.0, LEVEL2, true))
	outer.append(_rail(-27.0, -26.7, -27.0, -21.0, LEVEL2, 0.9))
	outer.append(_rail(-26.7, -20.0, -21.3, -21.0, LEVEL2, 0.9))
	outer.append(_rail(-20.3, -20.0, -27.0, -23.4, LEVEL2, 0.9))
	outer.append(_rail(-24.3, -20.3, -27.0, -26.7, LEVEL2, 0.9))
	outer.append(_box(-22.7, -24.7, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	# 倉庫・離れ・北の長屋の屋上をつなぐ橋
	outer.append(_deck(-20.0, -12.0, -23.2, -21.6, LEVEL2))
	outer.append(_rail(-20.0, -13.4, -23.2, -23.05, LEVEL2, 0.6, DECK))
	outer.append(_deck(-13.4, -12.0, -21.6, -15.9, LEVEL2))
	outer.append(_deck(-13.4, -12.0, -26.0, -23.2, LEVEL2))
	outer.append(_deck(-12.0, -6.0, -26.0, -24.4, LEVEL2))
	outer.append(_box(-12.7, -22.4, 0.6, 0.6, LEVEL2 - DECK_THICK, TOWER))
	# ---- 北の長屋(x -6〜6、z -29〜-24)。東の階段と橋で屋上に上がる ----
	outer.append_array(_wall(true, -24.2, -6.0, 6.0, [_door(-4.6, -2.8), _window(-1.0, 1.0), _door(2.8, 4.6)]))
	outer.append_array(_wall(true, -28.8, -6.0, 6.0, [_window(-4.0, -2.5), _door(-0.85, 0.85), _window(2.5, 4.0)]))
	outer.append_array(_wall(false, -5.8, -28.6, -24.4, [_door(-27.4, -25.7)]))
	outer.append_array(_wall(false, 5.8, -28.6, -24.4, [_door(-27.4, -25.7)]))
	outer.append(_span(-6.0, 6.0, -29.0, -24.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	outer.append(_box(0.0, -26.5, 2.0, 1.2, 1.4, BLOCK))
	outer.append_array(_stairs(6.0, 12.0, -29.0, -27.4, Toward.X_MINUS, 0.0, LEVEL2, true))
	outer.append(_rail(-6.0, 6.0, -29.0, -28.7, LEVEL2, 0.9))
	outer.append(_rail(-6.0, 6.0, -24.3, -24.0, LEVEL2, 0.9))
	outer.append(_rail(-6.0, -5.7, -28.7, -26.2, LEVEL2, 0.9))
	outer.append(_rail(5.7, 6.0, -27.2, -24.3, LEVEL2, 0.9))
	outer.append(_box(0.0, -26.5, 2.0, 1.2, 1.2, BLOCK, LEVEL2))
	# ---- 西の見張り台(x -28〜-23、z 0〜6)。南の階段と、建物の2階からの橋で上がる ----
	outer.append(_deck(-28.0, -23.0, 0.0, 6.0, LEVEL2))
	for corner: Vector2 in [Vector2(-27.8, 0.2), Vector2(-27.8, 5.8), Vector2(-23.2, 0.2), Vector2(-23.2, 5.8)]:
		outer.append(_box(corner.x, corner.y, 0.4, 0.4, LEVEL2 - DECK_THICK, BLOCK))
	outer.append(_deck(-23.0, -16.5, 2.6, 4.2, LEVEL2))
	outer.append(_rail(-23.0, -16.5, 2.6, 2.75, LEVEL2, 0.6, DECK))
	outer.append_array(_stairs(-27.4, -25.6, 6.0, 12.0, Toward.Z_MINUS, 0.0, LEVEL2))
	outer.append(_rail(-28.0, -27.7, 0.0, 6.0, LEVEL2, 0.9))
	outer.append(_rail(-27.7, -23.0, 0.0, 0.3, LEVEL2, 0.9))
	outer.append(_rail(-23.3, -23.0, 0.3, 2.4, LEVEL2, 0.9))
	outer.append(_rail(-23.3, -23.0, 4.4, 6.0, LEVEL2, 0.9))
	outer.append(_rail(-25.4, -23.3, 5.7, 6.0, LEVEL2, 0.9))
	outer.append(_box(-24.7, 1.7, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	outer.append(_span(-28.0, -27.6, 1.7, 4.3, 0.0, 1.4, BLOCK))
	outer.append(_box(-25.0, 3.0, 1.6, 1.6, 1.0, CRATE))
	# ---- 南西の家(x -27〜-20、z 20〜26)。北の階段で屋上に上がる ----
	outer.append_array(_wall(false, -20.2, 20.0, 26.0, [_door(21.5, 23.2)]))
	outer.append_array(_wall(false, -26.8, 20.0, 26.0, [_door(22.8, 24.5)]))
	outer.append_array(_wall(true, 20.2, -26.6, -20.4, [_window(-24.7, -22.7)]))
	outer.append_array(_wall(true, 25.8, -26.6, -20.4, [_door(-24.5, -22.8)]))
	outer.append(_span(-27.0, -20.0, 20.0, 26.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	outer.append(_box(-21.5, 24.6, 1.4, 1.4, 1.0, CRATE))
	outer.append_array(_stairs(-26.0, -20.0, 18.4, 20.0, Toward.X_MINUS, 0.0, LEVEL2, true))
	outer.append(_rail(-24.3, -20.0, 20.0, 20.3, LEVEL2, 0.9))
	outer.append(_rail(-20.3, -20.0, 20.3, 26.0, LEVEL2, 0.9))
	outer.append(_rail(-27.0, -20.3, 25.7, 26.0, LEVEL2, 0.9))
	outer.append(_rail(-27.0, -26.7, 20.0, 23.4, LEVEL2, 0.9))
	outer.append(_box(-23.5, 23.0, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	# ---- 外側の通り道の見通しを切る箱。長い箱(高さ2)には、隣の木箱から乗れる ----
	outer.append(_span(-24.6, -22.2, 10.0, 15.0, 0.0, 2.0, TOWER))
	outer.append(_box(-23.4, 15.8, 1.6, 1.6, 1.0, CRATE))
	outer.append(_span(13.4, 18.4, -25.6, -23.2, 0.0, 2.0, TOWER))
	outer.append(_box(12.6, -24.4, 1.6, 1.6, 1.0, CRATE))
	outer.append(_box(-24.5, -14.5, 3.0, 3.0, 1.8, CRATE))
	outer.append(_box(-24.0, -5.5, 4.0, 1.0, 1.8, BLOCK))
	outer.append(_box(-29.9, -16.0, 2.2, 2.0, 1.8, BLOCK))
	outer.append(_box(-29.9, -4.0, 2.2, 2.0, 1.8, BLOCK))
	outer.append(_box(-29.9, 15.0, 2.2, 2.0, 1.8, BLOCK))
	outer.append(_box(-17.0, -29.9, 2.0, 2.2, 1.8, BLOCK))
	outer.append(_box(15.0, -29.9, 2.0, 2.2, 1.8, BLOCK))
	outer.append(_box(-16.5, -25.8, 2.0, 1.6, 1.8, CRATE))
	outer.append(_box(9.0, -24.7, 1.6, 1.6, 1.0, CRATE))
	return outer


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
	for half: Array[MapBox] in [_build_west(), _build_outer()]:
		all.append_array(half)
		for b: MapBox in half:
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
		# 外側の地上と、倉庫・長屋・家の中
		-29, 0, -29, -29.5, 0, -9, -29.5, 0, 9, -29, 0, 29, -9, 0, -28, 17, 0, -28, -20.5, 0, 12.5, -23.5, 0, -10,
		-23.5, 0, -24, -3.5, 0, -26.5, -23.5, 0, 23.5,
		# 外側の屋上・見張り台・橋
		-25.5, LEVEL2, -23.5, -12.7, LEVEL2, -19, 3.5, LEVEL2, -26.5, -26, LEVEL2, 4, -25.5, LEVEL2, 24,
	])
	var all: PackedFloat64Array = west.duplicate()
	for i: int in range(0, west.size(), 3):
		all.append_array(PackedFloat64Array([-west[i], west[i + 1], -west[i + 2]]))
	return all


## 幅 side の升目ごとに、margin だけ広げた範囲に触れる箱を集める。count は1辺の升目の数。
static func _build_cells(count: int, side: float, margin: float) -> Array[BoxList]:
	var cells: Array[BoxList] = []
	for i: int in count * count:
		var x: float = i % count * side - HALF
		var z: float = floori(float(i) / count) * side - HALF
		var list: BoxList = BoxList.new()
		for b: MapBox in boxes:
			if b.x0 < x + side + margin and b.x1 > x - margin and b.z0 < z + side + margin and b.z1 > z - margin:
				list.items.append(b)
		cells.append(list)
	return cells

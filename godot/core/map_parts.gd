class_name MapParts
extends RefCounted
## マップを組み立てる部品。壁・階段・床・縁の作り方と、寸法・色を、どのマップも同じものから取る。

## マップに色は付けず、明るさだけで見分ける(人・弾・スキルの色を目立たせるため)。上れる階段をいちばん明るく、上の階の床を暗くする
const WALL: int = 0x484848
const CRATE: int = 0xc4c4c4
const BLOCK: int = 0x606060
const TOWER: int = 0x3e3e3e
const HOUSE: int = 0xa4a4a4
const ROOF: int = 0x686868
const STAIR: int = 0xe2e2e2
const DECK: int = 0x747474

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
## 上に乗らせない柱や壁は、そばのいちばん高い足場(箱や手すりも含む)より、これだけ高くする。跳んで頂点で真上にブリンクすると、約4.9m 上がれる
const OUT_OF_REACH: float = 5.3

## 階段が上る向き
enum Toward { X_PLUS, X_MINUS, Z_PLUS, Z_MINUS }


static func box(x: float, z: float, w: float, d: float, h: float, color: int, y: float = 0.0) -> MapBox:
	return MapBox.new(x - w / 2.0, x + w / 2.0, z - d / 2.0, z + d / 2.0, y, y + h, color)


static func span(x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, color: int) -> MapBox:
	return MapBox.new(x0, x1, z0, z1, y0, y1, color)


## 壁の1切れ。along_x なら x 方向に伸びる壁。
static func piece(along_x: bool, at: float, a: float, b: float, y0: float, y1: float) -> MapBox:
	if along_x:
		return span(a, b, at - THICK / 2.0, at + THICK / 2.0, y0, y1, HOUSE)
	return span(at - THICK / 2.0, at + THICK / 2.0, a, b, y0, y1, HOUSE)


## 開口部つきの、1階ぶんの壁。openings は [始点, 終点, 下端, 上端] を位置の順に並べたもの。base は床の高さ。
static func wall(along_x: bool, at: float, from: float, to: float, openings: Array[PackedFloat64Array], base: float = 0.0) -> Array[MapBox]:
	var ceiling: float = FLOOR - SLAB
	var pieces: Array[MapBox] = []
	var cursor: float = from
	for o: PackedFloat64Array in openings:
		if o[0] > cursor:
			pieces.append(piece(along_x, at, cursor, o[0], base, base + ceiling))
		pieces.append(piece(along_x, at, o[0], o[1], base + o[3], base + ceiling))
		if o[2] > 0.0:
			pieces.append(piece(along_x, at, o[0], o[1], base, base + o[2]))
		cursor = o[1]
	if to > cursor:
		pieces.append(piece(along_x, at, cursor, to, base, base + ceiling))
	return pieces


## 階段。範囲を toward へ向かって from から to まで上る。
## 上り始めの床から見て、下を立って通れる高さになった段は板だけにする。solid なら、どの段も床まで詰める。
static func stairs(x0: float, x1: float, z0: float, z1: float, toward: Toward, from: float, to: float, solid: bool = false, color: int = STAIR) -> Array[MapBox]:
	var steps: Array[MapBox] = []
	var count: int = roundi((to - from) / STEP_RISE)
	for i: int in count:
		var top: float = from + ((i + 1) * (to - from)) / count
		var near_edge: float = i * STEP_DEPTH
		var far_edge: float = near_edge + STEP_DEPTH
		var bottom: float = top - DECK_THICK if not solid and top - DECK_THICK - from >= 1.9 else from
		match toward:
			Toward.X_PLUS:
				steps.append(span(x0 + near_edge, x0 + far_edge, z0, z1, bottom, top, color))
			Toward.X_MINUS:
				steps.append(span(x1 - far_edge, x1 - near_edge, z0, z1, bottom, top, color))
			Toward.Z_PLUS:
				steps.append(span(x0, x1, z0 + near_edge, z0 + far_edge, bottom, top, color))
			Toward.Z_MINUS:
				steps.append(span(x0, x1, z1 - far_edge, z1 - near_edge, bottom, top, color))
	return steps


static func deck(x0: float, x1: float, z0: float, z1: float, top: float) -> MapBox:
	return span(x0, x1, z0, z1, top - DECK_THICK, top, DECK)


## 床の縁の低い壁。
static func rail(x0: float, x1: float, z0: float, z1: float, floor_y: float, height: float, color: int = HOUSE) -> MapBox:
	return span(x0, x1, z0, z1, floor_y, floor_y + height, color)


static func window(a: float, b: float) -> PackedFloat64Array:
	return PackedFloat64Array([a, b, 1.0, 2.0])


static func door(a: float, b: float) -> PackedFloat64Array:
	return PackedFloat64Array([a, b, 0.0, 2.3])


## 外周の壁。
static func border(height: float, color: int) -> Array[MapBox]:
	var far: float = Arena.HALF + 0.5
	var length: float = Arena.HALF * 2.0
	return [box(0.0, -far, length + 2.0, 1.0, height, color), box(0.0, far, length + 2.0, 1.0, height, color),
		box(-far, 0.0, 1.0, length, height, color), box(far, 0.0, 1.0, length, height, color)]


## half と、それを中心のまわりに180度回したもの。
static func with_turned(half: Array[MapBox]) -> Array[MapBox]:
	var all: Array[MapBox] = half.duplicate()
	for b: MapBox in half:
		all.append(b.turned())
	return all


## 巡回地点(x, y, z の並び)と、それを180度回したもの。
static func points_with_turned(half: PackedFloat64Array) -> PackedFloat64Array:
	var all: PackedFloat64Array = half.duplicate()
	for i: int in range(0, half.size(), 3):
		all.append_array(PackedFloat64Array([-half[i], half[i + 1], -half[i + 2]]))
	return all

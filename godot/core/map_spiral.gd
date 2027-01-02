class_name SpiralMap
extends MapParts
## マップ4「渦巻きの塔」。真ん中の吹き抜けのまわりを、2本の回廊がらせん階段のように互い違いに巻き上がる。いちばん上は 9.9m で、どのマップより高い。
## 1本を半周上ると1階ぶん上がり、もう1本の真上に出る。吹き抜けごしに上下の階どうしで撃ち合い、飛び降りれば一気に下へ戻れる。
## 塔の外は、塔を中心に風車のように並ぶ壁で、上からの射線を切りながら近づく。西側だけを書き、東側は180度回して作る。

## 画面に出す名前
const NAME: String = "渦巻きの塔"
## 吹き抜けと、回廊の外側の端(中心からの距離)
const INNER: float = 7.0
const OUTER: float = 11.0
## 回廊の階段の長さの半分。前後は平らな床になる
const RUN: float = 3.0
const LEVEL3: float = FLOOR * 3.0
## いちばん上の階の箱と、塔の角の柱の高さ。柱の上には、その箱からブリンクしても乗れない
const TOP_BOX: float = 1.0
const SPIRE_TOP: float = LEVEL3 + TOP_BOX + OUT_OF_REACH
## 上面がこの高さ以上のものには、グラップルを使っても乗れない
const CLOSED: float = SPIRE_TOP
## 塔の外の壁。立っても越しに撃てず、跳んでも越えられない
const FIN_HEIGHT: float = 2.6
const FIN_THICK: float = 0.6

## 上の階ほど明るい
const GALLERY: Array[int] = [0x565656, 0x8e8e8e, 0xbcbcbc]
const FIN: int = 0x4a4a4a
const SPIRE: int = 0x3a3a3a

const SPAWNS: Array[Vector2i] = [
	# 四隅と、外周の道
	Vector2i(-29, -29), Vector2i(29, 29), Vector2i(-29, 29), Vector2i(29, -29),
	Vector2i(-29, -9), Vector2i(29, 9), Vector2i(-29, 9), Vector2i(29, -9),
	Vector2i(-12, -29), Vector2i(12, 29), Vector2i(-12, 29), Vector2i(12, -29),
	# 風車の壁の内側と、塔の1階の上り口
	Vector2i(-18, -12), Vector2i(18, 12), Vector2i(8, 9), Vector2i(-8, -9),
]


static func _floor_at(x0: float, x1: float, z0: float, z1: float, level: int) -> MapBox:
	return span(x0, x1, z0, z1, level * FLOOR - DECK_THICK, level * FLOOR, GALLERY[level - 1])


## 回廊の階段。level 階から1階ぶん上る。真下にも階段が重なるので、下の人の頭がつかえないよう、どの段も板だけにする。
static func _flight(z0: float, z1: float, east: bool, level: int) -> Array[MapBox]:
	var steps: Array[MapBox] = []
	var count: int = roundi(FLOOR / STEP_RISE)
	for i: int in count:
		var top: float = level * FLOOR + (i + 1) * STEP_RISE
		var x: float = -RUN + i * STEP_DEPTH if east else RUN - (i + 1) * STEP_DEPTH
		steps.append(span(x, x + STEP_DEPTH, z0, z1, maxf(0.0, top - DECK_THICK), top, STAIR))
	return steps


## 南の地上から上り始め、西の1段目・東の2段目を通って、西の3段目に着く回廊。もう1本は180度回したもの。
static func _build_strand() -> Array[MapBox]:
	var strand: Array[MapBox] = []
	strand.append_array(_flight(INNER, OUTER, false, 0))
	strand.append_array([_floor_at(-OUTER, -RUN, INNER, OUTER, 1), _floor_at(-OUTER, -INNER, -INNER, INNER, 1), _floor_at(-OUTER, -RUN, -OUTER, -INNER, 1)])
	strand.append_array(_flight(-OUTER, -INNER, true, 1))
	strand.append_array([_floor_at(RUN, OUTER, -OUTER, -INNER, 2), _floor_at(INNER, OUTER, -INNER, INNER, 2), _floor_at(RUN, OUTER, INNER, OUTER, 2)])
	strand.append_array(_flight(INNER, OUTER, false, 2))
	strand.append_array([_floor_at(-OUTER, -RUN, INNER, OUTER, 3), _floor_at(-OUTER, -INNER, -INNER, INNER, 3)])
	# 外側の縁。しゃがめば外から隠れる。1段目は、物見の家への橋の所だけ開ける
	strand.append(rail(-OUTER, -OUTER + 0.3, -10.0, -1.3, LEVEL2, 0.9))
	strand.append(rail(-OUTER, -OUTER + 0.3, 1.3, 10.0, LEVEL2, 0.9))
	strand.append(rail(OUTER - 0.3, OUTER, -10.0, 10.0, TOP, 0.9))
	strand.append(rail(-OUTER, -OUTER + 0.3, -INNER, 10.0, LEVEL3, HIGH_RAIL))
	strand.append(rail(-OUTER, -INNER, -INNER, -INNER + 0.3, LEVEL3, HIGH_RAIL))
	# 吹き抜け側の縁。切れ目から飛び降りられる
	strand.append(rail(-INNER - 0.3, -INNER, -4.5, 4.5, LEVEL2, HIGH_RAIL))
	strand.append(rail(INNER, INNER + 0.3, -3.5, 3.5, TOP, HIGH_RAIL))
	strand.append(rail(-INNER - 0.3, -INNER, 1.3, 5.5, LEVEL3, HIGH_RAIL))
	strand.append(rail(-INNER - 0.3, -INNER, -5.5, -1.3, LEVEL3, HIGH_RAIL))
	# 回廊の上の遮蔽。角を曲がった所に置き、長い辺を端から端まで撃ち通せないようにする
	strand.append(box(-9.9, 4.0, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	strand.append(box(-8.0, -6.0, 1.2, 1.6, 1.8, BLOCK, LEVEL2))
	strand.append(box(9.9, -4.0, 1.4, 1.4, 1.0, CRATE, TOP))
	strand.append(box(8.0, 6.0, 1.2, 1.6, 1.8, BLOCK, TOP))
	strand.append(box(-9.6, 1.0, 1.2, 2.4, TOP_BOX, CRATE, LEVEL3))
	# 2段目どうしをつなぐ橋。3段目の橋とは位置をずらす
	strand.append(_floor_at(-INNER, INNER, 4.0, 6.0, 2))
	# 塔の角の柱と、吹き抜けの角の柱。床の縁と面が重なるとちらつくので、少しはみ出させる
	for side: float in [-1.0, 1.0]:
		strand.append(box(-10.6, side * 10.6, 1.2, 1.2, SPIRE_TOP, SPIRE))
		strand.append(box(-7.3, side * 7.3, 1.0, 1.0, LEVEL3 - DECK_THICK, SPIRE))
	# 塔の1階。壁はなく、どこからでも入れる
	strand.append(box(-4.0, -3.5, 2.0, 1.4, 1.0, CRATE))
	strand.append(box(-4.5, 3.0, 1.4, 2.4, 1.8, BLOCK))
	strand.append(box(-9.0, 1.0, 1.0, 3.0, 1.0, CRATE))
	return strand


## 西の物見の家。中を通り抜けられ、上は塔の1段目と橋でつながる。
static func _build_lodge() -> Array[MapBox]:
	var lodge: Array[MapBox] = []
	lodge.append_array(wall(false, -19.2, -4.0, 4.0, [door(-1.0, 1.0)]))
	lodge.append_array(wall(false, -24.8, -4.0, 4.0, [window(-2.8, -1.2), door(1.0, 2.8)]))
	lodge.append_array(wall(true, 3.8, -24.6, -19.4, [door(-21.7, -20.2)]))
	lodge.append_array(wall(true, -3.8, -24.6, -19.4, [window(-22.8, -21.2)]))
	lodge.append(span(-25.0, -19.0, -4.0, 4.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	lodge.append(box(-22.5, -1.5, 1.4, 1.4, 1.0, CRATE))
	lodge.append(deck(-19.0, -OUTER, -1.0, 1.0, LEVEL2))
	lodge.append_array(stairs(-24.6, -22.8, 4.0, 10.0, Toward.Z_MINUS, 0.0, LEVEL2, true))
	lodge.append_array(stairs(-24.6, -22.8, -10.0, -4.0, Toward.Z_PLUS, 0.0, LEVEL2, true))
	lodge.append(rail(-25.0, -24.7, -4.0, 4.0, LEVEL2, 0.9))
	lodge.append(rail(-22.6, -19.0, 3.7, 4.0, LEVEL2, 0.9))
	lodge.append(rail(-22.6, -19.0, -4.0, -3.7, LEVEL2, 0.9))
	lodge.append(box(-21.0, 0.0, 1.2, 2.0, 1.0, CRATE, LEVEL2))
	return lodge


static func _fin_x(x0: float, x1: float, z: float) -> MapBox:
	return span(x0, x1, z - FIN_THICK / 2.0, z + FIN_THICK / 2.0, 0.0, FIN_HEIGHT, FIN)


static func _fin_z(x: float, z0: float, z1: float) -> MapBox:
	return span(x - FIN_THICK / 2.0, x + FIN_THICK / 2.0, z0, z1, 0.0, FIN_HEIGHT, FIN)


static func _build_outside() -> Array[MapBox]:
	return [
		# 風車の壁。北西
		_fin_x(-21.0, -13.0, -15.3), _fin_z(-15.3, -27.5, -19.5), _fin_x(-28.0, -20.0, -21.3), _fin_z(-27.3, -19.0, -12.0),
		# 南西
		_fin_z(-15.3, 13.0, 21.0), _fin_x(-27.5, -19.5, 15.3), _fin_z(-21.3, 20.0, 28.0), _fin_x(-19.0, -12.0, 25.3),
		box(-18.5, -18.5, 1.8, 1.8, 1.0, CRATE),
		box(-23.5, -26.0, 2.4, 2.0, 1.8, BLOCK),
		box(-24.0, -17.0, 1.6, 1.6, 1.0, CRATE),
		box(-18.0, 21.5, 1.6, 1.6, 1.0, CRATE),
		box(-25.5, 22.5, 2.0, 2.4, 1.8, BLOCK),
		box(-15.0, 9.0, 1.6, 1.6, 1.0, CRATE),
		# 北の段々の台。上からブリンクすれば、塔の1段目に直接移れる
		span(-6.0, 6.0, -25.0, -17.0, 0.0, 1.1, ROOF),
		span(-3.5, 3.5, -23.0, -18.5, 1.1, 2.2, HOUSE),
		box(-4.9, -23.9, 1.4, 1.4, 1.0, CRATE, 1.1),
		box(2.0, -21.0, 1.2, 2.4, 1.0, CRATE, 2.2),
		box(9.5, -20.0, 1.4, 3.0, 1.8, BLOCK),
		box(-6.5, -28.5, 1.4, 3.0, 1.8, BLOCK),
		box(6.5, -28.5, 1.4, 3.0, 1.8, BLOCK),
	]


static func boxes() -> Array[MapBox]:
	var all: Array[MapBox] = border(8.0, WALL)
	# 吹き抜けの真ん中の柱と、3段目どうしをつなぐ橋
	all.append(box(0.0, 0.0, 1.4, 1.4, LEVEL3 - DECK_THICK, SPIRE))
	all.append(_floor_at(-INNER, INNER, -1.0, 1.0, 3))
	all.append_array(with_turned(_build_strand()))
	all.append_array(with_turned(_build_lodge()))
	all.append_array(with_turned(_build_outside()))
	return all


static func waypoints() -> PackedFloat64Array:
	return points_with_turned(PackedFloat64Array([
		# 外周と、風車の壁の間
		-29, 0, -29, -29, 0, 0, -29, 0, 29, -12, 0, -29, -18, 0, -12, -18, 0, 12,
		# 塔の1階と物見の家
		-5.5, 0, 0, -21, 0, 0, -21.5, LEVEL2, 2,
		# 回廊。下から上まで
		-9, LEVEL2, 0, -6, LEVEL2, 9, -6, LEVEL2, -9, 9, TOP, 0, 6, TOP, -9, 6, TOP, 9, -6, LEVEL3, 9, -8.5, LEVEL3, -4,
		-9, LEVEL2, 7, -9, LEVEL2, -7, 9, TOP, -7, 9, TOP, 8, -9, LEVEL3, 5, -5, LEVEL2, 9, 5, TOP, -9,
		# 橋と、北の台
		-3, TOP, 5, -3, LEVEL3, 0, 0, 2.2, -19.5,
	]))

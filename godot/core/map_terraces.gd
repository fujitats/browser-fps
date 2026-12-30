class_name TerracesMap
extends MapParts
## マップ2「塩の段丘」。屋根も部屋もない、開けた塩田。高さ1.1mの段を重ねた丘が2つあり、段はどこからでも跳んで上がれて、どこからでも飛び降りられる。
## 遠くまで見通せるので、高い所を取るか、低いあぜに身をかがめて渡るかを選ぶ。
## 西の丘・南西の塩田・北西の岸だけを書き、残りは180度回して作る。

## 段1つの高さ。跳べる高さ(約1.2m)より低く、跳ばずに上れる段差より高い
const TIER: float = 1.1
const CLIFF: int = 0xd8b9a4
## 下の段ほど赤く、頂上ほど白い
const STRATA: Array[int] = [0xc9776f, 0xdb9d88, 0xebc6ae, 0xfaf0e2]
const PILLAR: int = 0xf6f3ec
const DIKE: int = 0xe4d6c3
const RAMP: int = 0xb8655f
## 塩田のあぜ。しゃがめば体が隠れ、立てば撃てて、跳べば越えられる
const DIKE_HEIGHT: float = 1.0
const DIKE_THICK: float = 0.8

const SPAWNS: Array[Vector2i] = [
	# 四隅と、その間の岸
	Vector2i(-29, -29), Vector2i(29, 29), Vector2i(-29, 28), Vector2i(29, -28),
	Vector2i(-29, -9), Vector2i(29, 9), Vector2i(-29, 14), Vector2i(29, -14),
	Vector2i(-13, -28), Vector2i(13, 28), Vector2i(4, -28), Vector2i(-4, 28),
	# 塩田の中と、丘のふもと
	Vector2i(-15, 19), Vector2i(15, -19), Vector2i(-3, -17), Vector2i(3, 17),
]


## 段の上に積む1段。tier は 0 から。
static func _tier(x0: float, x1: float, z0: float, z1: float, tier: int) -> MapBox:
	return span(x0, x1, z0, z1, tier * TIER, (tier + 1) * TIER, STRATA[tier])


## 東から西へ、1段ぶん上る坂道。跳ばずに走って上れる。
static func _ramp(x: float, z0: float, z1: float, tier: int) -> Array[MapBox]:
	return stairs(x, x + STEP_DEPTH * 3.0, z0, z1, Toward.X_MINUS, tier * TIER, (tier + 1) * TIER, true, RAMP)


static func _dike(x0: float, x1: float, z0: float, z1: float) -> MapBox:
	return span(x0, x1, z0, z1, 0.0, DIKE_HEIGHT, DIKE)


static func _build_hill() -> Array[MapBox]:
	var hill: Array[MapBox] = [
		_tier(-26.5, -9.0, -18.0, 4.0, 0),
		_tier(-19.0, -6.5, -22.0, -18.0, 0),
		_tier(-24.5, -12.0, -15.5, 1.5, 1),
		_tier(-22.5, -14.5, -13.0, -2.0, 2),
		_tier(-20.5, -17.0, -11.0, -5.5, 3),
		# 切り通しをはさんだ、南の小さな丘。1段目どうしは跳んで渡れる
		_tier(-23.0, -11.0, 6.5, 12.0, 0),
		_tier(-20.5, -14.0, 8.0, 12.0, 1),
	]
	# 東の坂道。段ごとに横へずらし、下から頂上まで一直線には撃てないようにする
	hill.append_array(_ramp(-9.0, -14.0, -11.0, 0))
	hill.append_array(_ramp(-12.0, -7.0, -4.0, 1))
	hill.append_array(_ramp(-14.5, -11.5, -8.5, 2))
	hill.append_array(_ramp(-17.0, -8.0, -5.5, 3))
	# 段の上の遮蔽。頂上には、しゃがんでも隠れきれない低い縁だけを置く
	hill.append(span(-20.5, -20.1, -11.0, -5.5, TIER * 4.0, TIER * 4.0 + HIGH_RAIL, PILLAR))
	hill.append(box(-15.6, -3.0, 1.2, 1.2, 2.0, PILLAR, TIER * 3.0))
	hill.append(box(-23.4, -8.0, 1.0, 3.0, 1.0, PILLAR, TIER * 2.0))
	hill.append(box(-13.2, -1.0, 1.2, 2.6, 1.0, PILLAR, TIER * 2.0))
	hill.append(box(-19.0, 0.0, 1.2, 1.2, 2.2, PILLAR, TIER * 2.0))
	hill.append(box(-10.2, 1.8, 1.4, 1.4, 2.0, PILLAR, TIER))
	hill.append(box(-10.4, -20.2, 3.0, 1.0, 1.0, PILLAR, TIER))
	hill.append(box(-21.0, 2.8, 2.6, 0.9, 1.0, PILLAR, TIER))
	hill.append(box(-17.0, 10.4, 1.2, 1.2, 2.0, PILLAR, TIER * 2.0))
	return hill


static func _build_flats() -> Array[MapBox]:
	return [
		# 塩田のあぜ。1枚ごとに切れ目の場所を変え、低い姿勢のまま縫って進めるようにする
		_dike(-28.0, -20.5, 16.4, 16.4 + DIKE_THICK),
		_dike(-18.0, -10.5, 14.8, 14.8 + DIKE_THICK),
		_dike(-7.5, -6.7, 9.0, 15.6),
		_dike(-21.3, -20.5, 17.2, 21.0),
		_dike(-25.5, -16.0, 22.8, 22.8 + DIKE_THICK),
		_dike(-12.5, -11.7, 17.5, 25.5),
		_dike(-11.7, -5.0, 21.4, 21.4 + DIKE_THICK),
		_dike(-19.5, -18.7, 25.2, 29.0),
		_dike(-9.0, -8.2, 25.0, 31.0),
		# 盛り塩。3段で、塩田の中のただ1つの高い所
		span(-27.0, -22.0, 25.6, 29.4, 0.0, TIER, DIKE),
		span(-25.8, -23.2, 26.4, 28.6, TIER, TIER * 2.0, PILLAR),
		# 塩の柱。長い見通しを、ところどころで切る
		box(-17.6, 19.8, 1.6, 1.6, 3.4, PILLAR),
		box(-7.0, 18.4, 1.4, 1.4, 3.0, PILLAR),
		box(-15.0, 28.0, 1.6, 1.6, 2.6, PILLAR),
		box(-30.0, 21.0, 2.0, 1.4, 2.6, PILLAR),
		# 北西の岸
		box(-24.0, -24.5, 2.4, 1.6, 2.8, PILLAR),
		_dike(-30.0, -26.0, -21.4, -20.6),
		_dike(-21.0, -20.2, -30.0, -26.2),
		_dike(-16.5, -10.0, -25.6, -24.8),
		box(-8.0, -28.6, 1.6, 1.6, 3.0, PILLAR),
		_dike(-4.5, 1.0, -24.6, -23.8),
		box(-29.8, -14.0, 2.4, 1.4, 2.4, PILLAR),
		box(-29.8, -3.5, 2.4, 1.4, 2.4, PILLAR),
		box(-26.6, 9.5, 1.6, 3.0, 2.4, PILLAR),
		# 真ん中の水路。くいちがいに立つ大きな塩の板の間を抜ける
		span(-5.0, -0.8, -3.4, -2.2, 0.0, 4.4, PILLAR),
		_dike(-5.8, -5.0, -3.4, 2.0),
		_dike(-5.5, 0.5, -10.4, -9.6),
		box(-2.6, -14.0, 1.4, 1.4, 3.0, PILLAR),
		box(-3.6, 6.6, 2.0, 1.2, 2.2, PILLAR),
	]


static func boxes() -> Array[MapBox]:
	var all: Array[MapBox] = border(6.0, CLIFF)
	all.append_array(with_turned(_build_hill()))
	all.append_array(with_turned(_build_flats()))
	return all


static func waypoints() -> PackedFloat64Array:
	return points_with_turned(PackedFloat64Array([
		# 岸と塩田
		-29, 0, -29, -29, 0, -9, -29, 0, 6, -29, 0, 14, -29, 0, 28, -13, 0, -28, 0, 0, -28, -15, 0, 18, -24, 0, 20, -15, 0, 25, -6, 0, 25,
		# 真ん中の水路と、丘の間の切り通し
		0, 0, 0, -3, 0, -7, -3, 0, -17, -7, 0, 6, -16, 0, 5.2,
		# 丘。1段目から頂上まで
		-25.5, TIER, -16, -11, TIER, -16, -8, TIER, -20, -25.5, TIER, 2.5, -21, TIER, 7.2,
		-23.5, TIER * 2.0, -14, -13, TIER * 2.0, -10, -16, TIER * 2.0, 0, -16, TIER * 2.0, 11,
		-21.5, TIER * 3.0, -4, -15.5, TIER * 3.0, -12, -18.5, TIER * 4.0, -9,
		-24.5, TIER * 2.0, 27.5,
	]))

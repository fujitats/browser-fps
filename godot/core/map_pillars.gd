class_name PillarsMap
extends MapParts
## マップ5「千本柱の庭」。ほぼ平らな庭に、太さの違う柱が林のように立ち並ぶ。部屋も行き止まりもない。
## 遠くまで見えるすき間が無数にあり、1歩動くたびに見える所が変わる。1本の柱では隠れきれないので、柱から柱へ渡りながら撃ち合う。
## 庭を見下ろせるのは、真ん中の台と、そこへ渡る低い渡り廊下だけ。北側だけを書き、南側は180度回して作る。

## 画面に出す名前
const NAME: String = "千本柱の庭"
## 柱の並びの間隔。1列おきに半分ずらす
const PITCH: float = 4.2
## 渡り廊下の床。下を立って通れる
const WALK: float = STEP_RISE * 7.0
const WALK_RUN: float = STEP_DEPTH * 7.0
const STAGE: float = 1.1
## 真ん中の台の上の箱。庭でいちばん高い足場
const STAGE_BOX: float = 1.0
## 柱の高さ。庭のどこからブリンクしても上に乗れない
const PILLAR_TOP: float = STAGE * 2.0 + STAGE_BOX + OUT_OF_REACH
## 上面がこの高さ以上のものには、グラップルを使っても乗れない
const CLOSED: float = PILLAR_TOP

const DARK: int = 0x4c4c4c
const PALE: int = 0xdedede
const FALLEN: int = 0xbebebe
const WALKWAY: int = 0x6e6e6e

const SPAWNS: Array[Vector2i] = [
	Vector2i(-29, -29), Vector2i(29, 29), Vector2i(-29, 29), Vector2i(29, -29),
	Vector2i(-29, -10), Vector2i(29, 10), Vector2i(-29, 10), Vector2i(29, -10),
	Vector2i(-10, -29), Vector2i(10, 29), Vector2i(-10, 29), Vector2i(10, -29),
	Vector2i(-14, -14), Vector2i(14, 14), Vector2i(-14, 14), Vector2i(14, -14),
]


## 倒れた柱・切り株・生け垣。しゃがめば隠れ、跳べば乗れる。
static func _build_low() -> Array[MapBox]:
	return [
		span(-27.0, -20.0, -24.0, -23.0, 0.0, 1.0, FALLEN),
		span(-16.0, -15.0, -26.5, -19.5, 0.0, 1.0, FALLEN),
		span(-5.0, 2.0, -19.5, -18.5, 0.0, 1.0, FALLEN),
		span(8.0, 9.0, -24.0, -17.5, 0.0, 1.0, FALLEN),
		span(17.0, 24.0, -20.0, -19.0, 0.0, 1.0, FALLEN),
		span(24.0, 25.0, -14.0, -7.0, 0.0, 1.0, FALLEN),
		span(-12.5, -6.5, -9.5, -8.5, 0.0, 1.0, FALLEN),
		span(9.5, 15.5, -7.5, -6.5, 0.0, 1.0, FALLEN),
		span(-28.5, -27.5, -6.0, 1.0, 0.0, 1.0, FALLEN),
		box(-3.0, -25.5, 2.0, 2.0, 1.1, FALLEN),
		box(2.5, -12.5, 2.0, 2.0, 1.1, FALLEN),
		box(19.0, -26.5, 2.0, 2.0, 1.1, FALLEN),
	]


## 真ん中の2段の台と、南北に延びる西の渡り廊下、そこから台へ渡る橋。
static func _build_walk() -> Array[MapBox]:
	var walk: Array[MapBox] = [
		_plank(-22.0, -20.0, -15.0, 7.0),
		_plank(-20.0, -3.5, -1.0, 1.0),
		rail(-22.0, -21.8, -15.0, -4.0, WALK, HIGH_RAIL, WALKWAY),
		rail(-20.2, -20.0, 1.0, 7.0, WALK, HIGH_RAIL, WALKWAY),
		rail(-16.0, -10.0, -1.0, -0.8, WALK, HIGH_RAIL, WALKWAY),
		box(-1.9, -2.4, 1.2, 1.2, STAGE_BOX, FALLEN, STAGE * 2.0),
	]
	walk.append_array(stairs(-22.0, -20.0, -15.0 - WALK_RUN, -15.0, Toward.Z_PLUS, 0.0, WALK, true))
	walk.append_array(stairs(-22.0, -20.0, 7.0, 7.0 + WALK_RUN, Toward.Z_MINUS, 0.0, WALK, true))
	for z: float in [-10.0, -4.0, 4.0]:
		walk.append(box(-21.0, z, 0.5, 0.5, WALK - DECK_THICK, DARK))
	for x: float in [-15.0, -10.0]:
		walk.append(box(x, 0.0, 0.5, 0.5, WALK - DECK_THICK, DARK))
	return walk


static func _plank(x0: float, x1: float, z0: float, z1: float) -> MapBox:
	return span(x0, x1, z0, z1, WALK - DECK_THICK, WALK, WALKWAY)


static func _stage() -> Array[MapBox]:
	return [
		span(-6.0, 6.0, -6.0, 6.0, 0.0, STAGE, ROOF),
		span(-3.5, 3.5, -3.5, 3.5, STAGE, STAGE * 2.0, HOUSE),
		# 橋の端から端まで撃ち通せないようにする
		box(0.0, 0.0, 2.0, 2.0, PILLAR_TOP - STAGE * 2.0, DARK, STAGE * 2.0),
	]


## 北半分の柱。並びから少しずつずらして、まっすぐな見通しを作らない。置いてあるものと出現地点はよける。
static func _build_pillars(others: Array[MapBox]) -> Array[MapBox]:
	var pillars: Array[MapBox] = []
	for row: int in 7:
		for column: int in 14:
			var mix: int = row * 31 + column * 17 + row * column * 7
			var width: float = 1.0 + 0.25 * (mix % 4)
			var x: float = -27.3 + column * PITCH + (1.05 if row % 2 == 0 else -1.05) + 0.3 * (mix % 5 - 2)
			var z: float = -27.3 + row * PITCH + 0.3 * (mix % 7 - 3)
			# 縁を 0.25m の目に合わせる。ボットの通り道にちょうど接すると、引っかかることがある
			var x0: float = snappedf(x - width / 2.0, 0.25)
			var z0: float = snappedf(z - width / 2.0, 0.25)
			var pillar: MapBox = span(x0, x0 + width, z0, z0 + width, 0.0, PILLAR_TOP, PALE if mix % 3 == 0 else DARK)
			if _has_room(pillar, others):
				pillars.append(pillar)
	return pillars


static func _has_room(pillar: MapBox, others: Array[MapBox]) -> bool:
	const AWAY: float = 1.1 # 体が通れる幅
	if maxf(absf(pillar.x0), absf(pillar.x1)) > Arena.HALF - AWAY:
		return false
	for at: Vector2i in SPAWNS:
		if at.x > pillar.x0 - 2.0 and at.x < pillar.x1 + 2.0 and at.y > pillar.z0 - 2.0 and at.y < pillar.z1 + 2.0:
			return false
	return not others.any(func(b: MapBox) -> bool: return b.x0 < pillar.x1 + AWAY and b.x1 > pillar.x0 - AWAY and b.z0 < pillar.z1 + AWAY and b.z1 > pillar.z0 - AWAY)


static func boxes() -> Array[MapBox]:
	var placed: Array[MapBox] = _stage()
	placed.append_array(with_turned(_build_walk()))
	placed.append_array(with_turned(_build_low()))
	var all: Array[MapBox] = border(PILLAR_TOP, WALL)
	all.append_array(placed)
	all.append_array(with_turned(_build_pillars(placed)))
	return all


static func waypoints() -> PackedFloat64Array:
	return points_with_turned(PackedFloat64Array([
		-29, 0, -29, -29, 0, -10, -29, 0, 10, -29, 0, 29, -10, 0, -29, 10, 0, -29, -14, 0, -14, 14, 0, -14, -14, 0, 14,
		0, 0, -22, 1.5, 0, -9.5, 10, 0, -10, 24, 0, -5, -17, 0, -4,
		# 渡り廊下と、真ん中の台
		-21, WALK, -12, -21, WALK, 5, -12, WALK, 0, -5, STAGE, -5, -2.5, STAGE * 2.0, 2.5,
	]))

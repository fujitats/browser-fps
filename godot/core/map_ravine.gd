class_name RavineMap
extends MapParts
## マップ6「割れ谷の渡し」。ひび割れた台地の、細い谷底と、台地の上の2層で戦う。谷は幅5mほどで折れ曲がり、台地は橋でつながる。
## 上は見晴らしがよいが、橋の上では身を隠せない。下は狭くて先が見えないが、台地を貫く洞穴で敵の真下を抜けられる。
## 谷から上がる道は、階段と、跳んで上る岩の段。どこからでも谷へ飛び降りられる。北側だけを書き、南側は180度回して作る。

## 画面に出す名前
const NAME: String = "割れ谷の渡し"
## 台地の高さ。谷底からブリンクで上がれる
const PLATEAU: float = STEP_RISE * 12.0
const STAIR_RUN: float = STEP_DEPTH * 12.0
## 台地の上の面を明るく、崖を暗くするための、明るい層の厚さ
const CAP: float = 0.5
const CAVE_TOP: float = 2.3
const LEDGE: float = 1.1

const CLIFF: int = 0x585858
const CAP_COLOR: int = 0xc6c6c6
const ROCK: int = 0x9a9a9a
const BRIDGE: int = 0x8a8a8a

const SPAWNS: Array[Vector2i] = [
	# どれも谷底
	Vector2i(-29, -15), Vector2i(29, 15), Vector2i(-29, 1), Vector2i(29, -1),
	Vector2i(-16, -16), Vector2i(16, 16), Vector2i(-15, -29), Vector2i(15, 29),
	Vector2i(29, -29), Vector2i(-29, 29), Vector2i(28, -16), Vector2i(-28, 16),
	Vector2i(7, -29), Vector2i(-7, 29), Vector2i(-12, -4), Vector2i(12, 4),
]


## 台地1つ。崖と、明るい上の面。
static func _mesa(x0: float, x1: float, z0: float, z1: float) -> Array[MapBox]:
	return [span(x0, x1, z0, z1, 0.0, PLATEAU - CAP, CLIFF), _cap(x0, x1, z0, z1)]


static func _cap(x0: float, x1: float, z0: float, z1: float) -> MapBox:
	return span(x0, x1, z0, z1, PLATEAU - CAP, PLATEAU, CAP_COLOR)


## 洞穴が a から b までを貫く台地。along_x なら洞穴は東西に延びる。
static func _pierced(x0: float, x1: float, z0: float, z1: float, along_x: bool, a: float, b: float) -> Array[MapBox]:
	var low: float = PLATEAU - CAP
	if along_x:
		return [span(x0, x1, z0, a, 0.0, low, CLIFF), span(x0, x1, b, z1, 0.0, low, CLIFF), span(x0, x1, a, b, CAVE_TOP, low, CLIFF), _cap(x0, x1, z0, z1)]
	return [span(x0, a, z0, z1, 0.0, low, CLIFF), span(b, x1, z0, z1, 0.0, low, CLIFF), span(a, b, z0, z1, CAVE_TOP, low, CLIFF), _cap(x0, x1, z0, z1)]


static func _bridge(x0: float, x1: float, z0: float, z1: float) -> MapBox:
	return span(x0, x1, z0, z1, PLATEAU - DECK_THICK, PLATEAU, BRIDGE)


static func _build_plateaus() -> Array[MapBox]:
	var land: Array[MapBox] = []
	land.append_array(_mesa(-31.0, -17.0, -31.0, -19.0)) # 北西の角
	land.append_array(_mesa(-12.0, 4.0, -31.0, -22.0)) # 北
	land.append_array(_pierced(-25.0, -14.0, -13.0, -1.0, false, -20.0, -17.5)) # 西
	land.append_array(_mesa(-9.0, 2.0, -17.0, -7.0)) # 北の内側
	land.append_array(_pierced(9.0, 25.0, -26.0, -14.0, true, -21.0, -18.5)) # 北東
	land.append_array(_mesa(7.0, 15.0, -9.5, -4.0)) # 東の内側
	land.append_array(_mesa(20.0, 31.0, -10.0, -4.0)) # 東の端
	return land


static func _build_ways() -> Array[MapBox]:
	var ways: Array[MapBox] = [
		_bridge(-17.0, -12.0, -27.0, -25.0),
		_bridge(-21.0, -19.0, -19.0, -13.0),
		_bridge(-14.0, -9.0, -9.5, -7.5),
		_bridge(-4.0, -2.0, -22.0, -17.0),
		_bridge(4.0, 9.0, -25.0, -23.0),
		_bridge(2.0, 7.0, -9.2, -7.2),
		_bridge(-2.0, 0.0, -7.0, -2.5),
		_bridge(22.0, 24.0, -14.0, -10.0),
		_bridge(15.0, 20.0, -7.5, -5.5),
		_bridge(22.0, 24.0, -4.0, 1.0),
		# 階段を上り切った所の踊り場
		span(-27.0, -25.0, -10.6, -2.0 - STAIR_RUN, 0.0, PLATEAU, STAIR),
		span(12.0 + STAIR_RUN, 20.6, -28.0, -26.0, 0.0, PLATEAU, STAIR),
		span(7.0 + STAIR_RUN, 15.0, -4.0, -2.0, 0.0, PLATEAU, STAIR),
	]
	ways.append_array(stairs(-4.0 - STAIR_RUN, -4.0, -22.0, -20.0, Toward.X_PLUS, 0.0, PLATEAU, true))
	ways.append_array(stairs(-27.0, -25.0, -2.0 - STAIR_RUN, -2.0, Toward.Z_MINUS, 0.0, PLATEAU, true))
	ways.append_array(stairs(12.0, 12.0 + STAIR_RUN, -28.0, -26.0, Toward.X_PLUS, 0.0, PLATEAU, true))
	ways.append_array(stairs(7.0, 7.0 + STAIR_RUN, -4.0, -2.0, Toward.X_PLUS, 0.0, PLATEAU, true))
	for i: int in 3: # 跳んで上る岩の段。北西の角と、北の内側の台地へ
		ways.append(span(-29.0 + i * 2.0, -27.0 + i * 2.0, -19.0, -17.0, 0.0, LEDGE * (i + 1), ROCK))
		ways.append(span(-11.0, -9.0, -16.5 + i * 2.0, -14.5 + i * 2.0, 0.0, LEDGE * (i + 1), ROCK))
	return ways


static func _build_rocks() -> Array[MapBox]:
	return [
		# 台地の上。低い岩と、遠くからの射線を切る背の高い岩
		box(-24.5, -25.5, 2.4, 1.6, 1.0, ROCK, PLATEAU),
		box(-19.5, -22.0, 1.4, 1.4, 2.6, ROCK, PLATEAU),
		box(-8.5, -28.5, 3.0, 1.4, 1.0, ROCK, PLATEAU),
		box(0.5, -26.5, 1.4, 1.8, 2.6, ROCK, PLATEAU),
		box(-22.5, -5.0, 1.4, 3.0, 1.0, ROCK, PLATEAU),
		box(-16.3, -6.0, 1.4, 1.4, 2.6, ROCK, PLATEAU),
		box(-4.0, -12.0, 2.4, 1.6, 2.6, ROCK, PLATEAU),
		box(0.5, -14.5, 1.4, 1.4, 1.0, ROCK, PLATEAU),
		box(13.0, -17.0, 3.0, 1.2, 1.0, ROCK, PLATEAU),
		box(18.5, -21.5, 1.6, 1.6, 2.6, ROCK, PLATEAU),
		box(12.0, -23.0, 1.6, 1.6, 1.0, ROCK, PLATEAU),
		box(11.0, -6.8, 1.6, 1.6, 1.0, ROCK, PLATEAU),
		box(26.5, -7.0, 1.4, 1.4, 2.6, ROCK, PLATEAU),
		box(-4.3, -0.8, 1.0, 2.4, 1.0, ROCK, PLATEAU),
		# 谷底
		box(-22.5, -14.5, 2.0, 1.4, 1.8, ROCK),
		box(-15.6, -22.0, 1.6, 1.6, 1.0, ROCK),
		box(8.0, -17.0, 1.6, 2.0, 1.8, ROCK),
		box(5.5, -12.5, 1.6, 1.6, 1.0, ROCK),
		box(-10.0, -1.5, 1.6, 1.6, 1.0, ROCK),
		box(-17.5, 2.0, 1.6, 2.0, 1.8, ROCK),
		box(26.5, -22.5, 2.0, 1.6, 1.0, ROCK),
		box(23.5, -29.5, 1.6, 2.2, 1.8, ROCK),
		box(17.5, -11.8, 1.6, 1.6, 1.0, ROCK),
		box(-30.0, -7.0, 1.6, 1.6, 1.0, ROCK),
	]


static func boxes() -> Array[MapBox]:
	var all: Array[MapBox] = border(PLATEAU + 4.5, WALL)
	all.append_array(_pierced(-6.0, 6.0, -2.5, 2.5, false, -1.25, 1.25)) # 真ん中
	all.append_array(with_turned(_build_plateaus()))
	all.append_array(with_turned(_build_ways()))
	all.append_array(with_turned(_build_rocks()))
	return all


static func waypoints() -> PackedFloat64Array:
	return points_with_turned(PackedFloat64Array([
		# 谷底と洞穴
		-29, 0, -15, -29, 0, 1, -16, 0, -16, -15, 0, -29, 29, 0, -29, 28, 0, -16, 7, 0, -29, -12, 0, -4, 5, 0, -18, 19, 0, -1, -5, 0, -4.5,
		-19, 0, -7, 17, 0, -20, 0, 0, 0,
		# 台地の上
		-28, PLATEAU, -28, -21.5, PLATEAU, -28, -5, PLATEAU, -25, -19, PLATEAU, -10, -7, PLATEAU, -15, -1, PLATEAU, -9,
		15, PLATEAU, -24, 22, PLATEAU, -16, 9, PLATEAU, -7, 29, PLATEAU, -7, 3, PLATEAU, -1.5,
	]))

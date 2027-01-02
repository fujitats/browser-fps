class_name WeaveMap
extends MapParts
## マップ3「織り路地」。染め物の町の、高い壁にはさまれた細い路地。縦糸と横糸のように、南北と東西の路地が交わるたびに、上をまたぐ側と下をくぐる側が入れ替わる。
## どの路地も上り下りを繰り返すので、先が見えない。上の路地からは、交わる所で下の路地へ飛び降りられる。見通しは短く、出会い頭の撃ち合いになる。
## 階段と床の明るさが路地の向き(南北は暗め、東西は明るめ)を、壁の明るさが通り抜けられるか(明るければ織り場、暗ければ蔵)を表す。

## 画面に出す名前
const NAME: String = "織り路地"
## 路地の真ん中の位置(南北の路地は x、東西の路地は z)と、幅の半分
const LANES: Array[float] = [-18.0, -6.0, 6.0, 18.0]
const LANE: float = 2.0
## 家並みの外側の端。その外は、まわりを1周する道
const EDGE: float = 27.5
## 壁の高さ。いちばん高い床からブリンクしても届かない
const WALL_TOP: float = 9.0
## 上面がこの高さ以上のもの(壁・布・中庭の塔)には、グラップルを使っても乗れない
const CLOSED: float = 6.0
const SKIN: float = 0.5
const ROOM: float = 3.0
const DOORWAY: float = 1.5
const DOOR_TOP: float = 2.3
const CLOTH_BOTTOM: float = 6.8

const INDIGO: int = 0x565656
const PLUM: int = 0xb0b0b0
const WARP: int = 0x848484
const WEFT: int = 0xe0e0e0
const LOOM: int = 0x707070
const BALE: int = 0xcacaca

const SPAWNS: Array[Vector2i] = [
	# まわりの道
	Vector2i(-29, -29), Vector2i(29, 29), Vector2i(29, -29), Vector2i(-29, 29),
	Vector2i(-29, -6), Vector2i(29, 6), Vector2i(-29, 6), Vector2i(29, -6),
	Vector2i(-6, -29), Vector2i(6, 29), Vector2i(6, -29), Vector2i(-6, 29),
	# 織り場の中
	Vector2i(-12, -12), Vector2i(12, 12), Vector2i(12, -12), Vector2i(-12, 12),
]


## 南北の路地 i と東西の路地 j が交わる所で、上をまたぐのが東西の路地か。
static func _weft_over(i: int, j: int) -> bool:
	return (i + j) % 2 == 0


## 路地と路地の間の k 番目の範囲(0 から 4)。
static func _gap(k: int) -> Vector2:
	return Vector2(-EDGE if k == 0 else LANES[k - 1] + LANE, EDGE if k == LANES.size() else LANES[k] - LANE)


## 上をまたぐ所の床と、そこへ上る階段、間にかかる布。
static func _build_lanes() -> Array[MapBox]:
	var all: Array[MapBox] = []
	for i: int in LANES.size():
		for j: int in LANES.size():
			var x: float = LANES[i]
			var z: float = LANES[j]
			var weft: bool = _weft_over(i, j)
			var color: int = WEFT if weft else WARP
			var run: float = STEP_DEPTH * roundi(LEVEL2 / STEP_RISE)
			all.append(span(x - LANE, x + LANE, z - LANE, z + LANE, LEVEL2 - DECK_THICK, LEVEL2, color))
			if weft:
				all.append_array(stairs(x - LANE - run, x - LANE, z - LANE, z + LANE, Toward.X_PLUS, 0.0, LEVEL2, true, color))
				all.append_array(stairs(x + LANE, x + LANE + run, z - LANE, z + LANE, Toward.X_MINUS, 0.0, LEVEL2, true, color))
			else:
				all.append_array(stairs(x - LANE, x + LANE, z - LANE - run, z - LANE, Toward.Z_PLUS, 0.0, LEVEL2, true, color))
				all.append_array(stairs(x - LANE, x + LANE, z + LANE, z + LANE + run, Toward.Z_MINUS, 0.0, LEVEL2, true, color))
	for lane: float in LANES:
		for k: int in range(1, LANES.size()):
			var middle: float = (_gap(k).x + _gap(k).y) / 2.0
			all.append(box(middle, lane, 0.12, LANE * 2.0, WALL_TOP - CLOTH_BOTTOM, WEFT, CLOTH_BOTTOM))
			all.append(box(lane, middle, LANE * 2.0, 0.12, WALL_TOP - CLOTH_BOTTOM, WARP, CLOTH_BOTTOM))
	return all


## 家並みの1区画。1つおきに、中を通り抜けられる織り場になる。
static func _build_block(p: int, q: int) -> Array[MapBox]:
	var x: Vector2 = _gap(p)
	var z: Vector2 = _gap(q)
	if (p + q) % 2 == 1:
		return [span(x.x, x.y, z.x, z.y, 0.0, WALL_TOP, INDIGO)]
	var made: Array[MapBox] = []
	for far: bool in [false, true]:
		var at_z: float = z.y - SKIN if far else z.x
		var at_x: float = x.y - SKIN if far else x.x
		for part: Vector3 in _cut(x.x, x.y, _door_at(p, q if far else q - 1, true)):
			made.append(span(part.x, part.y, at_z, at_z + SKIN, part.z, WALL_TOP, PLUM))
		for part: Vector3 in _cut(z.x + SKIN, z.y - SKIN, _door_at(q, p if far else p - 1, false)):
			made.append(span(at_x, at_x + SKIN, part.x, part.y, part.z, WALL_TOP, PLUM))
	var middle: Vector2 = Vector2(x.x + x.y, z.x + z.y) / 2.0
	if p == 2 and q == 2: # 真ん中だけは屋根のない中庭で、糸巻きの塔が立つ
		made.append(box(middle.x, middle.y, 3.0, 3.0, 1.0, LOOM))
		made.append(box(middle.x, middle.y, 1.2, 1.2, 5.0, BALE, 1.0))
		return made
	made.append(span(x.x + SKIN, x.y - SKIN, z.x + SKIN, z.y - SKIN, ROOM, WALL_TOP, PLUM))
	if p % 2 == 1: # 織り機が2台。間は通り抜けられる
		for side: float in [-2.0, 2.0]:
			made.append(box(middle.x, middle.y + side, 4.0, 0.9, 1.0, LOOM))
	else: # 太い柱のまわりを回る
		made.append(box(middle.x, middle.y, 2.0, 2.0, ROOM, LOOM))
	return made


## 織り場の壁の、k 番目の範囲の戸口が始まる位置。壁は東西(weft)か南北の路地 lane に面する。戸口を作れなければ INF。
## 路地が低い側の角に寄せるので、4つの戸口は風車のように並ぶ。まわりの道に面した壁では真ん中に開ける。
static func _door_at(k: int, lane: int, weft: bool) -> float:
	var gap: Vector2 = _gap(k)
	if lane < 0 or lane >= LANES.size():
		return (gap.x + gap.y - DOORWAY) / 2.0
	if k > 0 and _goes_under(k - 1, lane, weft):
		return gap.x + SKIN
	if k < LANES.size() and _goes_under(k, lane, weft):
		return gap.y - SKIN - DOORWAY
	return INF # 外側の端で、壁の前が階段になっている


## 東西(weft)か南北の路地 lane が、cross 番目の路地と交わる所で下をくぐるか。
static func _goes_under(cross: int, lane: int, weft: bool) -> bool:
	return not _weft_over(cross, lane) if weft else _weft_over(lane, cross)


## from から to までの壁を、door から始まる戸口で分ける。1切れは (始まり, 終わり, 下端)。
static func _cut(from: float, to: float, door: float) -> Array[Vector3]:
	if door == INF:
		return [Vector3(from, to, 0.0)]
	return [Vector3(from, door, 0.0), Vector3(door, door + DOORWAY, DOOR_TOP), Vector3(door + DOORWAY, to, 0.0)]


static func _build_blocks() -> Array[MapBox]:
	var all: Array[MapBox] = []
	for p: int in LANES.size() + 1:
		for q: int in LANES.size() + 1:
			all.append_array(_build_block(p, q))
	return all


## まわりの道の、反物の山。左右交互に置いて、端から端まで見通せないようにする。
static func _build_bales() -> Array[MapBox]:
	var half: Array[MapBox] = []
	for row: Array in [[-23.5, true], [-13.0, false], [-0.5, true], [11.0, false], [23.0, true]]:
		var outer: bool = row[1]
		var from: float = -Arena.HALF if outer else -EDGE - 1.9
		half.append(span(from, from + 1.9, row[0] - 1.5, row[0] + 1.5, 0.0, 2.4, BALE))
		half.append(span(-row[0] - 1.5, -row[0] + 1.5, from, from + 1.9, 0.0, 2.4, BALE))
	return half


static func boxes() -> Array[MapBox]:
	var all: Array[MapBox] = border(WALL_TOP, INDIGO)
	all.append_array(_build_lanes())
	all.append_array(_build_blocks())
	all.append_array(with_turned(_build_bales()))
	return all


static func waypoints() -> PackedFloat64Array:
	var half: PackedFloat64Array = PackedFloat64Array([
		# まわりの道
		-29, 0, -29, -29, 0, 29, -29, 0, -18, -29, 0, -6, -29, 0, 6, -29, 0, 18, -18, 0, -29, -6, 0, -29,
		# 織り場の中と、真ん中の中庭
		-12, 0, -12, -12, 0, 12, -26, 0, 0, 0, 0, -26, -26, 0, -26, -26, 0, 26, 0, 0, -3,
	])
	for i: int in LANES.size(): # 交わる所の、下と上
		for j: int in floori(LANES.size() / 2.0):
			half.append_array(PackedFloat64Array([LANES[i], 0, LANES[j], LANES[i], LEVEL2, LANES[j]]))
	return points_with_turned(half)

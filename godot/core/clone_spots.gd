class_name CloneSpots
extends RefCounted
## 倒された人の分身を出す場所。本人の復活と同じく、ほかの人から遠い出現地点から順に、1体ずつ別の地点を選ぶ。
## 倒された所のそばには出さない。「倒した相手が、その場で無敵のまま復活した」ように見えてしまうため。
## tools/golden.mjs の cloneSpots() と同じ計算。

## 倒された所から、少なくともこれだけ離す(m)
const AWAY: float = 12.0
## 地点が足りないか、人が立っているときに、その地点の周りで空きを探す間隔(m)
const GAP: float = 1.6
const DIRECTIONS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## 間を調べるときの歩数。1歩は体の幅より短いので、壁を飛び越さない
const STEPS: int = 5
const DT: float = 1.0 / 60.0


class Place extends RefCounted:
	var at: Vector2i
	## いちばん近い人か分身までの距離
	var nearest: float = 1000.0
	## この地点に出した数
	var used: int = 0


## others は、生きている人と、ほかの分身。足元の位置だけを持つ体を count 個返す。
## どの地点の周りも埋まっていれば、重ねて出さずに、そこまでの数で終える。
static func find(fallen: Pose, count: int, others: Array[Fighter], random: RandomSource) -> Array[Body]:
	var places: Array[Place] = []
	for at: Vector2i in Arena.spawns:
		var place: Place = Place.new()
		place.at = at
		if _far(fallen, at.x, at.y):
			places.append(place)
		for p: Fighter in others:
			_come_near(place, p)
	var spots: Array[Body] = []
	while spots.size() < count and not places.is_empty():
		var best: Place = null
		var best_score: float = 0.0
		for place: Place in places:
			var score: float = place.nearest + random.next() * 4.0 # 本人の復活と同じ点の付け方
			if best == null or place.used < best.used or (place.used == best.used and score > best_score):
				best = place
				best_score = score
		var spot: Body = _open_spot(best.at, fallen, spots, others)
		if spot == null: # この地点の周りは埋まっている。別の地点で選び直す
			places.erase(best)
			continue
		best.used += 1
		spots.append(spot)
		for place: Place in places:
			_come_near(place, spot)
	return spots


static func _far(fallen: Pose, x: float, z: float) -> bool:
	return sqrt((x - fallen.x) * (x - fallen.x) + (z - fallen.z) * (z - fallen.z)) >= AWAY


static func _come_near(place: Place, p: Body) -> void:
	place.nearest = minf(place.nearest, sqrt((p.x - place.at.x) * (p.x - place.at.x) + (p.z - place.at.y) * (p.z - place.at.y)))


## 地点から歩いて行ける近い順に、壁とも人とも重ならない所を探す。なければ null。
static func _open_spot(at: Vector2i, fallen: Pose, spots: Array[Body], others: Array[Fighter]) -> Body:
	var start: Body = Body.new()
	start.x = at.x
	start.z = at.y
	var queue: Array[Body] = [start]
	var cells: Array[Vector2i] = [Vector2i.ZERO] # queue の体が、地点から何間隔ずれているか
	var seen: Dictionary[Vector2i, bool] = {Vector2i.ZERO: true}
	var i: int = 0
	while i < queue.size():
		var from: Body = queue[i]
		if _far(fallen, from.x, from.z) and not spots.any(_touches.bind(from)) and not others.any(_touches.bind(from)):
			return from
		for way: Vector2i in DIRECTIONS:
			var cell: Vector2i = cells[i] + way
			if seen.has(cell):
				continue
			var to: Body = _walk(from, way)
			if to != null:
				seen[cell] = true
				queue.append(to)
				cells.append(cell)
		i += 1
	return null


## 1間隔ぶん歩く。途中に壁か、下りられない縁があれば null。
static func _walk(from: Body, way: Vector2i) -> Body:
	var to: Body = Body.new()
	to.x = from.x
	to.y = from.y
	to.z = from.z
	var goal_x: float = from.x + way.x * GAP
	var goal_z: float = from.z + way.y * GAP
	if maxf(absf(goal_x), absf(goal_z)) > Arena.HALF - Rules.RADIUS:
		return null
	var speed: float = GAP / STEPS / DT
	for i: int in STEPS:
		if BodyPhysics.step_body(to, way.x * speed, way.y * speed, false, DT) != BodyPhysics.HIT_NONE or not to.on_ground:
			return null
	to.x = goal_x
	to.z = goal_z
	return to


static func _touches(a: Body, b: Body) -> bool:
	return absf(a.x - b.x) < Rules.RADIUS * 2.0 and absf(a.z - b.z) < Rules.RADIUS * 2.0 and absf(a.y - b.y) < Rules.HEIGHT

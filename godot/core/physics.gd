class_name BodyPhysics
extends RefCounted
## 移動と衝突、直線(弾)の当たり判定。

## step_body が返す、壁に止められた軸
const HIT_NONE: int = 0
const HIT_X: int = 1
const HIT_Z: int = 2


class PlayerHit extends RefCounted:
	var dist: float = INF
	var head: bool = false


## その姿勢で、その場所に収まるか。
static func fits(x: float, y: float, z: float, crouch: float) -> bool:
	var top: float = Body.top_of(crouch)
	for b: MapBox in Arena.near(x, z):
		if b.overlaps(x, y, z, top):
			return false
	return true


## 段差の分だけ一度に上下する。
static func _climb(body: Body, rise: float) -> void:
	body.y += rise
	body.step_offset = clampf(body.step_offset - rise, -0.6, 0.6)


## 体を dt 秒ぶん動かす。vx, vz は水平の速さ(m/秒)。壁に止められた軸(HIT_X・HIT_Z の組)を返す。
static func step_body(body: Body, vx: float, vz: float, jump: bool, dt: float) -> int:
	var walking: bool = body.on_ground and not jump
	body.step_offset *= exp(-dt * 25.0)
	if jump and body.on_ground:
		body.vy = Rules.JUMP_SPEED
		body.on_ground = false
	body.vy -= Rules.GRAVITY * dt
	var hit: int = HIT_NONE
	var top: float = Body.top_of(body.crouch)
	var dx: float = vx * dt
	var dz: float = vz * dt
	# 1回で 1m を超えて動くと、近くの箱だけでは足りない
	var boxes: Array[MapBox] = Arena.near(body.x, body.z) if maxf(absf(dx), absf(dz)) <= 1.0 else Arena.boxes

	if dx != 0.0:
		body.x += dx
		for b: MapBox in boxes:
			if not b.overlaps(body.x, body.y, body.z, top):
				continue
			var rise: float = b.y1 - body.y
			if walking and not b.closed and rise <= Rules.STEP_HEIGHT and fits(body.x, b.y1, body.z, body.crouch):
				_climb(body, rise)
				continue
			body.x = b.x0 - Rules.RADIUS - 1e-4 if dx > 0.0 else b.x1 + Rules.RADIUS + 1e-4
			hit |= HIT_X
	if dz != 0.0:
		body.z += dz
		for b: MapBox in boxes:
			if not b.overlaps(body.x, body.y, body.z, top):
				continue
			var rise: float = b.y1 - body.y
			if walking and not b.closed and rise <= Rules.STEP_HEIGHT and fits(body.x, b.y1, body.z, body.crouch):
				_climb(body, rise)
				continue
			body.z = b.z0 - Rules.RADIUS - 1e-4 if dz > 0.0 else b.z1 + Rules.RADIUS + 1e-4
			hit |= HIT_Z

	var rising: bool = body.vy > 0.0 # 天井に当たって止まった後に、隣の天井を床と取り違えないよう先に決めておく
	body.y += body.vy * dt
	body.on_ground = false
	for b: MapBox in boxes:
		if not b.overlaps(body.x, body.y, body.z, top):
			continue
		if rising or b.closed: # 乗れないものには、上から着くことがない
			body.y = b.y0 - top - 1e-4
		else:
			body.y = b.y1
			body.on_ground = true
		body.vy = 0.0
	if body.y <= 0.0:
		body.y = 0.0
		body.vy = 0.0
		body.on_ground = true
	if walking and not body.on_ground: # 階段を下りるときに宙に浮かず、段に足をつける
		var below: float = body.y - Rules.STEP_HEIGHT
		var floor_y: float = 0.0 if below <= 0.0 else -1.0
		for b: MapBox in boxes:
			if b.y1 <= body.y + 1e-6 and b.overlaps(body.x, below, body.z, top):
				floor_y = maxf(floor_y, b.y1)
		if floor_y >= 0.0:
			_climb(body, floor_y - body.y)
			body.vy = 0.0
			body.on_ground = true
	var limit: float = Arena.HALF - Rules.RADIUS
	body.x = clampf(body.x, -limit, limit)
	body.z = clampf(body.z, -limit, limit)
	return hit


## 直方体に当たるまでの距離。当たらなければ INF。
static func ray_box(o: PackedFloat64Array, d: PackedFloat64Array, x0: float, y0: float, z0: float, x1: float, y1: float, z1: float) -> float:
	var near: float = 0.0
	var far: float = INF
	var a: float
	var b: float
	if absf(d[0]) < 1e-9:
		if o[0] < x0 or o[0] > x1:
			return INF
	else:
		a = (x0 - o[0]) / d[0]
		b = (x1 - o[0]) / d[0]
		near = maxf(near, minf(a, b))
		far = minf(far, maxf(a, b))
		if near > far:
			return INF
	if absf(d[1]) < 1e-9:
		if o[1] < y0 or o[1] > y1:
			return INF
	else:
		a = (y0 - o[1]) / d[1]
		b = (y1 - o[1]) / d[1]
		near = maxf(near, minf(a, b))
		far = minf(far, maxf(a, b))
		if near > far:
			return INF
	if absf(d[2]) < 1e-9:
		if o[2] < z0 or o[2] > z1:
			return INF
	else:
		a = (z0 - o[2]) / d[2]
		b = (z1 - o[2]) / d[2]
		near = maxf(near, minf(a, b))
		far = minf(far, maxf(a, b))
		if near > far:
			return INF
	return near


## マップに当たるまでの距離。limit より先は調べず、何もなければ limit を返す。
static func ray_map(o: PackedFloat64Array, d: PackedFloat64Array, limit: float = Rules.RANGE) -> float:
	var best: float = limit
	# 通り道の升目を手前から順に見て、その升目の箱だけを調べる。もう当たった所より先の升目は見ない
	var side: float = Arena.RAY_CELL
	var ix: int = Arena.ray_cell_of(o[0])
	var iz: int = Arena.ray_cell_of(o[2])
	var step_x: int = 1 if d[0] > 0.0 else -1
	var step_z: int = 1 if d[2] > 0.0 else -1
	# 次の升目に入るまでの距離と、升目1つぶんの距離
	var next_x: float = ((ix + int(d[0] > 0.0)) * side - Arena.HALF - o[0]) / d[0] if absf(d[0]) > 1e-9 else INF
	var next_z: float = ((iz + int(d[2] > 0.0)) * side - Arena.HALF - o[2]) / d[2] if absf(d[2]) > 1e-9 else INF
	var wide_x: float = side / absf(d[0]) if absf(d[0]) > 1e-9 else INF
	var wide_z: float = side / absf(d[2]) if absf(d[2]) > 1e-9 else INF
	var low_y: float = minf(o[1], o[1] + d[1] * limit) - 1e-6
	var high_y: float = maxf(o[1], o[1] + d[1] * limit) + 1e-6
	while true:
		for b: MapBox in Arena.on_ray(ix, iz):
			if b.y0 <= high_y and b.y1 >= low_y:
				best = minf(best, ray_box(o, d, b.x0, b.y0, b.z0, b.x1, b.y1, b.z1))
		if best <= minf(next_x, next_z):
			break
		if next_x < next_z:
			ix += step_x
			next_x += wide_x
		else:
			iz += step_z
			next_z += wide_z
		if ix < 0 or iz < 0 or ix >= Arena.RAY_SIZE or iz >= Arena.RAY_SIZE:
			break
	if d[1] < 0.0:
		best = minf(best, -o[1] / d[1])
	return best


## 長さ limit の線分を遮る箱を1つ返す。何もなければ null。いちばん近い箱とは限らない。床は調べない。
static func blocker(o: PackedFloat64Array, d: PackedFloat64Array, limit: float) -> MapBox:
	var end_x: float = o[0] + d[0] * limit
	var end_y: float = o[1] + d[1] * limit
	var end_z: float = o[2] + d[2] * limit
	var low_x: float = minf(o[0], end_x) - 1e-6
	var high_x: float = maxf(o[0], end_x) + 1e-6
	var low_y: float = minf(o[1], end_y) - 1e-6
	var high_y: float = maxf(o[1], end_y) + 1e-6
	var low_z: float = minf(o[2], end_z) - 1e-6
	var high_z: float = maxf(o[2], end_z) + 1e-6
	for b: MapBox in Arena.boxes:
		if b.x0 > high_x or b.x1 < low_x or b.z0 > high_z or b.z1 < low_z or b.y0 > high_y or b.y1 < low_y:
			continue
		if ray_box(o, d, b.x0, b.y0, b.z0, b.x1, b.y1, b.z1) < limit:
			return b
	return null


## 足元が (x, y, z)、姿勢が crouch の人に当たるか。
static func ray_player(o: PackedFloat64Array, d: PackedFloat64Array, x: float, y: float, z: float, crouch: float) -> PlayerHit:
	var r: float = Rules.RADIUS
	var h: float = Rules.HEAD_RADIUS
	var neck: float = Body.neck_of(crouch)
	var head: float = ray_box(o, d, x - h, y + neck, z - h, x + h, y + Body.top_of(crouch) + 0.1, z + h)
	var torso: float = ray_box(o, d, x - r, y, z - r, x + r, y + neck, z + r)
	var hit: PlayerHit = PlayerHit.new()
	hit.head = head <= torso
	hit.dist = minf(head, torso)
	return hit


static func look_dir(yaw: float, pitch: float) -> PackedFloat64Array:
	var c: float = cos(pitch)
	return PackedFloat64Array([-sin(yaw) * c, sin(pitch), -cos(yaw) * c])

extends GutTest
## 広げたマップが、遊べる形になっているか。動きや道の計算そのものは、JS 版との突き合わせ(test_match.gd など)で確かめる。

## JS 版のマップの、中心から端まで
const JS_HALF: float = 22.0


func test_面積は_JS版の約2倍() -> void:
	assert_almost_eq((Arena.HALF / JS_HALF) ** 2, 2.0, 0.05)
	assert_eq(Arena.SIZE, int(Arena.HALF * 2.0))


func test_マップの端の外へは出られない() -> void:
	for side: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var body: Body = Body.new()
		body.x = side.x * 29.0 + side.y * 9.0
		body.z = side.y * 29.0 - side.x * 10.0
		for i: int in 120:
			BodyPhysics.step_body(body, side.x * 9.0, side.y * 9.0, false, 1.0 / 60.0)
		assert_almost_eq(maxf(absf(body.x), absf(body.z)), Arena.HALF - Rules.RADIUS, 0.01, str(side))


## 満員でも同じ場所に重ならず、どこからでもほかの場所へ歩いて行ける。
func test_リスポーンの場所は_マップの中で_立てて_互いに行き来できる() -> void:
	assert_gte(Arena.spawns.size(), Rules.MAX_HUMANS + Rules.ROOM_BOTS, "満員の人数ぶん")
	var first: Vector2i = Arena.spawns[0]
	var outside: int = 0
	for s: Vector2i in Arena.spawns:
		assert_lt(maxf(absf(s.x), absf(s.y)), Arena.HALF - Rules.RADIUS, "%s はマップの中" % s)
		assert_true(BodyPhysics.fits(s.x, 0.0, s.y, 0.0), "%s で立てる" % s)
		assert_has(Arena.spawns, -s, "向かい側にもある")
		for other: Vector2i in Arena.spawns:
			assert_true(other == s or Vector2(s).distance_to(Vector2(other)) >= 8.0, "%s と %s は離れている" % [s, other])
		outside += int(maxf(absf(s.x), absf(s.y)) > JS_HALF)
		for way: Array in [[first, s], [s, first]]:
			_reaches(Vector3(way[0].x, 0.0, way[0].y), Vector3(way[1].x, 0.0, way[1].y))
	assert_eq(outside, 8, "半分は、広げた所にある")


func test_ボットが巡回する地点は_すべてたどり着ける() -> void:
	for i: int in range(0, Arena.waypoints.size(), 3):
		_reaches(Vector3(Arena.spawns[0].x, 0.0, Arena.spawns[0].y), Vector3(Arena.waypoints[i], Arena.waypoints[i + 1], Arena.waypoints[i + 2]))


func _reaches(from: Vector3, to: Vector3) -> void:
	var end: Nav.PathPoint = Nav.find_path(from.x, from.y, from.z, to.x, to.y, to.z)[-1]
	assert_lt(Vector3(end.x, end.y, end.z).distance_to(to), 1.5, "%s から %s へ行ける" % [from, to])


## 広げた所に、隠れる物のない広場がない。
func test_広げた所の地面は_どこからでも_近くに身を隠せる物がある() -> void:
	var worst: float = 0.0
	for x: int in range(-30, 31):
		for z: int in range(-30, 31):
			if maxi(absi(x), absi(z)) <= JS_HALF:
				continue
			var nearest: float = INF
			for b: MapBox in Arena.boxes.slice(4): # 先頭の4つは外周の壁
				if b.y0 < 0.5 and b.y1 >= 1.0:
					nearest = minf(nearest, Vector2(maxf(0.0, maxf(b.x0 - x, x - b.x1)), maxf(0.0, maxf(b.z0 - z, z - b.z1))).length())
			worst = maxf(worst, nearest)
	assert_lt(worst, 6.5, "いちばん遠い所で %.1f m" % worst)


## 箱を升目で引いても、全部の箱を調べたときと同じ所に当たる。
func test_弾の当たる所は_全部の箱を調べたときと同じ() -> void:
	var random: SeededRandom = SeededRandom.new(4)
	var bad: int = 0
	for i: int in 2000:
		var from: PackedFloat64Array = PackedFloat64Array([(random.next() - 0.5) * 61.0, random.next() * 8.0, (random.next() - 0.5) * 61.0])
		var yaw: float = random.next() * 7.0 if i % 5 != 0 else (i % 4) * PI / 2.0 # 軸に沿う向きも混ぜる
		var dir: PackedFloat64Array = BodyPhysics.look_dir(yaw, random.next() * 2.0 - 1.0 if i % 3 != 0 else 0.0)
		var limit: float = Rules.RANGE if i % 2 == 0 else random.next() * 40.0 + 0.1
		var want: float = limit if dir[1] >= 0.0 else minf(limit, -from[1] / dir[1])
		for b: MapBox in Arena.boxes:
			want = minf(want, BodyPhysics.ray_box(from, dir, b.x0, b.y0, b.z0, b.x1, b.y1, b.z1))
		bad += int(BodyPhysics.ray_map(from, dir, limit) != want)
	assert_eq(bad, 0)

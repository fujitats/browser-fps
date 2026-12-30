extends GutTest
## 広げたマップ1が、遊べる形になっているか。出現地点と巡回地点は、どのマップも同じ決まりなので test_maps.gd にある。動きや道の計算そのものは、正解の記録との突き合わせ(test_golden.gd)で確かめる。

## 広げる前のマップの、中心から端まで
const OLD_HALF: float = 22.0


func test_面積は_もとのマップの約2倍() -> void:
	assert_almost_eq((Arena.HALF / OLD_HALF) ** 2, 2.0, 0.05)
	assert_eq(Arena.SIZE, int(Arena.HALF * 2.0))


func test_マップの端の外へは出られない() -> void:
	for side: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var body: Body = Body.new()
		body.x = side.x * 29.0 + side.y * 9.0
		body.z = side.y * 29.0 - side.x * 10.0
		for i: int in 120:
			BodyPhysics.step_body(body, side.x * 9.0, side.y * 9.0, false, 1.0 / 60.0)
		assert_almost_eq(maxf(absf(body.x), absf(body.z)), Arena.HALF - Rules.RADIUS, 0.01, str(side))


## 広げた所に、隠れる物のない広場がない。
func test_広げた所の地面は_どこからでも_近くに身を隠せる物がある() -> void:
	var worst: float = 0.0
	for x: int in range(-30, 31):
		for z: int in range(-30, 31):
			if maxi(absi(x), absi(z)) <= OLD_HALF:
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

extends GoldenTest
## 復活後の無敵・サーチ・スコープの一発の決まり。試合まるごとの動きは、正解の記録と比べる(test_golden.gd)。


## いつ倒されても、復活までの残りはちょうど3秒から、無敵の残りはちょうど5秒から始まり、復活から299回目の更新までは防ぎ、300回目では当たる。
## 記録を作り直すと一緒に変わってしまわないよう、決めた値を数で確かめる。
func test_復活後の無敵は_いつ復活してもちょうど5秒() -> void:
	for row: Array in golden("guardEdges"):
		assert_eq(GoldenRecorder.difference(row.slice(1), [3, 5, 100, 75], "%d 回目に倒したとき" % int(row[0])), "")
		assert_eq(ceili(row[1]), 3, "復活までの秒数の表示の始まり")
		assert_eq(ceili(row[2]), 5, "無敵の表示の始まり")


func _updates(world: GameWorld, count: int) -> void:
	for i: int in count:
		world.update(1.0 / 60.0)


## 向かい合って、10m先の胴か頭を狙う姿勢。
func _facing(x: float, life: int, head: bool = false) -> Pose:
	var body: Body = Body.new()
	body.x = x
	body.z = -18.0
	return Pose.of(body, -PI / 2.0 if x < 0.0 else PI / 2.0, 0.0 if head else atan2(-0.7, 10.0), life)


## マップの隅から隅(約62m)でも見つける。倒れている相手と自分は入れず、使えるまでの12秒は変わらない。
func test_サーチは_どれだけ離れていても_生きている相手全員を見つける() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("自分")
	for i: int in 4:
		world.add("相手%d" % i)
	world.update(1.0 / 60.0)
	var places: Array[Vector2] = [Vector2(-21.5, -21.5), Vector2(-19.0, -21.5), Vector2(21.5, 21.5), Vector2(21.5, -21.5), Vector2(0.0, 18.0)]
	var i: int = 0
	for p: Fighter in world.players.values():
		p.x = places[i].x
		p.y = 0.0
		p.z = places[i].y
		i += 1
	var dead: Fighter = world.players.values()[4]
	dead.alive = false
	world.take_events()
	var pose: Pose = _facing(0.0, me.life)
	pose.x = me.x
	pose.z = me.z
	world.scan_from(me.id, pose)
	var result: GameEvent = world.take_events()[0]
	assert_eq(result.marks.map(func(m: GameEvent.Mark) -> Vector2: return Vector2(m.x, m.z)), [places[1], places[2], places[3]])
	assert_eq(result.wait, 12.0)
	world.scan_from(me.id, pose)
	assert_false(world.take_events()[0].accepted, "続けては使えない")


## 覗いて12発を撃つ。威力は距離だけで決まり、足でも、しゃがんだ相手でも同じ。離れると、頭でも1回では倒れない。
func test_スコープの一発は_離れるほど威力が下がる() -> void:
	var near: Array = [[false, 60, 40], [false, 60, 0]]
	for row: Array in [
		[2.0, near, [[true, 120, 0]]],
		[10.0, near, [[true, 120, 0]]],
		[20.0, near, [[true, 108, 0]]],
		[34.0, [[false, 48, 52], [false, 48, 4], [false, 48, 0]], [[true, 96, 4], [true, 96, 0]]],
		[41.0, [[false, 36, 64], [false, 36, 28], [false, 36, 0]], [[true, 84, 16], [true, 84, 0]]],
	]:
		var far: float = row[0]
		for crouch: float in [0.0, 1.0]:
			for height: float in [0.1, 0.5]:
				assert_eq(_scoped_hits(far, crouch, height), row[1], "%s m 先の高さ %s、しゃがみ %s" % [far, height, crouch])
			assert_eq(_scoped_hits(far, crouch, 1.5 - Rules.CROUCH_DROP * crouch), row[2], "%s m 先の頭、しゃがみ %s" % [far, crouch])


## 相手が倒れるまで、足元から height の所を全弾の一発で撃つ。1回ごとに [頭か, 威力, 残りの体力]。
func _scoped_hits(far: float, crouch: float, height: float) -> Array:
	var world: GameWorld = GameWorld.new(SeededRandom.new(23))
	var a: Fighter = world.add("a")
	var b: Fighter = world.add("b")
	var from: Body = Body.new()
	from.x = -20.5 # 41m 先もマップの中に入る場所
	from.z = -18.0
	var to: Body = Body.new()
	to.x = from.x + far
	to.z = from.z
	to.crouch = crouch
	world.move(b.id, Pose.of(to, 0.0, 0.0, b.life))
	world.update(1.0 / 60.0)
	var hits: Array = []
	for i: int in 5:
		if not b.alive:
			break
		world.shoot_from(a.id, Pose.of(from, -PI / 2.0, atan2(height - Rules.EYE, far), a.life), world.time, true)
		for e: GameEvent in world.take_events():
			if e.kind == GameEvent.Kind.HIT:
				hits.append([e.head, e.amount, b.hp])
		world.reload(a.id, a.life)
		_updates(world, 120)
	return hits

extends GoldenTest
## ボットの道と、試合まるごと(射撃・命中・得点・復活・サーチ・ボットの判断)が JS 版と同じか。


func test_ボットの道() -> void:
	for row: Dictionary in golden("paths"):
		var got: Array = []
		for p: Nav.PathPoint in Nav.find_path(row.from[0], row.from[1], row.from[2], row.to[0], row.to[1], row.to[2]):
			got.append_array([p.x, p.y, p.z, int(p.jump)])
		var want: Array = []
		for p: Array in row.path:
			want.append_array(p)
		assert_true(same(got, want, "%s から %s への道" % [row.from, row.to]))


func test_画面に出す位置の補間() -> void:
	var buffer: SnapshotBuffer = SnapshotBuffer.new()
	for row: Dictionary in golden("interpolation"):
		var view: Snapshot.PlayerView = Snapshot.PlayerView.new()
		view.id = 1
		view.life = int(row.player[0])
		view.x = row.player[1]
		view.y = row.player[2]
		view.z = row.player[3]
		view.yaw = row.player[4]
		view.pitch = row.player[5]
		view.crouch = row.player[6]
		var snapshot: Snapshot = Snapshot.new()
		snapshot.time = row.time
		snapshot.players.append(view)
		buffer.push(snapshot, row.now)
		assert_almost_eq(buffer.view_time(row.at), float(row.view), TOLERANCE)
		var p: Snapshot.PlayerView = buffer.sample(row.at)[0]
		assert_true(same([p.x, p.y, p.z, p.yaw, p.pitch, p.crouch], row.shown, "%s 秒の表示" % row.time))


## 1手ごとの、2人の無敵の残り・撃たれた人の体力と生死。
func test_復活後の無敵() -> void:
	for steps: Array in golden("guard"):
		var world: GameWorld = GameWorld.new(SeededRandom.new(21))
		world.bots_use_skills = false # 途中で出る分身も、JS 版のボットと同じ動きにする
		var a: Fighter = world.add("a")
		var b: Fighter = world.add("b")
		for i: int in steps.size():
			var step: Array = steps[i]
			_guard_action(world, a, b, step[0], int(step[1]))
			assert_true(same([world.guard_left(a), world.guard_left(b), b.hp, int(b.alive)], step.slice(2), "%d 手目の %s" % [i, step[0]]))


## いつ倒されても、復活までの残りはちょうど3秒から、無敵の残りはちょうど5秒から始まり、復活から299回目の更新までは防ぎ、300回目では当たる。
## 時刻は足し算でずれるので、倒す時を1更新ずつずらして試す。
func test_復活後の無敵は_いつ復活してもちょうど5秒() -> void:
	for want: Array in golden("guardEdges"):
		var world: GameWorld = GameWorld.new(SeededRandom.new(22))
		var a: Fighter = world.add("a")
		var b: Fighter = world.add("b")
		_updates(world, int(want[0]))
		world._damage(a, b, false, Rules.MAX_HP)
		var got: Array = [want[0], world.snapshot().players[1].respawn_in]
		while not b.alive:
			world.update(1.0 / 60.0)
		got.append(world.guard_left(b))
		_updates(world, 299)
		world._damage(a, b, false, 25)
		got.append(b.hp)
		_updates(world, 1)
		world._damage(a, b, false, 25)
		got.append(b.hp)
		assert_true(same(got, want, "%d 回目に倒したとき" % int(want[0])))
		assert_true(same(got, [want[0], Rules.RESPAWN_DELAY, Rules.GUARD_TIME, 100, 75], "%d 回目に倒したときの決まり" % int(want[0])))
		assert_eq(ceili(got[1]), 3, "復活までの秒数の表示の始まり")
		assert_eq(ceili(got[2]), 5, "無敵の表示の始まり")


func _updates(world: GameWorld, count: int) -> void:
	for i: int in count:
		world.update(1.0 / 60.0)


func _guard_action(world: GameWorld, a: Fighter, b: Fighter, action: String, value: int) -> void:
	match action:
		"wait":
			for i: int in value:
				world.update(1.0 / 60.0)
		"place":
			world.move(a.id, _facing(-5.0, a.life))
			world.move(b.id, _facing(5.0, b.life))
			world.update(1.0 / 60.0)
		"hit":
			world.shoot_from(a.id, _facing(-5.0, a.life, value == 1), world.time, value == 1)
			if value == 1: # 弾を使い切るので装填する
				world.reload(a.id, a.life)
		"click":
			world.drop_guard(b.id, b.life - value)
		"shoot":
			world.shoot_from(b.id, _facing(5.0, b.life - value), world.time, false)
		"empty":
			b.weapon.ammo = 0
		"others":
			b.weapon.ammo = 1
			world.move(b.id, _facing(5.0, b.life))
			world.reload(b.id, b.life)
			world.scan_from(b.id, _facing(5.0, b.life))
		_:
			fail_test("知らない手です: " + action)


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


## 覗いて12発を撃つ。頭以外は、足でも、しゃがんだ相手でも、近くで2回、遠くでは5回かかる。頭は、約13m までなら1回で倒れる。
func test_スコープの一発の威力() -> void:
	var expected: Dictionary = { # 距離ごとの [頭以外, 頭]。弾1発は 5と10・5と9・4と9・4と8・4と7・2と4・2と4
		2.0: [[[false, 60, 40], [false, 60, 0]], [[true, 120, 0]]],
		10.0: [[[false, 60, 40], [false, 60, 0]], [[true, 108, 0]]],
		13.0: [[[false, 48, 52], [false, 48, 4], [false, 48, 0]], [[true, 108, 0]]],
		14.0: [[[false, 48, 52], [false, 48, 4], [false, 48, 0]], [[true, 96, 4], [true, 96, 0]]],
		20.0: [[[false, 48, 52], [false, 48, 4], [false, 48, 0]], [[true, 84, 16], [true, 84, 0]]],
		34.0: [[[false, 24, 76], [false, 24, 52], [false, 24, 28], [false, 24, 4], [false, 24, 0]], [[true, 48, 52], [true, 48, 4], [true, 48, 0]]],
		41.0: [[[false, 24, 76], [false, 24, 52], [false, 24, 28], [false, 24, 4], [false, 24, 0]], [[true, 48, 52], [true, 48, 4], [true, 48, 0]]],
	}
	for far: float in expected:
		for crouch: float in [0.0, 1.0]:
			for height: float in [0.1, 0.5]:
				assert_eq(_scoped_hits(far, crouch, height), expected[far][0], "%s m 先の高さ %s、しゃがみ %s" % [far, height, crouch])
			assert_eq(_scoped_hits(far, crouch, 1.5 - Rules.CROUCH_DROP * crouch), expected[far][1], "%s m 先の頭、しゃがみ %s" % [far, crouch])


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


func test_試合まるごと() -> void:
	for scene: Dictionary in golden("matches"):
		assert_true(_replay(scene), "種 %d の試合" % int(scene.seed))


func _replay(scene: Dictionary) -> bool:
	var world: GameWorld = GameWorld.new(SeededRandom.new(int(scene.seed)))
	world.bots_use_skills = false # スキルや特別な動きを使うのは Godot 版だけなので、突き合わせでは止める
	var me: Fighter = world.add("自分")
	for i: int in int(scene.bots):
		world.add("ボット%d" % (i + 1), true)
	var label: String = "種 %d の試合" % int(scene.seed)
	var body: PlayerBody = null
	var life: int = 0
	var input: MoveInput = MoveInput.new()
	var shoot: int = 0
	var left: int = 0
	var next_step: int = 0
	var next_event: int = 0
	var perch: Array = [] if scene.perch == null else scene.perch # 人が立ったままの場所 [x, y, z]。空なら動き回る
	var recorder: SoundRecorder = SoundRecorder.new()
	var ears: Soundscape = Soundscape.new(recorder)
	var play: Play = Play.new(SoloSession.new("", 0)) # 音のきっかけに、自分の体と様子を渡すための入れ物
	for i: int in int(scene.frames):
		recorder.frame = i
		left -= 1
		if next_step < scene.steps.size() and int(scene.steps[next_step][0]) == i:
			var s: Array = scene.steps[next_step]
			next_step += 1
			left = int(s[1]) - 1
			input.forward = float(s[2]) if perch.is_empty() else 0.0
			input.side = float(s[3]) if perch.is_empty() else 0.0
			input.yaw = s[4]
			input.pitch = s[5]
			input.jump = s[6] and perch.is_empty()
			input.sprint = s[7]
			input.crouch = s[8]
			shoot = int(s[9])
		if me.life != life:
			life = me.life
			body = PlayerBody.at(me.x, me.y, me.z) if perch.is_empty() else PlayerBody.at(perch[0], perch[1], perch[2])
		if me.alive:
			body.step(input, 1.0 / 60.0)
			world.move(me.id, Pose.of(body, input.yaw, input.pitch, life))
			if shoot == 3:
				if left == 5:
					world.scan_from(me.id, Pose.of(body, input.yaw, input.pitch, life))
			elif shoot > 0 and left % 6 == 0:
				_shoot_nearest(world, me, body, shoot == 2)
			if me.weapon.ammo == 0:
				world.reload(me.id, life)
		if body != null:
			play.body = body
		play.life = life
		play.alive = me.alive
		play.hp = me.hp
		play.controls.scoping = shoot == 2
		play.scan_wait = maxf(0.0, play.scan_wait - 1.0 / 60.0)
		ears.own(play, 1.0 / 60.0)
		world.update(1.0 / 60.0)
		for e: GameEvent in world.take_events():
			if e.only == 0 or e.only == me.id:
				ears.event(e, me.id, i / 59.9)
			if e.kind == GameEvent.Kind.SCAN and e.only == me.id:
				play.scan_wait = e.wait
			if next_event >= scene.events.size():
				fail_test("%s: JS 版にない出来事が起きました(%d フレーム目)" % [label, i])
				return false
			var want: Array = scene.events[next_event]
			next_event += 1
			if want[1] != _kind_name(e) or not same([i] + _numbers(e), [want[0]] + want.slice(2), "%s の %d フレーム目の %s" % [label, i, want[1]]):
				if want[1] != _kind_name(e):
					fail_test("%s: %d フレーム目の出来事が違います。Godot %s、JS %s" % [label, i, _kind_name(e), want[1]])
				return false
		ears.settle()
		ears.others(world.snapshot().players, me.id, i / 60.0)
		_nudge(ears._my_steps) # 足音が1コマずれないよう、記録を作ったときと同じだけ半歩を増やす
		for other: Soundscape.Other in ears._others.values():
			_nudge(other.steps)
		if i % 30 == 29:
			var row: Array = scene.samples[floori(i / 30.0)]
			var n: int = 0
			assert_eq(world.players.size(), row.size(), "%s の %d フレーム目の人数" % [label, i])
			for p: Fighter in world.players.values():
				if not same([p.x, p.y, p.z, p.yaw, p.pitch, p.hp, p.kills, p.deaths, p.weapon.ammo, world.guard_left(p)], row[n], "%s の %d フレーム目の %s" % [label, i, p.name]):
					return false
				n += 1
	assert_eq(next_event, scene.events.size(), label + " の出来事の数")
	var heard: Array[Array] = recorder.heard
	recorder.free()
	return _same_sounds(heard, scene.sounds, label)


func _nudge(steps: Soundscape.Steps) -> void:
	if steps._walked == 1.05:
		steps._walked += 0.013


## 鳴らした音の順番・時・場所・鳴らし分けが同じか。
func _same_sounds(got: Array[Array], want: Array, label: String) -> bool:
	for i: int in mini(got.size(), want.size()):
		if got[i][1] != want[i][1] or got[i].size() != want[i].size():
			fail_test("%s: %d 番目の音が違います。Godot %s、JS %s" % [label, i, got[i], want[i]])
			return false
		var numbers: Array = want[i].slice(2).map(func(v: Variant) -> float: return NAN if v == null else float(v))
		if not same([got[i][0]] + got[i].slice(2).filter(_known), [want[i][0]] + numbers.filter(_known), "%s の %d 番目の音 %s" % [label, i, want[i][1]]):
			return false
	assert_eq(got.size(), want.size(), label + " の音の数")
	return got.size() == want.size()


func _known(v: float) -> bool:
	return not is_nan(v)


func _shoot_nearest(world: GameWorld, me: Fighter, body: PlayerBody, scoped: bool) -> void:
	var foe: Fighter = null
	var best: float = INF
	for p: Fighter in world.players.values():
		var far: float = sqrt((p.x - body.x) ** 2 + (p.z - body.z) ** 2)
		if p != me and p.alive and far < best:
			foe = p
			best = far
	var yaw: float = 0.0
	var pitch: float = 0.0
	if foe != null:
		yaw = atan2(-(foe.x - body.x), -(foe.z - body.z))
		pitch = atan2(foe.y + 1.0 - body.eye_height(), best)
	world.shoot_from(me.id, Pose.of(body, yaw, pitch, me.life), world.time - 0.1, scoped)


func _kind_name(e: GameEvent) -> String:
	return (GameEvent.Kind.find_key(e.kind) as String).to_lower()


func _numbers(e: GameEvent) -> Array:
	match e.kind:
		GameEvent.Kind.SHOT:
			return [e.by, e.bullets, int(e.scoped)] + Array(e.to)
		GameEvent.Kind.HIT:
			return [e.by, e.target, int(e.head), e.amount] + Array(e.from)
		GameEvent.Kind.KILL:
			return [e.by, e.target]
		GameEvent.Kind.SCAN:
			var row: Array = [e.only, e.wait, e.marks.size() if e.accepted else -1]
			for m: GameEvent.Mark in e.marks:
				row.append_array([m.id, m.life, m.x, m.y, m.z, m.crouch])
			return row
	return [e.only]

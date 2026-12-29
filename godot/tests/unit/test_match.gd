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


func test_試合まるごと() -> void:
	for scene: Dictionary in golden("matches"):
		assert_true(_replay(scene), "種 %d の試合" % int(scene.seed))


func _replay(scene: Dictionary) -> bool:
	var world: GameWorld = GameWorld.new(SeededRandom.new(int(scene.seed)))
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
	for i: int in int(scene.frames):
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
		world.update(1.0 / 60.0)
		for e: GameEvent in world.take_events():
			if next_event >= scene.events.size():
				fail_test("%s: JS 版にない出来事が起きました(%d フレーム目)" % [label, i])
				return false
			var want: Array = scene.events[next_event]
			next_event += 1
			if want[1] != _kind_name(e) or not same([i] + _numbers(e), [want[0]] + want.slice(2), "%s の %d フレーム目の %s" % [label, i, want[1]]):
				if want[1] != _kind_name(e):
					fail_test("%s: %d フレーム目の出来事が違います。Godot %s、JS %s" % [label, i, _kind_name(e), want[1]])
				return false
		if i % 30 == 29:
			var row: Array = scene.samples[floori(i / 30.0)]
			var n: int = 0
			for p: Fighter in world.players.values():
				if not same([p.x, p.y, p.z, p.yaw, p.pitch, p.hp, p.kills, p.deaths, p.weapon.ammo], row[n], "%s の %d フレーム目の %s" % [label, i, p.name]):
					return false
				n += 1
	assert_eq(next_event, scene.events.size(), label + " の出来事の数")
	return true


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
			return [e.by, e.target, int(e.head), e.amount]
		GameEvent.Kind.KILL:
			return [e.by, e.target]
		GameEvent.Kind.SCAN:
			var row: Array = [e.only, e.wait, e.marks.size() if e.accepted else -1]
			for m: GameEvent.Mark in e.marks:
				row.append_array([m.id, m.life, m.x, m.y, m.z, m.crouch])
			return row
	return [e.only]

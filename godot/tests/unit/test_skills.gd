extends GutTest
## スキル(グラップル・シールド・スピード)の決まり、Tab での切り替え、共通の待ち時間、ほかの人からの見え方。

const DT: float = 1.0 / 60.0

var _rooms: Dictionary = {}


func before_each() -> void:
	Arena.use(Arena.FIRST)


func after_each() -> void:
	for network: FakeNetwork in _rooms.values():
		network._links.clear() # 互いに持ち合っているので、放すと消える
	_rooms.clear()


func _speed(body: PlayerBody) -> float:
	return sqrt(body.going_x ** 2 + body.going_z ** 2)


## 北の広い所から、北の外周の壁の上のほうへ撃ち込んだ体。
func _hooked(pitch: float = 0.35) -> PlayerBody:
	var body: PlayerBody = PlayerBody.at(9.0, 0.0, -14.0)
	assert_true(body.grapple.start(body, 0.0, pitch))
	return body


func _step(body: PlayerBody, frames: int, input: MoveInput = MoveInput.new()) -> void:
	for i: int in frames:
		body.step(input, DT)


# ---- グラップルの動き ----

func test_グラップル_引かれて近づき_歩くよりずっと速く_壁にめり込まない() -> void:
	var body: PlayerBody = _hooked()
	var hook: PackedFloat64Array = body.hook
	var start: float = body.z - hook[2]
	assert_gt(start, 10.0)
	var fastest: float = 0.0
	var frames: int = 0
	while body.grapple.pulling:
		_step(body, 1)
		frames += 1
		fastest = maxf(fastest, sqrt(_speed(body) ** 2 + body.vy ** 2))
		assert_true(BodyPhysics.fits(body.x, body.y, body.z, body.crouch))
	assert_lt(frames * DT, start / Rules.SPRINT_SPEED, "走るより早く着く")
	assert_gt(body.y, 1.0, "上へも引かれる")
	assert_between(fastest, Rules.SPRINT_SPEED * 1.3, Grapple.SPEED + 1.0)
	assert_eq(body.hook.size(), 0, "着いたら外れる")
	_step(body, 240)
	assert_true(body.on_ground)
	assert_false(body.grapple.active)


func test_グラップル_途中で外すと_勢いのまま飛び_着地で終わる() -> void:
	var body: PlayerBody = _hooked()
	_step(body, 20)
	body.grapple.release(body)
	var speed: float = _speed(body)
	assert_gt(speed, Rules.SPRINT_SPEED)
	var z: float = body.z
	_step(body, 10)
	assert_almost_eq(z - body.z, speed * DT * 10.0, 0.2, "何も押さなくても進み続ける")
	_step(body, 240)
	assert_true(body.on_ground)
	assert_eq(_speed(body), 0.0)


func test_グラップル_跳ぶキーで外すと_上へ跳び_ブリンクは残る() -> void:
	var body: PlayerBody = _hooked()
	_step(body, 15)
	var vy: float = body.vy
	var jump: MoveInput = MoveInput.new()
	jump.jump = true
	_step(body, 1, jump)
	assert_false(body.grapple.pulling)
	assert_gt(body.vy, minf(vy, Grapple.RISE_MAX - 1.0))
	assert_eq(body.blink_wait, 0.0)
	_step(body, 1)
	_step(body, 1, jump)
	assert_gt(body.blink_left, 0.0, "続けてブリンクもできる")


func test_グラップル_横に走りながら使うと_弧を描く() -> void:
	var body: PlayerBody = PlayerBody.at(9.0, 0.0, -14.0)
	var run: MoveInput = MoveInput.new()
	run.side = -1.0
	_step(body, 5, run)
	var x: float = body.x
	body.grapple.start(body, 0.0, 0.35)
	_step(body, 15, run)
	assert_lt(body.x, x - 1.0, "横の勢いを保つ")
	var side: float = body.going_x
	body.grapple.release(body)
	_step(body, 5)
	assert_almost_eq(body.going_x, side, 1e-6)


func test_グラップル_届かない所と近すぎる所には撃てない() -> void:
	var body: PlayerBody = PlayerBody.at(9.0, 0.0, -14.0)
	assert_false(body.grapple.start(body, 0.0, 1.4), "空")
	assert_false(body.grapple.start(body, 0.0, -1.5), "足元")
	assert_false(body.grapple.active)
	assert_eq(body.hook.size(), 0)


## どのマップのどの出現地点から、どこへ撃っても、めり込まず、知らせてよい高さを超えず、必ず終わる。
func test_グラップル_どのマップでも_めり込まず終わる() -> void:
	var tried: int = 0
	for number: int in Arena.numbers():
		Arena.use(number)
		for spot: Vector2i in Arena.spawns:
			for i: int in 8:
				var body: PlayerBody = PlayerBody.at(spot.x, 0.0, spot.y)
				if not body.grapple.start(body, TAU / 8.0 * i, 0.15 + 0.2 * (i % 4)):
					continue
				tried += 1
				var broken: bool = false
				for frame: int in 400:
					var jump: MoveInput = MoveInput.new()
					jump.jump = frame == 30 # 上へ跳んで外す
					jump.forward = float(i % 2)
					jump.yaw = TAU / 8.0 * i
					body.step(jump, DT)
					broken = broken or not BodyPhysics.fits(body.x, body.y, body.z, body.crouch) or body.y > Wire.HIGHEST
				assert_false(broken, "マップ%d %s 向き%d" % [number, spot, i])
				assert_false(body.grapple.active)
	assert_gt(tried, 200)
	Arena.use(Arena.FIRST)


# ---- シールドとスピード ----

func _duel() -> Array[Fighter]:
	var made: Array[Fighter] = []
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	_world = world
	for z: float in [-18.0, -18.0]:
		var p: Fighter = world.add("人")
		p.z = z
		made.append(p)
	made[0].x = -3.0
	made[1].x = 3.0
	world.update(DT)
	return made


var _world: GameWorld


## a から b へ撃って、減った体力。
func _shoot(a: Fighter, b: Fighter) -> int:
	a.weapon.refill()
	var before: int = b.hp
	_world.fire(a, atan2(a.x - b.x, a.z - b.z), -0.1, _world.time, true)
	var lost: int = before - b.hp
	b.hp = Rules.MAX_HP
	return lost


func test_シールド_前からの弾だけを_続く間だけ防ぐ() -> void:
	var pair: Array[Fighter] = _duel()
	var user: Fighter = pair[1]
	for yaw: float in [PI / 2.0, PI / 2.0 + 0.9, 0.0, -PI / 2.0]: # user から見た相手は -x の向き(yaw = PI / 2)
		user.yaw = yaw
		user.skill_ready_at = 0.0
		user.shield_until = 0.0
		for i: int in 3:
			_world.update(DT)
		assert_gt(_shoot(pair[0], user), 0, "盾がなければ当たる")
		_world.use_skill(user.id, Pose.of(user, yaw, 0.0, user.life), Skill.Kind.SHIELD)
		for i: int in 3:
			_world.update(DT)
		assert_between(_world.snapshot().find(user.id).shield, Shield.TIME - 0.1, Shield.TIME)
		if absf(yaw - PI / 2.0) < Shield.HALF_ANGLE:
			assert_eq(_shoot(pair[0], user), 0, "正面 %.1f" % yaw)
		else:
			assert_gt(_shoot(pair[0], user), 0, "横と後ろ %.1f" % yaw)
	user.yaw = PI / 2.0
	user.shield_until = _world.time + Shield.TIME
	for i: int in ceili(Shield.TIME / DT) + 2:
		_world.update(DT)
	assert_eq(_world.snapshot().find(user.id).shield, 0.0)
	assert_gt(_shoot(pair[0], user), 0, "時間が過ぎたら当たる")


func test_シールド_撃つと消える() -> void:
	var pair: Array[Fighter] = _duel()
	_world.use_skill(pair[1].id, Pose.of(pair[1], PI / 2.0, 0.0, pair[1].life), Skill.Kind.SHIELD)
	_world.update(DT)
	assert_true(_world.is_shielded(pair[1]))
	_shoot(pair[1], pair[0])
	assert_false(_world.is_shielded(pair[1]))


func test_シールド_弾を込めているボットが使い_出している間は撃たない() -> void:
	var pair: Array[Fighter] = _duel()
	_world.remove(pair[1].id)
	var bot: Fighter = _world.add("ボット", true, BotStrength.of(BotStrength.Level.STRONG))
	var used: int = 0
	var broken: int = 0
	for i: int in 3600:
		pair[0].hp = Rules.MAX_HP * 100
		bot.x = 3.0
		bot.z = -18.0
		var was: bool = _world.is_shielded(bot)
		_world.update(DT)
		for e: GameEvent in _world.take_events():
			used += int(e.kind == GameEvent.Kind.SKILL and e.only == bot.id and e.accepted and e.skill == Skill.Kind.SHIELD)
			broken += int(e.kind == GameEvent.Kind.SHOT and e.by == bot.id and was)
	assert_between(used, 1, ceili(60.0 / Shield.INTERVAL) + 1)
	assert_eq(broken, 0)


func test_スピード_効いている間だけ速い() -> void:
	var body: PlayerBody = PlayerBody.at(-9.0, 0.0, -18.0)
	var walk: MoveInput = MoveInput.new()
	walk.side = 1.0
	body.boost_left = DT * 10.0
	_step(body, 10, walk)
	assert_almost_eq(body.x, -9.0 + Rules.SPRINT_SPEED * Boost.SPEED * DT * 10.0, 0.05)
	_step(body, 2, walk)
	assert_almost_eq(_speed(body), Rules.SPRINT_SPEED, 1e-6)
	assert_lt(Rules.SPRINT_SPEED * Boost.SPEED, 16.0, "ほかの人の画面で、ブリンクの音にならない速さ")


# ---- 待ち時間 ----

func test_待ち時間は共通で_替えても使えず_使ったスキルの長さだけ待つ() -> void:
	var pair: Array[Fighter] = _duel()
	var me: Fighter = pair[0]
	pair[1].owner = me.id # 入れ替えには、自分の分身が要る
	for used: Skill.Kind in Skill.Kind.values():
		me.skill_ready_at = 0.0
		assert_true(_world.use_skill(me.id, Pose.of(me, 0.0, 0.0, me.life), used, pair[1].id).accepted)
		for other: Skill.Kind in Skill.Kind.values():
			var answer: GameEvent = _world.use_skill(me.id, Pose.of(me, 0.0, 0.0, me.life), other)
			assert_false(answer.accepted)
			assert_almost_eq(answer.wait, Skill.interval(used), 1e-6)
		for i: int in ceili(Skill.interval(used) / DT) + 1:
			_world.update(DT)
		assert_true(_world.use_skill(me.id, Pose.of(me, 0.0, 0.0, me.life), Skill.Kind.BOOST).accepted)


func test_倒されると効果が消え_倒しても待ち時間は残る() -> void:
	var pair: Array[Fighter] = _duel()
	pair[1].hook = PackedFloat64Array([0.0, 3.0, 0.0])
	_world.use_skill(pair[1].id, Pose.of(pair[1], 0.0, 0.0, pair[1].life), Skill.Kind.BOOST)
	_world.use_skill(pair[0].id, Pose.of(pair[0], 0.0, 0.0, pair[0].life), Skill.Kind.SHIELD)
	pair[1].hp = 1
	_shoot(pair[0], pair[1])
	assert_false(pair[1].alive)
	var view: Snapshot.PlayerView = _world.snapshot().find(pair[1].id)
	assert_false(view.boost or view.shield > 0.0 or not view.hook.is_empty())
	assert_gt(pair[0].skill_ready_at, _world.time)


# ---- 画面と操作 ----

func _game() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.start()
	await wait_process_frames(4)
	main.set_physics_process(false)
	main.holds_mouse = func() -> bool: return true
	main.play = Play.new(SoloSession.new("テスト", 0, SeededRandom.new(1)))
	main.play.event_happened.connect(main._on_event)
	_run(main, 2)
	main._process(DT)
	return main


var _time: float = 0.0


func _run(main: Main, frames: int) -> void:
	for i: int in frames:
		_time += DT
		main.play.tick(DT, _time)


func _key(main: Main, code: Key, pressed: bool = true) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	main._input(event)


func _click(main: Main, index: MouseButton = MOUSE_BUTTON_LEFT, pressed: bool = true) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	main._input(event)


func _move_mouse(main: Main, by: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.relative = by
	main._input(event)


func test_Tab_数字キーで選べ_走り続けられ_次も覚えている() -> void:
	var main: Main = await _game()
	var x: float = main.play.body.x
	var z: float = main.play.body.z
	_key(main, KEY_W)
	_key(main, KEY_TAB)
	assert_true(main.hud.select.visible)
	_run(main, 10)
	assert_almost_eq(sqrt((main.play.body.x - x) ** 2 + (main.play.body.z - z) ** 2), 1.5, 0.05, "選んでいる間も走る")
	_key(main, KEY_3)
	assert_false(main.hud.select.visible)
	assert_eq(main.play.skill, Skill.Kind.SHIELD)
	assert_eq(Settings.read().skill, Skill.Kind.SHIELD)
	main._process(DT)
	assert_eq(main.hud._skill.skill, Skill.Kind.SHIELD)
	_key(main, KEY_2)
	assert_eq(main.play.skill, Skill.Kind.SHIELD, "閉じている間の数字キーでは替わらない")


func test_Tab_マウスで選べ_視点は動かず_撃たない() -> void:
	var main: Main = await _game()
	_click(main)
	_key(main, KEY_TAB)
	_run(main, 5)
	var ammo: int = main.play.weapon.ammo
	assert_false(main.play.controls.firing, "開いたら撃つのをやめる")
	var yaw: float = main.play.yaw
	_move_mouse(main, main.hud.select.card(1).get_center() - main.hud.size / 2.0)
	assert_eq(main.play.yaw, yaw)
	assert_eq(main.hud.select.pointed(), Skill.Kind.GRAPPLE as int)
	_click(main)
	_run(main, 5)
	assert_eq(main.play.skill, Skill.Kind.GRAPPLE)
	assert_eq(main.play.weapon.ammo, ammo)
	_key(main, KEY_TAB)
	_click(main)
	assert_false(main.hud.select.visible, "カードの外を押すと閉じる")
	assert_eq(main.play.skill, Skill.Kind.GRAPPLE)
	_key(main, KEY_TAB)
	_key(main, KEY_TAB)
	assert_false(main.hud.select.visible)
	_key(main, KEY_TAB)
	_key(main, KEY_ESCAPE)
	assert_false(main.hud.select.visible, "一時停止で閉じる")


func test_E_で選んだスキルを使い_替えても待ち時間は残る() -> void:
	var main: Main = await _game()
	main.play.skill = Skill.Kind.BOOST
	_key(main, KEY_E)
	_run(main, 2)
	assert_gt(main.play.body.boost_left, 4.0)
	assert_almost_eq(main.play.skill_wait, Boost.INTERVAL, 0.1)
	main._process(DT)
	assert_eq(main.hud._skill.shown.state, Ability.State.ACTIVE)
	_key(main, KEY_TAB)
	_key(main, KEY_3)
	_key(main, KEY_E)
	_run(main, 2)
	assert_eq(main.play.shield_left, 0.0)
	main._process(DT)
	assert_eq(main.hud._skill.shown.state, Ability.State.COOLING)
	assert_eq(main.hud._skill.seconds.text, "14")


func test_E_グラップルは_もう一度押すと外れ_空に撃っても待たない() -> void:
	var main: Main = await _game()
	var play: Play = main.play
	play.skill = Skill.Kind.GRAPPLE
	play.pitch = 1.45
	_key(main, KEY_E)
	assert_eq(play.skill_wait, 0.0, "空")
	play.body = PlayerBody.at(9.0, 0.0, -14.0)
	play.yaw = 0.0
	play.pitch = 0.35
	main._process(DT)
	assert_true(main.hud.aim.in_reach)
	_key(main, KEY_E)
	_run(main, 10)
	assert_true(play.body.grapple.pulling)
	assert_almost_eq(play.skill_wait, Grapple.INTERVAL, 0.3)
	main._process(DT)
	assert_false(main.hud.aim.in_reach, "待っている間は出さない")
	_key(main, KEY_E)
	assert_true(play.body.grapple.flying)
	assert_eq(play.body.hook.size(), 0)


## 低い窓でも、選ぶ画面が窓に収まる。
func test_選ぶ画面は窓に収まる() -> void:
	var select: SkillSelect = SkillSelect.new()
	add_child_autofree(select)
	select.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for window: Vector2 in [Vector2(800, 320), Vector2(1280, 720), Vector2(2560, 1080)]:
		select.size = window
		for i: int in Skill.KEYS.size():
			assert_true(Rect2(Vector2.ZERO, window).encloses(select.card(i)), str(window))


# ---- オンライン ----

func test_参加者のワイヤーと盾と加速が_親にも別の参加者にも見える() -> void:
	var host_net: FakeNetwork = FakeNetwork.new(_rooms)
	var host: HostSession = HostSession.new("親", 0, host_net, SeededRandom.new(1))
	host.open()
	host.tick(DT)
	var plays: Array[Play] = [Play.new(host)]
	var nets: Array[FakeNetwork] = [host_net]
	for i: int in 2:
		var net: FakeNetwork = FakeNetwork.new(_rooms)
		nets.append(net)
		var guest: GuestSession = GuestSession.new("参加者", FakeNetwork.CODE, net)
		plays.append(Play.new(guest))
		guest.open()
		for step: int in 6:
			host.tick(DT)
			guest.wait(DT)
	var clock: Array[float] = [0.0]
	var run: Callable = func(frames: int) -> void:
		for i: int in frames:
			clock[0] += DT
			for play: Play in plays:
				play.tick(DT, clock[0])
	run.call(10)
	var me: Play = plays[1]
	var seen: Callable = func(read: Callable) -> Array:
		return [plays[0], plays[2]].map(func(p: Play) -> Variant: return read.call(p.buffer.latest().find(me.session.my_id)))
	me.body = PlayerBody.at(9.0, 0.0, -14.0)
	me.yaw = 0.0
	me.pitch = 0.35
	me.skill = Skill.Kind.GRAPPLE
	me.use_skill()
	var hook: PackedFloat64Array = me.body.hook
	run.call(8)
	for got: PackedFloat64Array in seen.call(func(p: Snapshot.PlayerView) -> Variant: return p.hook):
		assert_eq(got.size(), 3)
		for axis: int in got.size():
			assert_almost_eq(got[axis], hook[axis], 0.001)
	me.use_skill()
	run.call(8)
	assert_eq(seen.call(func(p: Snapshot.PlayerView) -> Variant: return p.hook.size()), [0, 0], "外したら消える")
	for kind: Skill.Kind in [Skill.Kind.SHIELD, Skill.Kind.BOOST]:
		me.skill_wait = 0.0
		host._world.players[me.session.my_id].skill_ready_at = 0.0
		me.skill = kind
		me.use_skill()
		run.call(8)
		assert_eq(seen.call(func(p: Snapshot.PlayerView) -> Variant: return p.shield > 0.0 if kind == Skill.Kind.SHIELD else p.boost), [true, true])
		assert_almost_eq(me.skill_wait, Skill.interval(kind), 0.3)
	# 親が断ったら、先に始めていた動きもやめる
	me.skill_wait = 0.0
	me.body.boost_left = 0.0
	me.use_skill()
	assert_gt(me.body.boost_left, 0.0)
	run.call(8)
	assert_eq(me.body.boost_left, 0.0)
	assert_gt(me.skill_wait, 10.0)
	for net: FakeNetwork in nets:
		net._links.clear()


func test_壊れた知らせと_届かない所のワイヤーは捨てる() -> void:
	var body: PlayerBody = PlayerBody.at(9.0, 0.0, -14.0)
	body.grapple.start(body, 0.0, 0.35)
	var sent: Dictionary = Wire.skill(Pose.of(body, 0.0, 0.35, 1), Skill.Kind.GRAPPLE)
	assert_eq(Wire.parse_guest(sent).skill, Skill.Kind.GRAPPLE)
	assert_eq(Wire.parse_guest(sent).pose.hook, body.hook)
	for bad: Dictionary in [{"skill": "fly"}, {"skill": 1}, {"ask": -1}, {"ask": "x"}, {"hook": [0.0, 0.0]}, {"hook": "x"}, {"hook": [INF, 0.0, 0.0]}, {"hook": [-31.0, 0.0, 31.0]}]:
		assert_null(Wire.parse_guest(sent.merged(bad, true)), str(bad))


func test_ほかの人の効果は_出ている間だけ描く() -> void:
	var effects: SkillEffects = SkillEffects.new()
	add_child_autofree(effects)
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = 2
	p.alive = true
	p.hook = PackedFloat64Array([5.0, 4.0, 0.0])
	p.shield = Shield.TIME
	p.boost = true
	for i: int in 20:
		effects.show_others([p], 1, DT)
	assert_eq([effects._wires.size(), effects._shields.size(), effects._trails.size()], [1, 1, 1])
	assert_almost_eq(effects._wires[2]._claw.global_position, Vector3(5.0, 4.0, 0.0), Vector3.ONE * 1e-3)
	effects.show_others([p], 2, DT)
	assert_eq(effects._wires.size(), 0, "自分の分は別に描く")
	effects.show_others([p], 1, DT)
	p.alive = false
	effects.show_others([p], 1, DT)
	assert_eq([effects._wires.size(), effects._shields.size(), effects._trails.size()], [0, 0, 0])


func test_他人のスピードの帯は_描くたびに位置が変わらなくてもちらつかず_止まると足元の印だけになる() -> void:
	var trail: SkillEffects.Trail3D = SkillEffects.Trail3D.new()
	add_child_autofree(trail)
	var streaks: Node3D = trail._streaks
	trail.place(Vector3(20.0, 0.0, 0.0), 1.0 / 144.0)
	assert_false(streaks.visible, "出し始めは、まだ動いていない")
	for i: int in 40: # 1秒に144回描き、位置は3回に1度だけ変わる
		@warning_ignore("integer_division")
		trail.place(Vector3(20.0 + i / 3 * 0.1, 0.0, 0.0), 1.0 / 144.0)
		if i >= 3:
			assert_true(streaks.visible)
	for i: int in 30:
		trail.place(trail.position, 1.0 / 144.0)
	assert_false(streaks.visible)
	assert_true(trail.visible)


# ---- 登れない所 ----

## goal の上の端の 10cm 下へ撃ち込み、外れた後に上へブリンクして、乗れたら true。leap なら、途中で跳んで外す。
func _reaches_top(from: Vector3, goal: MapBox, leap: bool, yaw: float) -> bool:
	var body: PlayerBody = PlayerBody.at(from.x, from.y, from.z)
	var far: Vector2 = Vector2(clampf(from.x, goal.x0, goal.x1) - from.x, clampf(from.z, goal.z0, goal.z1) - from.z)
	var input: MoveInput = MoveInput.new()
	input.yaw = yaw
	input.pitch = atan2(goal.y1 - 0.1 - body.eye_height(), far.length())
	input.forward = 1.0
	if not body.grapple.start(body, input.yaw, input.pitch):
		return false
	var blinked: bool = false
	for i: int in 300:
		var near_top: bool = body.y > goal.y1 - 3.0
		input.jump = false
		if body.grapple.pulling:
			input.jump = leap and near_top
		elif not blinked and not body.jump_held and body.vy < 4.0:
			input.jump = true
			blinked = true
		body.step(input, DT)
		if body.on_ground and i > 5:
			return absf(body.y - goal.y1) < 0.05
	return false


## いまのマップで、上面が low から high までの箱それぞれへ、まわりの地面と足場から試す。乗れた数と、試した数。
func _try_tops(low: float, high: float) -> Vector2i:
	var made: Vector2i = Vector2i.ZERO
	var inside: Array[MapBox] = Arena.boxes.slice(4)
	for goal: MapBox in inside:
		if goal.y1 < low - 1e-3 or goal.y1 > high or goal.z0 + goal.z1 > 1e-3: # 180度回すと同じ形
			continue
		for way: Vector2 in [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]:
			for away: float in [0.85, 2.0]:
				var x: float = (goal.x0 + goal.x1) / 2.0 + way.x * ((goal.x1 - goal.x0) / 2.0 + away)
				var z: float = (goal.z0 + goal.z1) / 2.0 + way.y * ((goal.z1 - goal.z0) / 2.0 + away)
				if absf(x) > Arena.HALF - 0.5 or absf(z) > Arena.HALF - 0.5:
					continue
				var floors: Array[float] = [0.0]
				for b: MapBox in Arena.near(x, z):
					if b.under(x, z) and b.y1 < goal.y1 - 2.5 and not floors.has(b.y1):
						floors.append(b.y1)
				for y: float in floors:
					if not BodyPhysics.fits(x, y, z, 0.0):
						continue
					for leap: bool in [false, true]:
						made.y += 1
						made.x += int(_reaches_top(Vector3(x, y, z), goal, leap, atan2(way.x, way.y)))
	return made


func test_グラップルとブリンクを組み合わせても_柱や壁の上には立てない() -> void:
	# レビューで見つかった2例: [マップ, 始まり, 上下の角度]
	for found: Array in [[5, Vector3(-22.125, 0.0, -25.25), 1.353685], [3, Vector3(-23.75, 0.0, -6.5), 1.368138]]:
		Arena.use(found[0])
		var body: PlayerBody = PlayerBody.at(found[1].x, found[1].y, found[1].z)
		var input: MoveInput = MoveInput.new()
		input.pitch = found[2]
		input.forward = 1.0
		assert_true(body.grapple.start(body, 0.0, input.pitch))
		for i: int in 400:
			input.jump = false
			if not body.grapple.pulling and body.blink_wait == 0.0 and body.vy < 4.0 and not body.on_ground:
				input.jump = true
				input.forward = 0.0
			body.step(input, DT)
		assert_true(body.on_ground)
		assert_lt(body.y, Arena.closed_of(found[0]) - 0.5)
	for number: int in Arena.numbers():
		var closed: float = Arena.closed_of(number)
		if closed == INF:
			continue
		Arena.use(number)
		var tried: Vector2i = _try_tops(closed, INF)
		gut.p("マップ%d: %d 通り" % [number, tried.y])
		assert_gt(tried.y, 15)
		assert_eq(tried.x, 0, "マップ%d" % number)
	# 試し方の確かめ。乗せない印を外すと、乗れてしまう
	Arena.use(5)
	for b: MapBox in Arena.boxes:
		b.closed = false
	var open: Vector2i = _try_tops(Arena.closed_of(5), INF)
	for b: MapBox in Arena.boxes:
		b.closed = b.y1 >= Arena.closed_of(5) - 1e-3
	assert_gt(open.x, 0)
	# ふつうの屋上や足場には、今までどおり乗れる
	Arena.use(1)
	assert_gt(_try_tops(4.0, 9.0).x, 0)
	Arena.use(Arena.FIRST)


func test_シールドの答えが届く前に撃ったら_盾は出ない() -> void:
	for shotgun: bool in [false, true]:
		var main: Main = await _game()
		var play: Play = main.play
		play.skill = Skill.Kind.SHIELD
		_key(main, KEY_E)
		if shotgun:
			_click(main, MOUSE_BUTTON_RIGHT)
			_click(main, MOUSE_BUTTON_RIGHT, false)
		else:
			_click(main)
			_run(main, 1)
			_click(main, MOUSE_BUTTON_LEFT, false)
		_run(main, 3)
		assert_lt(play.weapon.ammo, Rules.MAGAZINE)
		assert_false((play.session as SoloSession)._world.is_shielded((play.session as SoloSession)._world.players[play.session.my_id]))
		assert_eq(play.shield_left, 0.0)
		assert_gt(play.skill_wait, 10.0, "使ったことにはなる")
		# 次に使うときは、また出る
		play.skill_wait = 0.0
		(play.session as SoloSession)._world.players[play.session.my_id].skill_ready_at = 0.0
		_key(main, KEY_E)
		_run(main, 3)
		assert_gt(play.shield_left, 2.0)


## 親と参加者が1人ずつの部屋。参加者はシールドを選んでいる。
class Pair extends RefCounted:
	var host_net: FakeNetwork
	var net: FakeNetwork
	var host: HostSession
	var me: Play
	var judged: Fighter
	var _now: float = 0.0

	func _init() -> void:
		var rooms: Dictionary = {}
		host_net = FakeNetwork.new(rooms)
		host = HostSession.new("親", 0, host_net, SeededRandom.new(1))
		host.open()
		host.tick(DT)
		net = FakeNetwork.new(rooms)
		var guest: GuestSession = GuestSession.new("参加者", FakeNetwork.CODE, net)
		me = Play.new(guest)
		guest.open()
		for i: int in 6:
			host.tick(DT)
			guest.wait(DT)
		run(10)
		judged = host._world.players[guest.my_id]
		me.skill = Skill.Kind.SHIELD

	func run(frames: int) -> void:
		for i: int in frames:
			_now += DT
			host.tick(DT)
			me.tick(DT, _now)

	func shoot() -> void:
		me.controls.press_fire()
		run(2)
		me.controls.firing = false

	func close() -> void:
		net._links.clear()
		host_net._links.clear()


## 参加者がシールドを使い、late の側に届くものだけを止める。shots の回数だけ、撃ってから gap コマ待って押し直す。
## 止めていたものが届いた後、盾が終わるまで、参加者の画面の残り時間が、親の判定の残り時間と食い違わないことを確かめる。
func _check_late(late_guest: bool, shots: int, gap: int) -> void:
	var pair: Pair = Pair.new()
	var me: Play = pair.me
	var late: FakeNetwork = pair.net if late_guest else pair.host_net
	var label: String = "%s に届くのが遅れる、%d 回撃つ、%d コマ待つ" % ["参加者" if late_guest else "親", shots, gap]
	late.silent = true
	me.use_skill()
	pair.run(3)
	for i: int in shots:
		pair.shoot()
		pair.run(gap)
		me.use_skill()
		pair.run(3)
	if shots == 0:
		pair.run(gap)
	late.silent = false
	pair.run(8)
	assert_eq(me.weapon.ammo < Rules.MAGAZINE, shots > 0, label)
	assert_gt(me.skill_wait, 5.0, label)
	if shots > 0:
		assert_false(pair.host._world.is_shielded(pair.judged), label)
	else:
		assert_eq(me.shield_left > 0.0, gap < 180 or not late_guest, label)
	var worst: float = 0.0
	for i: int in 200:
		worst = maxf(worst, absf(me.shield_left - pair.host._world.shield_left(pair.judged)))
		pair.run(1)
	assert_lt(worst, 0.1, label)
	pair.close()


func test_シールド_通信がどれだけ遅れても_撃って押し直しても_画面と判定が食い違わない() -> void:
	for late_guest: bool in [true, false]:
		for shots: int in 3:
			for gap: int in [0, 60, 125, 200]: # 200 は、盾が続く時間より長い
				_check_late(late_guest, shots, gap)


func test_シールド_撃った知らせが親に届く前に答えが届いても_画面に出ない() -> void:
	for gap: int in [0, 125]:
		var pair: Pair = Pair.new()
		pair.net.silent = true
		pair.me.use_skill()
		pair.run(3)
		pair.host_net.silent = true # 答えはもう親を出ている。この後の射撃と押し直しは、まだ親に届かない
		pair.shoot()
		pair.run(gap)
		pair.me.use_skill()
		pair.net.silent = false
		for i: int in 30:
			pair.run(1)
			assert_eq(pair.me.shield_left, 0.0, "%d コマ待つ" % gap)
		assert_true(pair.host._world.is_shielded(pair.judged), "親はまだ撃ったことを知らない")
		pair.host_net.silent = false
		pair.run(8)
		assert_eq([pair.me.shield_left, pair.host._world.is_shielded(pair.judged)], [0.0, false])
		pair.close()


func test_シールド_弾を出せなかった射撃の知らせでも消える() -> void:
	var user: Fighter = _duel()[1]
	_world.use_skill(user.id, Pose.of(user, PI / 2.0, 0.0, user.life), Skill.Kind.SHIELD)
	user.weapon.ammo = 0
	assert_false(_world.shoot_from(user.id, Pose.of(user, PI / 2.0, 0.0, user.life), _world.time, false))
	assert_false(_world.is_shielded(user))

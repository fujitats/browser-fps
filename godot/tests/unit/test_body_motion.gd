extends GutTest
## ほかの人・ボット・分身の体の動き(歩き・走り・しゃがみ歩き・ジャンプ・スコープの構え・リロード)と、銃口から出る弾の線。
## どれも見た目だけで、当たり判定は変えない。

const DT: float = 1.0 / 60.0
const ME: int = 1
const FOE: int = 2

var _now: float
var _p: Snapshot.PlayerView
var _avatar: Avatar


func before_each() -> void:
	Arena.use(Arena.FIRST)
	_now = 10.0
	_p = Snapshot.PlayerView.new()
	_p.id = FOE
	_p.alive = true
	_p.life = 1
	_avatar = add_child_autofree(Avatar.new(_p, true))
	_avatar.show_state(_p, _now)


## seconds 秒だけ、向いているほうへ speed(m/秒)で動かす。コマごとに each を呼ぶ。
func _move(seconds: float, speed: float, each: Callable = Callable()) -> void:
	for i: int in roundi(seconds / DT):
		_p = _p.copy()
		_p.x -= sin(_p.yaw) * speed * DT
		_p.z -= cos(_p.yaw) * speed * DT
		if absf(_p.z) > 20.0: # マップの外へ出ないように戻す。飛び移りにならないよう、向きだけを変える
			_p.yaw += PI
			_p.z = clampf(_p.z, -20.0, 20.0)
		_p.reload = maxf(0.0, _p.reload - DT)
		_now += DT
		_avatar.show_state(_p, _now)
		if each.is_valid():
			each.call()


## 動いている間の、左脚の振り(前が正)と、前への出し入れの最大。
func _strides(speed: float) -> Vector2:
	_move(1.0, speed)
	var most: Array[Vector2] = [Vector2.ZERO]
	_move(1.0, speed, func() -> void:
		var swing: Vector2 = Vector2(_avatar._left.rotation.x, _avatar._right.rotation.x) - Vector2.ONE * PI / 2.0 * _p.crouch
		assert_almost_eq(swing.x, -swing.y, 0.01, "左右は逆に振る")
		most[0] = most[0].max(Vector2(absf(swing.x), absf(_avatar._left.position.z))))
	return most[0]


func test_止まる_歩く_走る_しゃがみ歩きで_脚の動きが変わる() -> void:
	assert_eq(_strides(0.0), Vector2.ZERO, "止まっている")
	var walk: Vector2 = _strides(Soundscape.walk_pace())
	assert_almost_eq(walk.x, Gait.SWING_WALK, 0.03)
	assert_almost_eq(_avatar._gait.lean(), 0.0, 0.01, "歩きでは傾けない")
	var sprint: Vector2 = _strides(Rules.SPRINT_SPEED)
	assert_almost_eq(sprint.x, Gait.SWING_RUN, 0.03)
	assert_gt(sprint.x, walk.x * 1.4, "走りは、歩きより大きく振る")
	assert_gt(_avatar._gait.lean(), 0.15, "走ると前に傾く")
	_p.crouch = 1.0
	var sneak: Vector2 = _strides(Rules.CROUCH_SPEED)
	assert_almost_eq(sneak.x, 0.0, 0.01, "しゃがんだ脚は折ったまま")
	assert_almost_eq(sneak.y, Gait.SHUFFLE, 0.02, "前後に出し入れする")
	_p.crouch = 0.0
	_move(1.0, 0.0)
	assert_almost_eq(_avatar._left.rotation.x, 0.0, 0.01, "止まると戻る")
	assert_almost_eq(_avatar._upper.position.y, 0.0, 0.01)


## 足音は、Soundscape と同じように、映した位置から別に数える。
func test_足が着くときに_足音が鳴る() -> void:
	var steps: Soundscape.Steps = Soundscape.Steps.new()
	var heard: Array[int] = [0]
	var last: Array[Snapshot.PlayerView] = [_p]
	var listen: Callable = func(check: bool) -> void:
		var cue: SoundCue = steps.add(Vector2(_p.x - last[0].x, _p.z - last[0].z).length(), DT, _p.crouch)
		last[0] = _p
		if cue == null or not check:
			return
		heard[0] += 1
		var beat: float = _avatar._gait.beat
		assert_almost_eq(beat, roundf(beat), 0.12, "しゃがみ %s" % _p.crouch)
		if _p.crouch == 0.0:
			assert_eq(posmod(roundi(beat), 2) == 1, cue.left, "着く足と、鳴る足が同じ")
	for row: Array in [[Soundscape.walk_pace(), 0.0], [Rules.SPRINT_SPEED, 0.0], [Rules.CROUCH_SPEED, 1.0], [Soundscape.walk_pace(), 0.0]]:
		_p.crouch = row[1]
		heard[0] = 0
		_move(1.5, row[0], listen.bind(false)) # 切り替わった直後は、少しずつ合わせている
		_move(2.0, row[0], listen.bind(true))
		assert_gt(heard[0], 2)


## 後ろや横へ動いても、腰が裏返ったり、体が前に傾いたりしない。
func test_後ろや横へ動く() -> void:
	for turn: float in [PI, PI / 2.0, -PI / 2.0, PI * 0.75]:
		var at: Vector2 = Vector2.ZERO
		_p.x = 0.0
		_p.z = 0.0
		_p.life += 1
		for i: int in 40:
			_p = _p.copy()
			at += Vector2(sin(turn), cos(turn)) * -Soundscape.walk_pace() * DT
			_p.x = at.x
			_p.z = at.y
			_now += DT
			_avatar.show_state(_p, _now)
		assert_lt(absf(_avatar._gait.hips), PI / 2.0 * Gait.HIP_TURN + 0.15, str(turn))
		assert_almost_eq(_avatar._gait.lean(), 0.0, 0.01)


## 跳んで降りるまでを、体の決まりどおりの高さで動かす。コマごとに [高さ, 空中か] を渡す。
func _jump(each: Callable) -> void:
	var vy: float = Rules.JUMP_SPEED
	var y: float = 0.0
	while true:
		vy -= Rules.GRAVITY * DT
		y = maxf(0.0, y + vy * DT)
		_p = _p.copy()
		_p.y = y
		_p.airborne = y > 0.0
		_now += DT
		_avatar.show_state(_p, _now)
		each.call()
		if y == 0.0:
			return


func test_ジャンプは_沈んで踏み切り_脚を引き寄せ_沈んで着地する() -> void:
	var push: Array[float] = [0.0]
	var tuck: Array[float] = [0.0]
	_jump(func() -> void:
		if _p.y < 0.6 and _avatar._leap._rise > 0.0:
			push[0] = maxf(push[0], _avatar._leap.squat)
		tuck[0] = maxf(tuck[0], _avatar._left.position.y))
	assert_gt(push[0], Leap.PUSH * 0.5, "踏み切り")
	assert_gt(tuck[0], 0.12, "空中で脚を上げる")
	var sink: Array[float] = [0.0]
	_move(0.2, 0.0, func() -> void: sink[0] = maxf(sink[0], _avatar._leap.squat))
	assert_gt(sink[0], Leap.SINK * 0.4, "着地")
	_move(1.0, 0.0)
	assert_almost_eq(_avatar._leap.squat, 0.0, 0.005)
	assert_almost_eq(_avatar._left.position.y, 0.0, 0.01, "元の姿勢に戻る")


func test_覗くと銃を顔の前に構え_やめると戻る() -> void:
	for crouch: float in [0.0, 1.0]:
		_p.crouch = crouch
		_move(0.5, 0.0)
		var rest: Vector3 = _avatar._gun.position
		_p.scoping = true
		_move(0.3, Rules.CROUCH_SPEED)
		assert_lt(_avatar._gun.position.x, rest.x - 0.14)
		assert_gt(_avatar._gun.position.y, rest.y + 0.13)
		assert_almost_eq(_avatar._grip.transform.basis.z.angle_to(_avatar._gun.transform.basis.z), 0.0, 0.01, "銃は見ているほうを向いたまま")
		_p.scoping = false
		_move(0.5, 0.0)
		assert_almost_eq(_avatar._gun.position.distance_to(rest), 0.0, 0.01)


## 覗いたまま撃った後のリロードでは、下ろすほうを優先し、終わったら構えに戻る。
func test_リロードは_残りの秒に合わせて終わる() -> void:
	_p.scoping = true
	_move(0.4, 0.0)
	_p.reload = Rules.RELOAD_TIME
	_move(0.5, 0.0)
	assert_gt(_avatar._hold.lowered, 0.9)
	assert_lt(_avatar._hold.aim, 0.05)
	assert_true(_avatar._hand.visible and _avatar._magazine.visible)
	_move(Rules.RELOAD_TIME - 0.5, 0.0)
	assert_lt(_avatar._hold.lowered, 0.05, "リロードが終わるときに、動きも終わっている")
	assert_false(_avatar._hand.visible)
	_move(0.3, 0.0)
	assert_gt(_avatar._hold.aim, 0.95)


## 動きを全部重ねても、頭の箱は当たり判定の頭から大きくずれない。
func test_頭は_当たり判定から離れない() -> void:
	_p.pitch = 0.5
	var far: Array[float] = [0.0]
	var check: Callable = func() -> void:
		far[0] = maxf(far[0], (_avatar.transform.affine_inverse() * _avatar._head.global_position).distance_to(Vector3(0.0, Rules.EYE - Rules.CROUCH_DROP * _p.crouch, 0.0)))
	for scoping: bool in [false, true]:
		_p.scoping = scoping
		for speed: float in [Soundscape.walk_pace(), Rules.SPRINT_SPEED]:
			_move(0.6, speed, check)
			_jump(check)
			_p.reload = Rules.RELOAD_TIME
			_move(0.4, speed, check)
	assert_between(far[0], 0.02, 0.11)


## 復活などで離れた所に出たときは、前の動きを引き継がない。
func test_飛び移ったら_動きをつながない() -> void:
	_move(1.0, Rules.SPRINT_SPEED)
	_p = _p.copy()
	_p.x += 10.0
	_now += DT
	_avatar.show_state(_p, _now)
	assert_eq([_avatar._left.rotation.x, _avatar._legs.rotation.y, _avatar._upper.position.y], [0.0, 0.0, 0.0])


func _shot(by: int, more: int = 0) -> GameEvent:
	var shot: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	shot.by = by
	shot.from = PackedFloat64Array([0.0, Rules.EYE, 0.0])
	shot.to = PackedFloat64Array([1.0, 1.0, -12.0])
	shot.bullets = 1 if more == 0 else 12
	shot.shotgun = more > 0
	for i: int in more:
		shot.more.append(PackedFloat64Array([1.0 + i * 0.1, 1.5, -12.0]))
	return shot


## どのスキンの銃でも、散弾でも、体の銃口から着弾点まで引く。着弾点は変えない。
func test_ほかの人の弾の線は_銃口から出る() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	for skin: int in Skins.KEYS.size():
		_p = _p.copy()
		_p.id = FOE + skin
		_p.skin = skin
		_p.yaw = 0.4
		_p.scoping = skin % 2 == 1
		for i: int in 20: # 歩いている途中で撃つ
			_p = _p.copy()
			_p.z -= Soundscape.walk_pace() * DT
			_now += DT
			arena.show_players([_p], ME, false, _now)
		var avatar: Avatar = arena._avatars[_p.id]
		var front: Vector3 = avatar._gun.global_transform * Vector3(0.0, 0.0, avatar._gun.get_aabb().position.z)
		for more: int in [0, 8]:
			var shot: GameEvent = _shot(_p.id, more)
			arena.add_tracer(shot, false)
			arena.show_shots()
			var points: PackedVector3Array = arena._tracers[-1].node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			assert_lt(points[0].distance_to(front), 0.06, "%s の銃の先" % SkinArt.name_of(skin))
			assert_gt(points[0].distance_to(avatar._head.global_position), 0.4, "顔からは離れている")
			for i: int in more + 1:
				assert_true(points[i * 2].is_equal_approx(points[0]), "散弾も同じ銃口から")
			assert_true(points[1].is_equal_approx(Vector3(1.0, 1.0, -12.0)), "着弾点は変えない")
			assert_true(avatar._flash.visible, "銃口が光る")
		_p = _p.copy()
		_now += 0.1
		arena.show_players([_p], ME, false, _now)
		assert_false(avatar._flash.visible, "光はすぐ消える")
	arena.add_tracer(_shot(99), false)
	arena.show_shots()
	var points: PackedVector3Array = arena._tracers[-1].node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_true(points[0].is_equal_approx(Vector3(0.0, Rules.EYE, 0.0)), "体が映っていない人の弾は、撃った目の位置から")
	arena.clear()


## 射撃は描画の合間に届き、体はその後の描画で動く。初めて映るときから、線と光が同じ銃口にあること。描画の間隔が長くても、光が一度は映ること。
func test_横へ動きながら撃っても_線と光が同じ所から出る() -> void:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false)
	main._joining = SoloSession.new("自分", 1, SeededRandom.new(1))
	main._on_entered()
	main.play.tick(DT, Main._now())
	var arena: ArenaView = main.arena
	var me: int = main.play.session.my_id
	var foe: Snapshot.PlayerView = null
	for p: Snapshot.PlayerView in main.play.buffer.latest().players:
		if p.id != me:
			foe = p.copy()
	for gap: float in [1.0 / 60.0, 1.0 / 30.0, 0.07, 0.2]:
		for i: int in 3:
			if i == 2:
				main._on_event(_shot(foe.id))
			foe = foe.copy()
			foe.x += cos(foe.yaw) * Soundscape.walk_pace() * gap # 右へ横歩き
			foe.z -= sin(foe.yaw) * Soundscape.walk_pace() * gap
			_now += gap
			arena.show_players([foe], me, false, _now)
			arena.show_play(main.play, gap)
		var flash: MeshInstance3D = arena._avatars[foe.id]._flash
		assert_eq(arena._tracers.size(), 1, "間隔 %.3f 秒" % gap)
		assert_true(flash.visible, "間隔 %.3f 秒でも光が映る" % gap)
		if arena._tracers.size() == 1:
			var line: MeshInstance3D = arena._tracers[0].node
			var points: PackedVector3Array = line.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			assert_lt(points[0].distance_to(flash.global_position), 0.001, "間隔 %.3f 秒" % gap)
			assert_true(points[1].is_equal_approx(Vector3(1.0, 1.0, -12.0)), "着弾点は変えない")
		for i: int in 8:
			_now += DT
			arena.show_players([foe], me, false, _now)
			arena.show_play(main.play, DT)
		assert_false(flash.visible, "光は消える")
		assert_eq(arena._tracers.size(), 0, "線も消える")
	main.leave()


# ---- 届け方 ----

func test_空中_覗き_リロードが_参加者から全員に届く() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var guest: Fighter = world.add("客")
	var body: PlayerBody = PlayerBody.at(guest.x, 1.0, guest.z)
	body.on_ground = false
	var pose: Pose = Pose.of(body, 0.0, 0.0, guest.life)
	pose.scoping = true
	world.move(guest.id, Wire.parse_guest(Wire.with_pose("state", pose)).pose)
	world.fire(guest, 0.0, 0.0, 0.0, false, true)
	world.reload(guest.id, guest.life)
	var row: Dictionary = Wire.from_snapshot(world.snapshot())
	var seen: Snapshot.PlayerView = Wire.to_snapshot(row).find(guest.id)
	assert_eq([seen.airborne, seen.scoping], [true, true])
	assert_almost_eq(seen.reload, Rules.RELOAD_TIME, 1e-6, "ショットガンの後のリロードも同じ長さ")
	for bad: Dictionary in [{"airborne": 1}, {"scoping": "x"}, {"reload": -1.0}, {"reload": INF}]:
		var broken: Dictionary = row.duplicate(true)
		(broken.players[0] as Dictionary).merge(bad, true)
		assert_null(Wire.to_snapshot(broken), str(bad))
		if not bad.has("reload"):
			assert_null(Wire.parse_guest(Wire.with_pose("state", pose).merged(bad, true)), str(bad))


## 知らせを大きくしないよう、いつもの状態では欄を付けない。
func test_立っているだけなら_欄を増やさない() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var p: Fighter = world.add("客")
	var row: Dictionary = Wire.from_snapshot(world.snapshot()).players[0]
	var sent: Dictionary = Wire.with_pose("state", Pose.of(p, 0.0, 0.0, 1))
	for key: String in ["airborne", "scoping", "reload"]:
		assert_false(row.has(key) or sent.has(key), key)


func test_リロードの残りは_届く間もなめらかに減る() -> void:
	var buffer: SnapshotBuffer = SnapshotBuffer.new()
	for row: Array in [[1.0, 0.0], [1.1, 1.4], [1.2, 1.3], [1.3, 0.0]]:
		var s: Snapshot = Snapshot.new()
		s.time = row[0]
		var p: Snapshot.PlayerView = _p.copy()
		p.reload = row[1]
		s.players.append(p)
		buffer.push(s, row[0])
	for row: Array in [[1.05, 0.0], [1.15, 1.35], [1.25, 1.25]]:
		assert_almost_eq(buffer.sample(row[0] + SnapshotBuffer.INTERP_DELAY)[0].reload, row[1], 1e-6, str(row[0]))


## ボットは、まとめ撃ちを構えている間だけ覗いて見える。
func test_ボットが構える間も_覗いて見える() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(3))
	world.bot_level = BotStrength.Level.STRONG
	world.set_bot_count(4)
	var aimed: int = 0
	for i: int in 60 * 60:
		world.update(DT)
		for p: Fighter in world.players.values():
			if p.alive and p.scoping:
				aimed += 1
				assert_gt(p.brain._aim_left, 0.0)
		if aimed > 30:
			break
	assert_gt(aimed, 0)

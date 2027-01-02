extends GutTest
## 入れ替えのスキル: 相手の選び方、場所の入れ替わり、古い位置の知らせ、ほかの人からの見え方。

const DT: float = 1.0 / 60.0
const SIGHT: Vector2 = Vector2(1.36, 0.77)

var _rooms: Dictionary = {}


func before_each() -> void:
	Arena.use(Arena.FIRST)


func after_each() -> void:
	for network: FakeNetwork in _rooms.values():
		network._links.clear()
	_rooms.clear()


func _view(id: int, x: float, z: float, owner: int = 1) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.owner = owner
	p.alive = true
	p.life = 1
	p.x = x
	p.z = z
	return p


## world に、user の分身を1体置く。
static func _clone(world: GameWorld, user: Fighter, x: float, z: float) -> Fighter:
	var at: Body = Body.new()
	at.x = x
	at.z = z
	world._add_clone(user, at)
	return world.clones_of(user.id)[-1]


func _place(body: Body) -> Vector3:
	return Vector3(body.x, body.y, body.z)


func test_画面の中の自分の分身のうち_視線にいちばん近いものを選ぶ() -> void:
	var body: PlayerBody = PlayerBody.at(0.0, 0.0, 0.0)
	var near: Snapshot.PlayerView = _view(2, 2.0, -5.0)
	var far: Snapshot.PlayerView = _view(3, 3.0, -30.0)
	var back: Snapshot.PlayerView = _view(4, 0.0, 5.0)
	var foe: Snapshot.PlayerView = _view(5, 0.0, -10.0, 9)
	var all: Array[Snapshot.PlayerView] = [near, far, back, foe]
	assert_eq(Swap.aim(body, 0.0, 0.0, SIGHT, all, 1), far, "距離ではなく、向きの近さで選ぶ")
	assert_eq(Swap.aim(body, -0.4, 0.0, SIGHT, all, 1), near)
	assert_eq(Swap.aim(body, PI, 0.0, SIGHT, all, 1), back)
	assert_null(Swap.aim(body, PI / 2.0, 0.0, SIGHT, [near, far], 1), "画面の外")
	assert_null(Swap.aim(body, 0.0, 1.4, SIGHT, all, 1), "真上を見ている")
	far.alive = false
	assert_eq(Swap.aim(body, 0.0, 0.0, SIGHT, all, 1), near)
	assert_null(Swap.aim(body, 0.0, 0.0, SIGHT, [foe], 1), "ほかの人の分身")


func test_場所だけが入れ替わり_古い位置では戻らず_古い弾は前の場所から飛ぶ() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("人")
	var foe: Fighter = world.add("相手")
	me.x = -3.0
	me.z = -18.0
	foe.x = 3.0
	foe.z = -18.0
	var clone: Fighter = _clone(world, me, 9.0, -14.0)
	clone.hp = 40
	world.update(DT)
	me.x = -3.0
	me.z = -18.0
	var mine: Vector3 = _place(me)
	var its: Vector3 = _place(clone)
	var old: Pose = Pose.of(me, -PI / 2.0, -0.1, me.life)
	var answer: GameEvent = world.use_skill(me.id, old, Skill.Kind.SWAP, clone.id)
	assert_true(answer.accepted)
	assert_almost_eq(answer.wait, Swap.INTERVAL, 1e-6)
	assert_eq([_place(me), _place(clone)], [its, mine])
	assert_eq([me.hp, clone.hp, me.yaw], [Rules.MAX_HP, 40, old.yaw])
	world.move(me.id, old)
	assert_eq(_place(me), its, "入れ替わる前に送られた位置")
	world.shoot_from(me.id, old, world.time, true)
	assert_lt(foe.hp, Rules.MAX_HP, "前の場所から撃った弾は当たる")
	assert_eq(_place(me), its)
	var fresh: Pose = Pose.of(me, 0.0, 0.0, me.life)
	fresh.x += 0.5
	world.move(me.id, fresh)
	assert_almost_eq(me.x, its.x + 0.5, 1e-6)
	assert_eq(world._pose_at(clone, world.time).warp, 0, "前のようすを見て撃った弾は、飛ぶ前の場所で判定する")


func test_自分の分身でなければ断り_待たせない() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("人")
	var foe: Fighter = world.add("相手")
	var other: Fighter = _clone(world, foe, 9.0, -14.0)
	for target: int in [0, foe.id, me.id, other.id, 99]:
		var answer: GameEvent = world.use_skill(me.id, Pose.of(me, 0.0, 0.0, me.life), Skill.Kind.SWAP, target)
		assert_false(answer.accepted)
		assert_eq([answer.wait, me.skill_ready_at, me.warp], [0.0, 0.0, 0])


func test_入れ替わった分身は_知らない高い所からでも動き続ける() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("人")
	var foe: Fighter = world.add("相手")
	foe.z = 25.0
	me.x = 9.0
	me.z = -14.0
	me.y = 6.0 # 空中
	var clone: Fighter = _clone(world, me, 0.0, 0.0)
	world.use_skill(me.id, Pose.of(me, 0.0, 0.0, me.life), Skill.Kind.SWAP, clone.id)
	var start: Vector3 = _place(clone)
	var farthest: float = 0.0
	for i: int in 600:
		world.update(DT)
		clone.hp = Rules.MAX_HP
		assert_true(BodyPhysics.fits(clone.x, clone.y, clone.z, clone.crouch))
		farthest = maxf(farthest, Vector2(clone.x - start.x, clone.z - start.z).length())
	assert_lt(clone.y, 6.0)
	assert_gt(farthest, 3.0)


func test_映す場所は_間をつながずに飛ぶ() -> void:
	var buffer: SnapshotBuffer = SnapshotBuffer.new()
	for i: int in 2:
		var s: Snapshot = Snapshot.new()
		s.time = i * 0.05
		var p: Snapshot.PlayerView = _view(2, i * 10.0, 0.0)
		p.warp = i
		s.players.append(p)
		buffer.push(s, s.time)
	assert_eq(buffer.sample(0.14)[0].x, 0.0)
	assert_eq(buffer.sample(0.16)[0].x, 10.0)


## 参加者が使い、本人・親・別の参加者の画面で、同じ場所に移る。
func test_オンラインで入れ替わり_元の場所へ戻らず_みんなに見える() -> void:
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
	me.skill = Skill.Kind.SWAP
	assert_false(me.has_clone())
	me.use_skill()
	run.call(8)
	assert_eq([me.skill_wait, me.body.warp], [0.0, 0], "分身がいなければ、使ったことにならない")
	me.body = PlayerBody.at(9.0, 0.0, -14.0)
	run.call(8)
	var world: GameWorld = host._world
	var clone: Fighter = _clone(world, world.players[me.session.my_id], 3.0, -18.0)
	run.call(12)
	me.yaw = atan2(me.body.x - clone.x, me.body.z - clone.z)
	me.pitch = 0.0
	assert_eq(me.swap_target().id, clone.id)
	var yaw: float = me.yaw
	me.use_skill()
	run.call(1)
	var hidden: bool = false
	for i: int in 30:
		run.call(1)
		hidden = hidden or not me.drawn(me.buffer.sample(clock[0])).any(func(p: Snapshot.PlayerView) -> bool: return p.id == clone.id)
	assert_true(hidden, "飛んだ直後は、自分と重なる分身を描かない")
	assert_true(me.drawn(me.buffer.sample(clock[0])).any(func(p: Snapshot.PlayerView) -> bool: return p.id == clone.id))
	assert_eq([me.body.warp, me.yaw], [1, yaw])
	assert_lt(Vector2(me.body.x - 3.0, me.body.z + 18.0).length(), 3.0)
	assert_almost_eq(me.skill_wait, Swap.INTERVAL, 0.6)
	for play: Play in [plays[0], plays[2]]:
		var seen: Snapshot.PlayerView = play.buffer.latest().find(me.session.my_id)
		assert_almost_eq(Vector3(seen.x, seen.y, seen.z), _place(me.body), Vector3.ONE * 0.05)
		assert_eq([seen.warp, play.buffer.latest().find(clone.id).warp], [1, 1])
	for net: FakeNetwork in nets:
		net._links.clear()


## 答えが遅れている間に、別の分身を狙ってもう一度使っても、動いていない分身が消えない。
func test_答えを待つ間に別の分身を選んでも_どの分身も消えない() -> void:
	var host_net: FakeNetwork = FakeNetwork.new(_rooms)
	var host: HostSession = HostSession.new("親", 0, host_net, SeededRandom.new(1))
	host.open()
	host.tick(DT)
	var net: FakeNetwork = FakeNetwork.new(_rooms)
	var guest: GuestSession = GuestSession.new("参加者", FakeNetwork.CODE, net)
	var me: Play = Play.new(guest)
	guest.open()
	for i: int in 6:
		host.tick(DT)
		guest.wait(DT)
	var clock: Array[float] = [0.0]
	var run: Callable = func(frames: int) -> void:
		for i: int in frames:
			clock[0] += DT
			host.tick(DT)
			me.tick(DT, clock[0])
	run.call(10)
	me.body = PlayerBody.at(9.0, 0.0, -14.0)
	run.call(8)
	var user: Fighter = host._world.players[guest.my_id]
	var first: Fighter = _clone(host._world, user, 3.0, -18.0)
	var second: Fighter = _clone(host._world, user, 20.0, -5.0)
	run.call(12)
	me.skill = Skill.Kind.SWAP
	var look: Callable = func(at: Fighter) -> void: me.yaw = atan2(me.body.x - at.x, me.body.z - at.z)
	look.call(first)
	assert_eq(me.swap_target().id, first.id)
	net.silent = true # 答えだけが遅れる
	me.use_skill()
	run.call(4)
	look.call(second)
	me.use_skill()
	run.call(4)
	net.silent = false
	run.call(30)
	assert_eq([me.body.warp, first.warp, second.warp], [1, 1, 0])
	var shown: Array = me.drawn(me.buffer.sample(clock[0])).map(func(p: Snapshot.PlayerView) -> int: return p.id)
	assert_has(shown, first.id)
	assert_has(shown, second.id)
	# 使う側が2回送っても、答えにある分身だけを待つ
	me._swapped = 0
	var late: GameEvent = GameEvent.new(GameEvent.Kind.SKILL)
	late.skill = Skill.Kind.SWAP
	late.wait = 5.0
	me._on_event(late)
	assert_has(me.drawn(me.buffer.sample(clock[0])).map(func(p: Snapshot.PlayerView) -> int: return p.id), second.id)
	net._links.clear()
	host_net._links.clear()


func test_壊れた知らせは捨てる() -> void:
	var body: PlayerBody = PlayerBody.at(9.0, 0.0, -14.0)
	body.warp = 2
	var sent: Dictionary = Wire.skill(Pose.of(body, 0.0, 0.0, 1), Skill.Kind.SWAP, 7)
	assert_eq([Wire.parse_guest(sent).target, Wire.parse_guest(sent).pose.warp], [7, 2])
	for bad: Dictionary in [{"target": "x"}, {"target": -1}, {"target": null}, {"warp": -1}, {"warp": 0.5}]:
		assert_null(Wire.parse_guest(sent.merged(bad, true)), str(bad))
	var e: GameEvent = GameEvent.new(GameEvent.Kind.SKILL)
	e.only = 1
	e.skill = Skill.Kind.SWAP
	e.accepted = true
	assert_null(Wire.to_event(Wire.from_event(e)), "飛ぶ先がない")
	e.to = PackedFloat64Array([1.0, 2.0, 3.0])
	e.target = 7
	e.warp = 2
	var got: GameEvent = Wire.to_event(Wire.from_event(e))
	assert_eq([got.to, got.target, got.warp], [e.to, 7, 2])
	assert_null(Wire.to_event(Wire.from_event(e).merged({"warp": -1}, true)))


func test_ほかの人の画面では_飛んだときだけ_光と音が出る() -> void:
	var effects: SkillEffects = SkillEffects.new()
	add_child_autofree(effects)
	var puffs: Callable = func() -> int: return effects.get_children().filter(func(n: Node) -> bool: return n is SkillEffects.Puff).size()
	var p: Snapshot.PlayerView = _view(2, 3.0, 0.0, 0)
	p.warp = 1
	effects.show_others([p], 1, DT)
	assert_eq(puffs.call(), 0, "初めて映ったとき")
	p.warp = 2
	effects.show_others([p], 1, DT)
	effects.show_others([p], 1, DT)
	assert_eq(puffs.call(), 1)
	p.life = 2
	p.warp = 0
	effects.show_others([p], 1, DT)
	assert_eq(puffs.call(), 1, "復活では出ない")

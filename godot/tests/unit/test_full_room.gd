extends GutTest
## 満員の部屋(人4人とボット3体)が、オンラインでも同じように動き、通信が上限に収まるか。

const DT: float = 1.0 / 60.0
## PeerJS が1つの知らせで送れる大きさ(バイト)。超えると接続が切れる
const MESSAGE_LIMIT: int = 16300
const LONG_NAME: String = "ながいなまえのプレイヤー"


func test_人とボットの数() -> void:
	assert_eq(Rules.MAX_HUMANS, 4, "部屋に入れる人")
	assert_eq(Rules.ROOM_BOTS, 3, "部屋のボット")
	var solo: Play = Play.new(SoloSession.new("自分", Rules.SOLO_BOTS, SeededRandom.new(1)))
	solo.tick(DT, 0.0)
	assert_eq(solo.buffer.latest().players.size(), 1 + 3, "1人用は、自分とボット3体")


func test_満員でも_全員の画面に全員が違う色で違う場所に出て_動きが届く() -> void:
	var rooms: Dictionary = {}
	var networks: Array[FakeNetwork] = []
	var plays: Array[Play] = []
	for i: int in Rules.MAX_HUMANS:
		var network: FakeNetwork = FakeNetwork.new(rooms)
		networks.append(network)
		var session: Session = HostSession.new("親", Rules.ROOM_BOTS, network, SeededRandom.new(1)) if i == 0 \
				else GuestSession.new("参加者%d" % i, FakeNetwork.CODE, network)
		session.open()
		if i == 0:
			session.wait(DT)
		plays.append(Play.new(session))
	var time: float = 0.0
	for frame: int in 60:
		time += DT
		for play: Play in plays:
			if play.session.my_id != 0:
				play.controls.forward = frame > 20
				play.tick(DT, time)
			else:
				play.session.wait(DT)
	var total: int = Rules.MAX_HUMANS + Rules.ROOM_BOTS
	for play: Play in plays:
		var people: Array = play.buffer.latest().players.filter(func(p: Snapshot.PlayerView) -> bool: return p.owner == 0)
		assert_eq(people.size(), total)
		var colors: Dictionary = {}
		for p: Snapshot.PlayerView in people:
			colors[p.color] = true
		assert_eq(colors.size(), total, "全員が違う色")
	for play: Play in plays: # 自分の体と、ほかの人の画面に届いた場所が合う
		if not play.alive:
			continue
		for other: Play in plays:
			var shown: Snapshot.PlayerView = other.buffer.latest().find(play.session.my_id)
			assert_lt(Vector2(shown.x - play.body.x, shown.z - play.body.z).length(), 0.8)
	for network: FakeNetwork in networks:
		network._links.clear()


## 全員に分身が上限までいて、全員が同時に撃って倒し合った、いちばん大きい知らせ。
func test_満員で撃ち合っても_1つの知らせが上限に収まる() -> void:
	var copies: int = 1 + Clone.LIMIT
	var events: Array[GameEvent] = _storm(copies)
	var fallen: Dictionary[int, bool] = {}
	for e: GameEvent in events:
		fallen[e.target] = true
		assert_ne(e.by, e.target)
	assert_eq(fallen.size(), (Rules.MAX_HUMANS + Rules.ROOM_BOTS) * copies, "同じ相手に偏ると、小さく詰まってしまう")
	var message: Dictionary = Wire.state_of_match(_crowd(copies), events)
	gut.p("いちばん大きい知らせは、詰めて %d バイト(詰めないと %d バイト)" % [_bytes(Wire.pack(message)), _bytes(message)])
	assert_eq((message.snapshot.corpses as Array).size(), Corpses.LIMIT)
	assert_gt(_bytes(message), MESSAGE_LIMIT, "詰めないと、上限を超える")
	assert_lt(_bytes(Wire.pack(message)), roundi(MESSAGE_LIMIT / 2.0))
	assert_lt(_bytes(Wire.pack(Wire.welcome(1, _crowd(copies)))), roundi(MESSAGE_LIMIT / 2.0))


func test_詰めた知らせは_開くと元と同じ() -> void:
	var snapshot: Snapshot = _crowd(2)
	var events: Array[GameEvent] = _storm(2)
	var raw: Dictionary = JSON.parse_string(JSON.stringify(Wire.pack(Wire.state_of_match(snapshot, events))))
	assert_eq(raw.type, "snapshot")
	assert_true((raw.events as Array).any(func(e: Dictionary) -> bool: return e.type == "kill"), "撃破が載っていると、混んでいても捨てないための印")
	var opened: Dictionary = Wire.unpack(raw)
	var read: Snapshot = Wire.to_snapshot(opened.snapshot)
	assert_eq(read.time, snapshot.time, "時刻は丸めない")
	assert_eq(read.players.size(), snapshot.players.size())
	for i: int in read.players.size():
		var a: Snapshot.PlayerView = read.players[i]
		var b: Snapshot.PlayerView = snapshot.players[i]
		assert_eq([a.id, a.name, a.color, a.owner, a.hp, a.life], [b.id, b.name, b.color, b.owner, b.hp, b.life])
		for pair: Array in [[a.x, b.x], [a.y, b.y], [a.z, b.z], [a.yaw, b.yaw], [a.pitch, b.pitch]]:
			assert_almost_eq(pair[0] as float, pair[1] as float, 0.0001)
	assert_eq((opened.events as Array).size(), events.size())
	assert_not_null(Wire.to_event(opened.events[0]))
	assert_eq(Wire.pack(Wire.state_of_match(snapshot, [])).events, [], "撃破がなければ、混んでいるときに捨ててよい")


func test_開けない知らせは_空にして捨てる() -> void:
	var plain: Dictionary = {"type": "bye"}
	assert_eq(Wire.unpack(plain), plain, "詰めていないものはそのまま")
	var bomb: PackedByteArray = PackedByteArray()
	bomb.resize(Wire.UNPACKED_MAX * 2)
	bomb.fill(32)
	for z: Variant in [3.0, null, "", Marshalls.raw_to_base64("[1]".to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))]:
		assert_eq(Wire.unpack({"type": "snapshot", "z": z}), {})
	assert_eq(Wire.unpack({"type": "snapshot", "z": Marshalls.raw_to_base64(bomb.compress(FileAccess.COMPRESSION_DEFLATE))}), {}, "開くと大きすぎるもの")
	assert_engine_error("Method/function failed")


func _bytes(message: Dictionary) -> int:
	return JSON.stringify(message).to_utf8_buffer().size()


## 満員の人数の copies 倍が、ばらばらの場所にいる試合のようす。2つ目からは分身。倒された人の体も残っている。
func _crowd(copies: int) -> Snapshot:
	var random: SeededRandom = SeededRandom.new(8)
	var world: GameWorld = GameWorld.new(random)
	var people: int = Rules.MAX_HUMANS + Rules.ROOM_BOTS
	for i: int in people * copies:
		var p: Fighter = world.add(LONG_NAME)
		p.owner = 0 if i < people else i % people + 1
		p.x = (random.next() - 0.5) * 60.0
		p.y = random.next() * 7.0
		p.z = (random.next() - 0.5) * 60.0
		p.yaw = random.next() * 6.0 - 3.0
		p.pitch = random.next() - 0.5
		p.guard_until = 3.0
		p.kills = i
		p.clone_kills = i
		p.total_clone_kills = i
		p.bounties = i
		p.total_bounties = i
		p.skin = 1 + i % (Skins.KEYS.size() - 1)
		world.corpses.leave(p, true) # 残る体は上限まで
	world.time = 1234.5678901234
	return world.snapshot()


## 全員が同時に撃って当て、倒した出来事。相手は1人ずつ違う。
func _storm(copies: int) -> Array[GameEvent]:
	var random: SeededRandom = SeededRandom.new(9)
	var events: Array[GameEvent] = []
	var people: int = (Rules.MAX_HUMANS + Rules.ROOM_BOTS) * copies
	for i: int in people:
		for kind: GameEvent.Kind in [GameEvent.Kind.SHOT, GameEvent.Kind.HIT, GameEvent.Kind.KILL]:
			var e: GameEvent = GameEvent.new(kind)
			e.by = i + 1
			e.target = (i + 1) % people + 1
			e.by_name = LONG_NAME
			e.target_name = LONG_NAME
			e.from = PackedFloat64Array([random.next() * 30.0, random.next() * 7.0, random.next() * 30.0])
			e.to = PackedFloat64Array([random.next() * 30.0, random.next() * 7.0, random.next() * 30.0])
			if kind == GameEvent.Kind.SHOT: # 全員が、最も広がったところで撃つ。弾は本物と同じ散り方で飛ばす
				var yaw: float = random.next() * TAU
				var pitch: float = (random.next() - 0.5) * 0.4
				for n: int in Rules.PELLETS_MAX:
					var dir: PackedFloat64Array = Spread.scatter(yaw, pitch, Rules.SPREAD_MAX * Rules.SPREAD_AIR, random)
					var far: float = BodyPhysics.ray_map(e.from, dir)
					var at: PackedFloat64Array = PackedFloat64Array([e.from[0] + dir[0] * far, e.from[1] + dir[1] * far, e.from[2] + dir[2] * far])
					if n == 0:
						e.to = at
					else:
						e.more.append(at)
			elif kind == GameEvent.Kind.HIT:
				e.hits = Rules.PELLETS_MAX
			events.append(e)
	return events

extends GutTest
## 部屋を作る・入る・同期・退出を、通信を偽物に差し替えて確かめる。本物の接続(ブラウザ)は使わない。

const DT: float = 1.0 / 60.0
## 本人の番号しかない、試合のようす
const ONLY_ID: Dictionary = {"time": 99, "players": [{"id": 2}]}

var _rooms: Dictionary
var _time: float
## 分身を残すか。ふだんは、2人だけの場面を作れるように消す
var _keep_clones: bool


## 部屋にいる1人。試合への参加と、その画面。
class Seat extends RefCounted:
	var network: FakeNetwork
	var session: Session
	var play: Play = null
	var failure: String = ""
	var reason: String = ""
	var status: String = ""
	var events: Array[GameEvent] = []

	func _init(p_session: Session, p_network: FakeNetwork) -> void:
		session = p_session
		network = p_network
		session.entered.connect(_enter)
		session.failed.connect(_note.bind("failure"))
		session.ended.connect(_note.bind("reason"))
		session.status_changed.connect(_note.bind("status"))
		session.event_happened.connect(events.append)
		session.open()

	func _note(text: String, where: StringName) -> void:
		set(where, text)

	func _enter() -> void:
		play = Play.new(session)

	func step(time: float) -> void:
		if play != null:
			play.tick(DT, time)
		else:
			session.wait(DT)

	func kinds(kind: GameEvent.Kind) -> Array[GameEvent]:
		return events.filter(func(e: GameEvent) -> bool: return e.kind == kind)


func after_each() -> void:
	_forget_rooms()
	Arena.use(Arena.FIRST)


func _forget_rooms() -> void:
	for network: FakeNetwork in _rooms.values():
		network._links.clear() # 互いに持ち合っているので、放すと消える
	_rooms.clear()


func before_each() -> void:
	_forget_rooms()
	_rooms = {}
	_time = 0.0
	_keep_clones = false


func _host(bots: int = 0) -> Seat:
	var network: FakeNetwork = FakeNetwork.new(_rooms)
	return Seat.new(HostSession.new("親", bots, network, SeededRandom.new(1)), network)


func _guest(name: String = "参加者", code: String = FakeNetwork.CODE) -> Seat:
	var network: FakeNetwork = FakeNetwork.new(_rooms)
	return Seat.new(GuestSession.new(name, code, network), network)


func _run(seats: Array[Seat], frames: int) -> void:
	for i: int in frames:
		_time += DT
		for seat: Seat in seats:
			seat.step(_time)
			if not _keep_clones and seat.session is SoloSession:
				_drop_clones(seat.session._world)


func _drop_clones(world: GameWorld) -> void:
	for p: Fighter in world.players.values():
		if p.owner != 0:
			world.players.erase(p.id)


## 部屋を作り、1人が入ったところまで。
func _pair() -> Array[Seat]:
	var host: Seat = _host()
	_run([host], 2)
	var seats: Array[Seat] = [host, _guest()]
	_run(seats, 10)
	return seats


func _names(seat: Seat) -> Array:
	return seat.play.buffer.latest().players.map(func(p: Snapshot.PlayerView) -> String: return p.name)


## who を x の側に立たせ、向かいの相手の胴を狙わせる。
func _face(who: Seat, x: float) -> void:
	who.play.body = PlayerBody.at(x, 0.0, -18.0)
	who.play.yaw = -PI / 2.0 if x < 0.0 else PI / 2.0
	who.play.pitch = atan2(-0.7, absf(x) * 2.0)


func test_部屋に入ると_お互いが見える() -> void:
	var seats: Array[Seat] = _pair()
	assert_eq(seats[0].session.code, FakeNetwork.CODE)
	assert_ne(seats[0].session.my_id, seats[1].session.my_id)
	for seat: Seat in seats:
		assert_eq(_names(seat), ["親", "参加者"])
	assert_eq(seats[0].play.kill_log.texts(), PackedStringArray(["参加者 が参加しました"]))
	assert_true(seats[1].play.alive)


func test_動きが相手の画面に届く() -> void:
	var seats: Array[Seat] = _pair()
	for pair: Array in [[seats[0], seats[1]], [seats[1], seats[0]]]:
		pair[0].play.controls.forward = true
		_run(seats, 30)
		pair[0].play.controls.forward = false
		_run(seats, 10)
		var shown: Snapshot.PlayerView = pair[1].play.buffer.latest().find(pair[0].session.my_id)
		assert_almost_eq(shown.x, pair[0].play.body.x, 0.01)
		assert_almost_eq(shown.z, pair[0].play.body.z, 0.01)


func test_撃つ_倒す_復活するが_両方の画面で同じ() -> void:
	var seats: Array[Seat] = _pair()
	for attack: Array in [[seats[1], seats[0]], [seats[0], seats[1]]]:
		var shooter: Seat = attack[0]
		var victim: Seat = attack[1]
		(seats[0].session as HostSession)._world.corpses.clear() # 1回目に倒した人の体の上に立つと、回復してしまう
		_face(shooter, -5.0)
		_face(victim, 5.0)
		_run(seats, 30) # 過去の位置に戻して判定するので、置いた場所が映るまで待つ
		shooter.play.controls.firing = true
		_run(seats, 5)
		shooter.play.controls.firing = false
		assert_true(victim.play.alive, "通常の1発では倒れない")
		for seat: Seat in seats:
			assert_eq(seat.play.buffer.latest().find(victim.session.my_id).hp, Rules.MAX_HP - 23, "約10m 先の胴に、通常の1発")
		_run(seats, 50) # 弾の散りが戻るまで待つ
		_scoped_shot(seats, shooter)
		assert_true(victim.play.alive, "スコープでも、胴なら続けて2回当てないと倒れない")
		assert_eq(victim.kinds(GameEvent.Kind.HIT)[-1].amount, 55, "スコープで胴に、残り11発 × 5")
		_run(seats, 100) # 自動のリロードが終わるまで待つ
		_scoped_shot(seats, shooter)
		assert_false(victim.play.alive)
		for seat: Seat in seats:
			var kill: GameEvent = seat.kinds(GameEvent.Kind.KILL)[-1]
			assert_eq([kill.by, kill.target], [shooter.session.my_id, victim.session.my_id])
			assert_eq(seat.play.buffer.latest().find(shooter.session.my_id).kills, 1)
		var hit: GameEvent = victim.kinds(GameEvent.Kind.HIT)[-1]
		assert_eq(hit.amount, 60, "スコープで胴に、12発 × 5")
		assert_almost_eq(hit.from[0], -5.0, 0.01, "撃たれた向きを出すための、撃った人の位置")
		_run(seats, 190)
		assert_true(victim.play.alive)
		assert_true(victim.play.guarded)
		victim.play.click()
		_run(seats, 5)
		assert_false(victim.play.guarded, "クリックで無敵が終わる")


func test_スコープの一発は_40m先では威力が減り_両方の画面で同じ() -> void:
	var seats: Array[Seat] = _pair()
	for attack: Array in [[seats[1], seats[0]], [seats[0], seats[1]]]:
		_face(attack[0], -20.0)
		_face(attack[1], 20.0)
		_run(seats, 30)
		_scoped_shot(seats, attack[0])
		var victim: int = attack[1].session.my_id
		for seat: Seat in seats:
			var hit: GameEvent = seat.kinds(GameEvent.Kind.HIT)[-1]
			assert_eq([hit.target, hit.head, hit.amount], [victim, false, 48], "胴に、12発 × 4")
			assert_eq(seat.play.buffer.latest().find(victim).hp, Rules.MAX_HP - 48)


func test_連射で増えた弾と威力が_両方の画面で同じ() -> void:
	var seats: Array[Seat] = _pair()
	for attack: Array in [[seats[1], seats[0]], [seats[0], seats[1]]]:
		Tuning.apply({"Rules.MAX_HP": 1000}) # 途中で倒れないようにする
		(seats[0].session as SoloSession)._world.fit_rules()
		_face(attack[0], -3.0)
		_face(attack[1], 3.0)
		_run(seats, 30)
		for seat: Seat in seats:
			seat.events.clear()
		attack[0].play.controls.firing = true
		_run(seats, 100)
		attack[0].play.controls.firing = false
		_run(seats, 10)
		var host: Array[GameEvent] = seats[0].events
		var guest: Array[GameEvent] = seats[1].events
		var counts: Array = seats[0].kinds(GameEvent.Kind.SHOT).map(func(e: GameEvent) -> int: return e.more.size() + 1)
		assert_eq(counts.slice(0, 9), [1, 2, 3, 4, 5, 6, 7, 8, 9])
		assert_eq(guest.size(), host.size())
		var lost: int = 0
		for i: int in host.size():
			assert_eq([guest[i].kind, guest[i].by, guest[i].more.size(), guest[i].hits, guest[i].amount, guest[i].head],
				[host[i].kind, host[i].by, host[i].more.size(), host[i].hits, host[i].amount, host[i].head])
			for n: int in host[i].more.size():
				for axis: int in 3:
					assert_almost_eq(guest[i].more[n][axis], host[i].more[n][axis], 0.0051)
			lost += host[i].amount
		var victim: int = attack[1].session.my_id
		for seat: Seat in seats:
			assert_eq(seat.play.buffer.latest().find(victim).hp, Rules.MAX_HP - lost)
		assert_eq(attack[0].play.weapon.ammo, (seats[0].session as SoloSession)._world.players[attack[0].session.my_id].weapon.ammo, "残りの弾も合う")
		_run(seats, 100)
	Tuning.apply({})


func _scoped_shot(seats: Array[Seat], shooter: Seat) -> void:
	shooter.play.controls.scoping = true
	shooter.play.controls.firing = true
	_run(seats, 5)
	shooter.play.controls.scoping = false


## seat の画面に出る、敵の本人 id の輪郭の線の濃さ。
func _outline_opacity(seat: Seat, id: int) -> float:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	arena.show_players(seat.play.buffer.latest().players, seat.session.my_id)
	var opacity: float = (arena._avatars[id]._lines[0].material_override as ShaderMaterial).get_shader_parameter("opacity")
	arena.clear()
	return opacity


## どちらが倒されても、復活した人の新しい場所と体力が、両方の画面で同じになる。
func test_待たずに復活すると_両方の画面で同じ() -> void:
	var seats: Array[Seat] = _pair()
	var world: GameWorld = seats[0].session._world
	for victim: Seat in seats:
		var id: int = victim.session.my_id
		world._damage(world.players[3 - id], world.players[id], false, Rules.MAX_HP)
		_run(seats, 5)
		var life: int = victim.play.life
		for seat: Seat in seats:
			assert_false(seat.play.buffer.latest().find(id).alive)
		victim.play.respawn()
		victim.play.respawn() # 続けて届いても、復活は1回だけ
		_run(seats, 6)
		assert_true(victim.play.alive)
		for seat: Seat in seats:
			var shown: Snapshot.PlayerView = seat.play.buffer.latest().find(id)
			assert_eq([shown.alive, shown.life, shown.hp], [true, life + 1, Rules.MAX_HP])
			assert_gt(shown.guard, 4.0)
			if seat != victim:
				assert_between(_outline_opacity(seat, id), 0.35, 0.65, "ほかの人の画面では、輪郭の線も薄い")
			assert_almost_eq(shown.x, victim.play.body.x, 0.01)
			assert_almost_eq(shown.z, victim.play.body.z, 0.01)


## サーチを使えるかは親が決めるので、親の側も本人の画面も、復活で使える状態にそろう。ほかの人の待ち時間は変わらない。
func test_復活すると_親の側でもサーチの待ち時間が消える() -> void:
	var seats: Array[Seat] = _pair()
	var world: GameWorld = seats[0].session._world
	var killer: Fighter = world.add("倒す人")
	for victim: Seat in seats:
		var id: int = victim.session.my_id
		var other: Seat = seats[2 - id]
		for by_space: bool in [true, false]:
			_run(seats, 800) # 前の回の待ち時間が終わるまで
			for seat: Seat in seats:
				seat.play.scan()
			_run(seats, 5)
			world._damage(killer, world.players[id], false, Rules.MAX_HP)
			world.corpses.clear() # 同じ所に復活するので、自分の体を吸収しないようにする
			_run(seats, 5)
			assert_gt(victim.play.skill_wait, 11.0)
			var told: int = other.kinds(GameEvent.Kind.SCAN).size()
			if by_space:
				victim.play.respawn()
			_run(seats, 6 if by_space else 190)
			assert_true(victim.play.alive)
			assert_eq(victim.play.skill_wait, 0.0)
			assert_lte(world.players[id].skill_ready_at, world.time)
			assert_gt(other.play.skill_wait, 7.0, "ほかの人の待ち時間はそのまま")
			assert_almost_eq(world.players[3 - id].skill_ready_at - world.time, other.play.skill_wait, 0.1)
			assert_eq(other.kinds(GameEvent.Kind.SCAN).size(), told, "ほかの人には知らせない")
			victim.play.scan()
			_run(seats, 5)
			assert_true(victim.kinds(GameEvent.Kind.SCAN)[-1].accepted, "親も断らない")
			assert_almost_eq(victim.play.skill_wait, world.players[id].skill_ready_at - world.time, 0.1)


## 部屋の親でも参加者でも、体を吸収すると、親の側も本人の画面も使える状態にそろう。自分や分身が倒しただけでは変わらない。
func test_体を吸収すると_親の側でも本人の画面でも能力の待ち時間が消える() -> void:
	_keep_clones = true
	var seats: Array[Seat] = _pair()
	var world: GameWorld = seats[0].session._world
	for shooter: Seat in seats:
		var id: int = shooter.session.my_id
		var me: Fighter = world.players[id]
		var other: Seat = seats[2 - id]
		var prey: Fighter = world.add("獲物")
		for way: String in ["分身が倒す", "自分で倒す", "体を吸収する"]:
			var label: String = "%s、%s" % [me.name, way]
			_run(seats, 800) # 前の回の待ち時間が終わるまで
			var by: Fighter = me
			if way == "分身が倒す":
				world._add_clone(me, me)
				by = world.clones_of(id)[-1]
			for seat: Seat in seats:
				seat.play.scan()
			_run(seats, 5)
			for seat: Seat in seats:
				seat.play.body.blink_wait = Rules.BLINK_INTERVAL
				seat.play.body.slide_wait = Rules.SLIDE_INTERVAL
			var told: int = other.kinds(GameEvent.Kind.SCAN).size()
			if way == "体を吸収する":
				world.corpses.leave(me)
				world.corpses.all[-1].age = Corpse.READY
			else:
				prey.guard_until = 0.0
				prey.alive = true
				world._damage(by, prey, false, Rules.MAX_HP)
				world.corpses.clear()
			_run(seats, 5)
			var heard: GameEvent.Kind = GameEvent.Kind.ABSORB if way == "体を吸収する" else GameEvent.Kind.KILL
			assert_eq(shooter.kinds(heard)[-1].by, by.id, label)
			var waits: Array[float] = [shooter.play.skill_wait, shooter.play.body.blink_wait, shooter.play.body.slide_wait]
			if way != "体を吸収する":
				for left: float in waits:
					assert_gt(left, 0.3, label)
				assert_gt(me.skill_ready_at, world.time + 11.0, label)
			else:
				assert_eq(waits, [0.0, 0.0, 0.0] as Array[float], label)
				shooter.play.scan()
				_run(seats, 5)
				assert_true(shooter.kinds(GameEvent.Kind.SCAN)[-1].accepted, label + ": 親も断らない")
				assert_almost_eq(shooter.play.skill_wait, me.skill_ready_at - world.time, 0.1, label)
			assert_gt(other.play.skill_wait, 11.0, label + ": ほかの人の待ち時間はそのまま")
			assert_gt(other.play.body.blink_wait, 1.5, label)
			assert_eq(other.kinds(GameEvent.Kind.SCAN).size(), told, label + ": ほかの人には知らせない")
			_drop_clones(world) # 獲物の分身も、次の回で2人を撃たないように消す
		world.remove(prey.id)


## 本人の待ち時間は返事が届いてから始まるので、返事が遅れると親より後に終わる。親の側だけ期限が過ぎた間に復活しても、本人はすぐに使える。
func test_サーチの返事が遅れても_復活するとすぐに使える() -> void:
	var seats: Array[Seat] = _pair()
	var guest: Seat = seats[1]
	var world: GameWorld = seats[0].session._world
	var me: Fighter = world.players[guest.session.my_id]
	for by_space: bool in [true, false]:
		var label: String = "Space で復活" if by_space else "3秒後に復活"
		_run(seats, 800) # 前の回の待ち時間が終わるまで
		guest.play.scan()
		guest.network.silent = true
		_run(seats, 30)
		guest.network.silent = false
		var expires: float = me.skill_ready_at
		_run(seats, 546 - 30) # 使ってから約9.1秒後に倒す
		world._damage(world.players[1], me, false, Rules.MAX_HP)
		world.corpses.clear() # 同じ所に復活するので、自分の体を吸収しないようにする
		while world.time <= expires + 0.05:
			_run(seats, 1)
		assert_false(guest.play.alive, label)
		assert_gt(guest.play.skill_wait, 0.2, label + ": 親の期限が過ぎても、本人にはまだ残っている")
		if by_space:
			guest.play.respawn()
		for i: int in 60:
			_run(seats, 1)
			if guest.play.alive:
				break
		assert_true(guest.play.alive, label)
		assert_eq(guest.play.skill_wait, 0.0, label + ": 復活した最初のフレームで使える")
		guest.play.scan()
		_run(seats, 5)
		assert_true(guest.kinds(GameEvent.Kind.SCAN)[-1].accepted, label)
		assert_gt(guest.play.skill_wait, 11.0, label + ": 使えた")


## 待ち時間を消すのは部屋の親だけ。消す知らせが届かないうちは、使えないのに使えると見せないよう、参加者の画面でも残す。
func test_親が消すまでは_復活してもサーチの待ち時間が残る() -> void:
	var host: FakeNetwork = FakeNetwork.new(_rooms)
	host.host(Wire.BYE)
	var guest: Seat = _guest()
	_run([guest], 2)
	host.send(1, {"type": "welcome", "id": 2, "snapshot": _snapshot_with([1, 2])})
	_run([guest], 1)
	host.send(1, {"type": "event", "event": {"type": "scan", "only": 2, "wait": 12.0, "marks": []}})
	_run([guest], 1)
	var revived: Dictionary = _snapshot_with([1, 2])
	revived.players[1].life += 1
	host.send(1, {"type": "snapshot", "snapshot": revived, "events": []})
	_run([guest], 2)
	assert_eq(guest.play.life, revived.players[1].life)
	assert_almost_eq(guest.play.skill_wait, 12.0, 0.1)


## 返事に canRespawn がなければ、押しても戻れないので、待つ秒数だけを出し、知らせも送らない。
func test_すぐ復活できない部屋では_待つ秒数を出す() -> void:
	var host: FakeNetwork = FakeNetwork.new(_rooms)
	host.host(Wire.BYE)
	var guest: Seat = _guest()
	_run([guest], 2)
	var snapshot: Dictionary = _snapshot_with([1, 2])
	snapshot.players[1].alive = false
	snapshot.players[1].respawnIn = 2.5
	host.send(1, {"type": "welcome", "id": 2, "snapshot": snapshot})
	_run([guest], 1)
	guest.play.respawn()
	assert_eq(guest.network.sent_to(1, "respawn").size(), 0)
	var hud: Hud = Hud.new()
	add_child_autofree(hud)
	hud.show_play(guest.play, 0.0, DT)
	assert_eq(hud._dead.text, "倒されました\n3秒後にリスポーンします")


## 分身は部屋の親の側で動く。どちらの分身も、両方の画面で同じ場所に同じ持ち主で見え、得点と記録もそろう。
func test_分身が_両方の画面で同じに見え_得点もそろう() -> void:
	for turn: int in 2:
		_keep_clones = true
		var seats: Array[Seat] = _pair()
		var world: GameWorld = seats[0].session._world
		var owner: Seat = seats[turn]
		var enemy: Seat = seats[1 - turn]
		_face(owner, 5.0)
		_face(enemy, -5.0)
		_run(seats, 10)
		world._damage(world.players[enemy.session.my_id], world.players[owner.session.my_id], false, Rules.MAX_HP)
		_run(seats, 4)
		var id: int = world.clones_of(owner.session.my_id)[0].id
		for seat: Seat in seats:
			var shown: Snapshot.PlayerView = seat.play.buffer.latest().find(id)
			assert_eq([shown.owner, shown.name, shown.bot, shown.alive], [owner.session.my_id, "%sの分身" % ["親", "参加者"][turn], true, true])
			assert_gt(Vector2(shown.x - 5.0, shown.z + 18.0).length(), CloneSpots.AWAY - 0.7, "倒された場所から離れた所")
			var arena: ArenaView = add_child_autofree(ArenaView.new())
			arena.show_players(seat.play.buffer.latest().players, seat.session.my_id)
			assert_true(arena._avatars[id].visible, "体はどちらの画面にも同じに出る")
			assert_eq(arena._own_clones.keys(), world.clones_of(owner.session.my_id).map(func(p: Fighter) -> int: return p.id) if seat == owner else [], "分身の影は持ち主の画面だけ")
			arena.clear()
		var a: Snapshot.PlayerView = seats[0].play.buffer.latest().find(id)
		var b: Snapshot.PlayerView = seats[1].play.buffer.latest().find(id)
		assert_almost_eq(Vector3(a.x, a.y, a.z), Vector3(b.x, b.y, b.z), Vector3.ONE * 0.2)
		for seat: Seat in seats:
			assert_eq(seat.play.buffer.latest().find(id).guard, 0.0, "出た直後から、どちらの画面でも無敵ではない")
		world._damage(world.players[enemy.session.my_id], world.players[id], false, 25)
		_run(seats, 3)
		for seat: Seat in seats:
			assert_eq(seat.play.buffer.latest().find(id).hp, Clone.max_hp() - 25, "出た直後から、弾が効く")
		var seen: ArenaView = add_child_autofree(ArenaView.new())
		seen.show_players(owner.play.buffer.latest().players, owner.session.my_id)
		assert_eq(Color(seen._own_clones[id]._edge.albedo_color, 1.0), CloneGhost.color_of(float(Clone.max_hp() - 25) / Clone.max_hp()), "親でも参加者でも、影は残り体力の色")
		seen.clear()
		world._damage(world.players[id], world.players[enemy.session.my_id], false, Rules.MAX_HP)
		_run(seats, 3)
		for seat: Seat in seats:
			assert_eq(seat.play.buffer.latest().find(owner.session.my_id).kills, 1, "分身が倒した分は持ち主の得点")
			assert_eq(seat.play.kill_log.texts()[-1], "%sの分身 が %s を倒しました" % [["親", "参加者"][turn], ["参加者", "親"][turn]])
		var recorder: SoundRecorder = autofree(SoundRecorder.new())
		var ears: Soundscape = Soundscape.new(recorder)
		enemy.play.event_happened.connect(func(e: GameEvent) -> void: ears.event(e, enemy.session.my_id))
		world._damage(world.players[enemy.session.my_id], world.players[id], false, Rules.MAX_HP)
		_run(seats, 3)
		assert_eq(recorder.names, "hit cloneKill", "倒した人の画面で鳴る音")
		for seat: Seat in seats:
			assert_null(seat.play.buffer.latest().find(id), "倒されたら消える")
			assert_true(seat.kinds(GameEvent.Kind.KILL)[-1].target_clone)
			assert_eq(seat.play.buffer.latest().find(enemy.session.my_id).kills, 1, "分身を倒しても増えない")
		before_each()


## ボットの分身も部屋の親の側で動き、どちらの画面でも同じ場所に同じ持ち主で見え、得点もそろう。
func test_ボットの分身が_両方の画面で同じに見え_得点もそろう() -> void:
	_keep_clones = true
	var host: Seat = _host(1)
	_run([host], 2)
	var seats: Array[Seat] = [host, _guest()]
	_run(seats, 10)
	var world: GameWorld = host.session._world
	var guest: Fighter = world.players[seats[1].session.my_id]
	var bot: Fighter = world.players.values().filter(func(p: Fighter) -> bool: return p.bot)[0]
	world._damage(guest, bot, false, Rules.MAX_HP)
	_run(seats, 4)
	var clone: Fighter = world.clones_of(bot.id)[0]
	var a: Snapshot.PlayerView = seats[0].play.buffer.latest().find(clone.id)
	var b: Snapshot.PlayerView = seats[1].play.buffer.latest().find(clone.id)
	for shown: Snapshot.PlayerView in [a, b]:
		assert_eq([shown.owner, shown.name, shown.bot, shown.alive], [bot.id, "ボット1の分身", true, true])
	assert_almost_eq(Vector3(a.x, a.y, a.z), Vector3(b.x, b.y, b.z), Vector3.ONE * 0.2)
	for shown: Snapshot.PlayerView in [a, b]:
		assert_eq(shown.guard, 0.0, "出た直後から、どちらの画面でも無敵ではない")
	world._damage(clone, world.players[host.session.my_id], false, Rules.MAX_HP)
	world._damage(guest, clone, false, Rules.MAX_HP)
	_run(seats, 3)
	for seat: Seat in seats:
		var latest: Snapshot = seat.play.buffer.latest()
		assert_null(latest.find(clone.id), "倒されたら消える")
		assert_eq([latest.find(bot.id).kills, latest.find(guest.id).kills], [1, 1], "分身が倒した分は持ち主に付き、分身を倒しても増えない")
		assert_eq(seat.play.kill_log.texts().slice(-2), PackedStringArray(["ボット1の分身 が 親 を倒しました", "参加者 が ボット1の分身 を倒しました"]))
		assert_true(seat.kinds(GameEvent.Kind.KILL)[-1].target_clone)


func test_参加者が抜けると_その分身もいなくなる() -> void:
	_keep_clones = true
	var seats: Array[Seat] = _pair()
	var world: GameWorld = seats[0].session._world
	world._damage(world.players[1], world.players[2], false, Rules.MAX_HP)
	_run(seats, 3)
	assert_eq(_names(seats[0]), ["親", "参加者", "参加者の分身", "参加者の分身"], "2位なので2体")
	seats[1].session.leave()
	_run([seats[0]], 5)
	assert_eq(_names(seats[0]), ["親"])


## 順位と同じ数の分身が、親の側で決めた数と場所のまま、親にも参加者全員にも見える。
func test_順位と同じ数の分身が_全員の画面で同じ場所に見える() -> void:
	_keep_clones = true
	var host: Seat = _host(1)
	_run([host], 2)
	var seats: Array[Seat] = [host, _guest("一人目"), _guest("二人目")]
	_run(seats, 10)
	var world: GameWorld = host.session._world
	for row: Array in [[3, 3], [2, 1], [1, 4]]: # [順位, 倒される人の撃破の数を決めるための点]
		var ids: Array = world.players.values().filter(func(p: Fighter) -> bool: return p.owner == 0).map(func(p: Fighter) -> int: return p.id)
		var fallen: Fighter = world.players[ids[row[0]]]
		for p: Fighter in world.players.values():
			p.kills = 0 if p.owner != 0 else (10 if ids.find(p.id) < row[0] - 1 else 0)
			p.deaths = 0
		fallen.kills = 5
		world._damage(world.players[ids[0]], fallen, false, Rules.MAX_HP)
		_run(seats, 1)
		var want: Array = world.clones_of(fallen.id)
		assert_eq(want.size(), row[0])
		_run(seats, 3)
		for seat: Seat in seats:
			var latest: Snapshot = seat.play.buffer.latest()
			var shown: Array = latest.players.filter(func(p: Snapshot.PlayerView) -> bool: return p.owner == fallen.id)
			assert_eq(shown.map(func(p: Snapshot.PlayerView) -> int: return p.id), want.map(func(p: Fighter) -> int: return p.id))
			for i: int in shown.size():
				assert_almost_eq(Vector3(shown[i].x, shown[i].y, shown[i].z), Vector3(want[i].x, want[i].y, want[i].z), Vector3.ONE * 0.3)
				assert_eq(shown[i].guard, 0.0)
		world.respawn(fallen.id, fallen.life)


## 全員が最下位で倒されたときの、いちばん多い数でも、参加者は切れずに全員を見られる。
func test_分身が大勢いても_参加者は切れずに_全員が見える() -> void:
	_keep_clones = true
	var seats: Array[Seat] = _pair()
	var world: GameWorld = seats[0].session._world
	var full: int = Rules.MAX_HUMANS + Rules.ROOM_BOTS
	while world.players.size() < full:
		world.add("ながいなまえのボット%d" % world.players.size(), true)
	for p: Fighter in world.players.values():
		world._add_clones(p, Pose.of(p, 0.0, 0.0, p.life), Clone.LIMIT)
	for p: Fighter in world.players.values(): # 撃ち合いで数が変わらないようにする
		p.guard_until = INF
		p.weapon.ammo = 0
	seats[1].session.scan(Pose.of(seats[1].play.body, 0.0, 0.0, seats[1].play.life))
	_run(seats, 20)
	assert_eq(seats[1].reason, "", "接続は切れない")
	var latest: Snapshot = seats[1].play.buffer.latest()
	assert_almost_eq(latest.time, world.time, 0.1, "同期が続いている")
	assert_eq(latest.players.size(), full * (Clone.LIMIT + 1), "全員が見える")
	assert_eq(seats[1].kinds(GameEvent.Kind.SCAN).size(), 1, "サーチの返事も届く")
	gut.p("%d体のようすは %d バイト" % [latest.players.size(), seats[0].network.sent_to(1, "snapshot")[-1][3]])


## 試合の途中で、分身が大勢いる部屋にも入れる。
func test_分身が大勢いる部屋に_途中から入れる() -> void:
	_keep_clones = true
	var host: Seat = _host(10)
	_run([host], 2)
	var world: GameWorld = host.session._world
	for p: Fighter in world.players.values():
		world._add_clones(p, Pose.of(p, 0.0, 0.0, p.life), Clone.LIMIT)
	var seats: Array[Seat] = [host, _guest()]
	_run(seats, 10)
	assert_eq(seats[1].failure, "")
	assert_eq(seats[1].play.buffer.latest().players.size(), world.players.size())


## 人とボットは1人ずつ違う色で、分身は本人と同じ色。体の色で人を見分けられる。本人か分身かは、輪郭の線の色で分かる。
func test_分身は本人と同じ色で_人とボットは違う色なのが_どの画面でも同じ() -> void:
	_keep_clones = true
	var host: Seat = _host(2)
	_run([host], 2)
	var seats: Array[Seat] = [host, _guest("一人目"), _guest("二人目")]
	_run(seats, 10)
	var world: GameWorld = host.session._world
	for fallen: Fighter in world.players.values(): # 人もボットも1回ずつ倒されて復活し、全員の本人と分身が同時にいる
		var by: Fighter = world.players[1 if fallen.id != 1 else 2]
		world._damage(by, fallen, false, Rules.MAX_HP)
		_run(seats, 1)
		world.respawn(fallen.id, fallen.life)
	_run(seats, 5)
	for seat: Seat in seats:
		var arena: ArenaView = add_child_autofree(ArenaView.new())
		var players: Array[Snapshot.PlayerView] = seat.play.buffer.latest().players
		arena.show_players(players, seat.session.my_id)
		var colors: Dictionary[Color, bool] = {}
		var clones: int = 0
		for p: Snapshot.PlayerView in players:
			if p.owner == 0:
				colors[Shapes.color(p.color)] = true
				continue
			clones += 1
			assert_eq(p.color, seat.play.buffer.latest().find(p.owner).color, "%s は本人と同じ色" % p.name)
			if p.owner != seat.session.my_id: # 自分の体は描かない
				assert_eq(_body_look(arena, p.id), _body_look(arena, p.owner), "画面に並んでも同じ")
		assert_eq([colors.size(), clones], [5, world.players.size() - 5], "人3人とボット2体は、みんな違う色")
		assert_gt(clones, 5)
		arena.clear()


func _body_look(arena: ArenaView, id: int) -> Array:
	var worn: StandardMaterial3D = (arena._avatars[id]._torso.get_child(0) as MeshInstance3D).material_override as StandardMaterial3D
	return [Color(worn.albedo_color, 1.0), worn.albedo_texture]


## 本物では、マップは画面ごとに別々に持つ。ここでは1つを分け合うので、参加者が受け取る前に前のマップへ戻し、参加者の側だけで切り替わることを確かめる。
func test_親がマップを切り替えると_参加者も同じマップに出直す() -> void:
	_keep_clones = true
	var seats: Array[Seat] = _pair()
	var world: GameWorld = seats[0].session._world
	seats[1].session.next_map() # 参加者には決められない
	_run(seats, 5)
	assert_eq([Arena.number, world.map], [1, 1])
	world._damage(world.players[1], world.players[2], false, Rules.MAX_HP)
	_run(seats, 5)
	for number: int in [2, 3, 4, 5, 6, 1]:
		var before: int = Arena.number
		var life: int = seats[1].play.life
		seats[0].session.next_map()
		assert_eq([seats[0].play.map, Arena.number], [number, number])
		Arena.use(before)
		_run([seats[1]], 1)
		assert_eq([seats[1].play.map, Arena.number], [number, number], "参加者の画面も同じマップになる")
		assert_eq([seats[1].play.alive, seats[1].play.life], [true, life + 1], "倒れていても出直す")
		assert_has(Arena.spawns, Vector2i(roundi(seats[1].play.body.x), roundi(seats[1].play.body.z)))
		_run(seats, 10)
		for seat: Seat in seats:
			assert_eq(_names(seat), ["親", "参加者"], "分身は消える")
			assert_eq(seat.play.buffer.latest().find(1).kills, 1, "得点は残る")
			for other: Seat in seats:
				var shown: Snapshot.PlayerView = seat.play.buffer.latest().find(other.session.my_id)
				assert_almost_eq(Vector2(shown.x, shown.z), Vector2(other.play.body.x, other.play.body.z), Vector2.ONE * 0.01)


func test_途中から入った人も_いまのマップで始まる() -> void:
	var host: Seat = _host()
	_run([host], 2)
	host.session.change_map(6)
	Arena.use(1)
	var guest: Seat = _guest()
	for i: int in 3:
		host.network.poll()
		_run([guest], 1)
	assert_eq([guest.play.map, Arena.number], [6, 6])


func test_サーチの結果は使った人だけに届く() -> void:
	var seats: Array[Seat] = _pair()
	_face(seats[0], 5.0)
	_face(seats[1], -5.0)
	_run(seats, 5)
	seats[1].play.scan()
	_run(seats, 5)
	assert_eq(seats[1].kinds(GameEvent.Kind.SCAN).size(), 1)
	assert_eq(seats[1].play.shown_marks().size(), 1)
	assert_eq(seats[0].kinds(GameEvent.Kind.SCAN).size(), 0)
	assert_eq(seats[1].kinds(GameEvent.Kind.SCANNED).size(), 0)
	assert_eq(seats[0].kinds(GameEvent.Kind.SCANNED).size(), 1)


func test_サーチは_25mより遠い全員を見せ_部屋の親と参加者のどちらが使っても同じ() -> void:
	var seats: Array[Seat] = [_host(1)]
	_run(seats, 2)
	seats.append(_guest("一人目"))
	seats.append(_guest("二人目"))
	_run(seats, 10)
	var world: GameWorld = seats[0].session._world
	var places: Array[Vector2] = [Vector2(-20.0, -20.0), Vector2(20.0, 20.0), Vector2(20.0, -20.0)] # 互いに 40m 以上離れた隅
	for i: int in seats.size():
		seats[i].play.body = PlayerBody.at(places[i].x, 0.0, places[i].y)
	_run(seats, 5)
	for user: Seat in [seats[0], seats[1]]:
		for seat: Seat in seats:
			seat.events.clear()
		var others: Array = world.players.keys().filter(func(id: int) -> bool: return id != user.session.my_id)
		user.play.scan()
		_run(seats, 5)
		assert_eq(user.play.shown_marks().map(func(m: GameEvent.Mark) -> int: return m.id), others, "ボットも含む全員")
		for mark: GameEvent.Mark in user.play.shown_marks():
			for i: int in seats.size():
				if seats[i].session.my_id == mark.id:
					assert_almost_eq(Vector2(mark.x, mark.z), places[i], Vector2(0.1, 0.1), "届いた位置")
		for seat: Seat in seats:
			assert_eq(seat.kinds(GameEvent.Kind.SCANNED).size(), 0 if seat == user else 1, "見られた人への知らせ")


func test_自分が受けたダメージは_混んでいても捨てさせない() -> void:
	var seats: Array[Seat] = _pair()
	var world: GameWorld = seats[0].session._world
	world._damage(world.players[1], world.players[2], false, 25)
	_run(seats, 1)
	assert_true(seats[0].network.sent_to(1, "snapshot")[-1][2])
	_run(seats, 3)
	assert_false(seats[0].network.sent_to(1, "snapshot")[-1][2])


func test_参加者が抜けると_いなくなる() -> void:
	var seats: Array[Seat] = _pair()
	seats[1].session.leave()
	_run([seats[0]], 5)
	assert_eq(_names(seats[0]), ["親"])
	assert_eq(seats[0].play.kill_log.texts()[-1], "参加者 との接続が切れました(退出)")


func test_親が退出すると_参加者に知らせて終わる() -> void:
	var seats: Array[Seat] = _pair()
	seats[0].session.leave()
	_run([seats[1]], 3)
	assert_eq(seats[1].reason, "部屋を作った人が退出しました。")


func test_親の返事が途絶えると_知らせてから終わる() -> void:
	var seats: Array[Seat] = _pair()
	_run([seats[1]], 130)
	assert_eq(seats[1].status, "通信が不安定です…")
	_run(seats, 5)
	assert_eq(seats[1].status, "", "戻れば消える")
	_run([seats[1]], 500)
	assert_eq(seats[1].reason, "部屋を作った人からの応答がなくなりました。")


func test_参加者の返事が途絶えると_外す() -> void:
	var seats: Array[Seat] = _pair()
	_run([seats[0]], 470)
	assert_eq(_names(seats[0]).size(), 2)
	_run([seats[0]], 20)
	assert_eq(_names(seats[0]), ["親"])


func test_満員なら断る() -> void:
	var seats: Array[Seat] = [_host(2)] # ボットは人数に数えない
	_run(seats, 2)
	for i: int in Rules.MAX_HUMANS:
		seats.append(_guest("参加者%d" % (i + 1)))
	_run(seats, 10)
	var last: Seat = seats.pop_back()
	assert_eq(last.failure, "この部屋は満員です(最大4人)。")
	assert_true(seats.all(func(s: Seat) -> bool: return s.play != null))
	assert_eq(_names(seats[0]).size(), Rules.MAX_HUMANS + 2)


## 部屋の上限が違う版も断る。入れると、満員の案内に、部屋の上限と違う人数が出る。
func test_版が違えば断る() -> void:
	var host: Seat = _host()
	_run([host], 2)
	var before_limit: String = Wire.VERSION.get_slice("+max", 0) # 上限が8人で、版に上限が入っていなかったころ
	for version: String in ["古い版", before_limit, before_limit + "+max%d" % (Rules.MAX_HUMANS + 1)]:
		var network: FakeNetwork = FakeNetwork.new(_rooms)
		watch_signals(network)
		network.join(FakeNetwork.CODE)
		network.send(1, {"type": "hello", "version": version, "name": "参加者"})
		_run([host], 2)
		network.poll()
		assert_signal_emitted_with_parameters(network, "received", [1, Wire.WRONG_VERSION])
		assert_eq(_names(host), ["親"], version)


func test_版が違うと断られた人には_再読み込みを案内する() -> void:
	var host: FakeNetwork = FakeNetwork.new(_rooms)
	host.host(Wire.BYE)
	var guest: Seat = _guest()
	_run([guest], 2)
	host.send(1, Wire.WRONG_VERSION)
	_run([guest], 1)
	assert_eq(guest.failure, "ゲームの版が違います。ページを再読み込みしてください。")
	assert_null(guest.play)


func test_返事がなければ_入るのをやめる() -> void:
	_run([_host()], 2)
	var guest: Seat = _guest()
	_run([guest], 590)
	assert_eq(guest.failure, "")
	_run([guest], 20)
	assert_eq(guest.failure, "部屋から応答がありません。もう一度やり直してください。")


## 本人のいる正しい返事が来るまで入らない。壊れた返事だけなら、理由を出してやめる。
func test_壊れた入室の返事では入らない() -> void:
	var host: FakeNetwork = FakeNetwork.new(_rooms)
	host.host(Wire.BYE)
	var guest: Seat = _guest()
	_run([guest], 2)
	var good: Dictionary = _snapshot_with([1, 2])
	for bad: Dictionary in [{}, {"id": 2}, {"id": 2, "snapshot": {"time": 0, "players": []}}, {"id": 2, "snapshot": _snapshot_with([1])},
			{"id": 2, "snapshot": ONLY_ID}, {"id": 2, "snapshot": _with_id(2.5)},
			{"id": 0, "snapshot": good}, {"id": -2, "snapshot": good}, {"id": 1.5, "snapshot": good}, {"id": "2", "snapshot": good}, {"id": 2, "snapshot": "x"}]:
		host.send(1, {"type": "welcome"}.merged(bad))
		_run([guest], 1)
		assert_null(guest.play, JSON.stringify(bad))
	host.send(1, {"type": "welcome", "id": 2, "snapshot": good})
	_run([guest], 1)
	assert_not_null(guest.play, "正しい返事が来れば入る")
	var other: Seat = _guest()
	for i: int in 610:
		host.send(2, {"type": "welcome", "id": 2, "snapshot": {"time": 0, "players": []}})
		_run([other], 1)
	assert_eq(other.failure, "部屋から応答がありません。もう一度やり直してください。")


## 入った後に壊れた知らせだけが届き続けても、画面が止まったままにならない。
func test_正しい試合のようすが途絶えると_ほかの知らせが届いていても終わる() -> void:
	for bad: Dictionary in [{"type": "new"}, {}, {"type": "event", "event": {"type": "new"}}, {"type": "snapshot"},
			{"type": "snapshot", "snapshot": {"time": 99, "players": []}, "events": []}, {"type": "snapshot", "snapshot": _snapshot_with([1]), "events": []},
			{"type": "snapshot", "snapshot": ONLY_ID, "events": []}, {"type": "snapshot", "snapshot": _with_id(2.5), "events": []},
			{"type": "snapshot", "snapshot": _snapshot_with([1, 2])}, {"type": "snapshot", "snapshot": _snapshot_with([1, 2]), "events": null}]:
		before_each()
		var seats: Array[Seat] = _pair()
		var guest: Seat = seats[1]
		var latest: Snapshot = guest.play.buffer.latest()
		_send_only(seats[0].network, guest, bad, 130)
		assert_eq(guest.play.buffer.latest(), latest, "最後の正しいようすを残す")
		assert_eq(guest.status, "通信が不安定です…", JSON.stringify(bad))
		_run(seats, 5)
		assert_eq(guest.status, "", "正しい更新が戻れば消える")
		assert_eq(guest.reason, "")
		_send_only(seats[0].network, guest, bad, 490)
		assert_eq(guest.reason, "部屋を作った人からの応答がなくなりました。")


func _send_only(host: FakeNetwork, guest: Seat, message: Dictionary, frames: int) -> void:
	for i: int in frames:
		host.send(1, message)
		_run([guest], 1)


## 本人の行の番号だけを id に替えた、ほかは正しいもの。
func _with_id(id: float) -> Dictionary:
	var snapshot: Dictionary = _snapshot_with([1, 2])
	snapshot.players[1].id = id
	return snapshot


func _snapshot_with(ids: Array[int]) -> Dictionary:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	for i: int in ids.max():
		world.add("人%d" % (i + 1))
	for id: int in world.players.keys():
		if id not in ids:
			world.remove(id)
	return Wire.from_snapshot(world.snapshot())


func test_名乗る前の操作と_壊れた知らせは無視する() -> void:
	var host: Seat = _host()
	_run([host], 2)
	var network: FakeNetwork = FakeNetwork.new(_rooms)
	network.join(FakeNetwork.CODE)
	network.send(1, Wire.with_life("reload", 1))
	network.send(1, {"type": "state", "x": "こわれた"})
	_run([host], 3)
	assert_eq(_names(host), ["親"])
	assert_eq(host.network.sent_to(1, "snapshot").size(), 0, "名乗っていない人には配らない")


# ---- 画面 ----

func _main() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	main.make_network = func() -> Network: return FakeNetwork.new(_rooms)
	add_child_autofree(main)
	main.set_physics_process(false) # 時間はテストが進める
	return main


func test_部屋を作ると_招待の画面が出る() -> void:
	var main: Main = _main()
	main.menu.online._with_bots.button_pressed = true
	main.create_room()
	assert_eq(main.menu._status.text, "部屋を作っています…")
	assert_true(main.menu.online._create.disabled)
	await wait_process_frames(4)
	main._physics_process(DT)
	assert_true(main.paused, "まず招待URLを見せる")
	assert_true(main.menu.invite.visible)
	assert_eq(main.menu.invite._code.text, "ABC234")
	assert_true(main.menu.invite._copy.is_visible_in_tree(), "招待のしかたを、招待する人に知らせる")
	assert_false(main.menu.invite._url.visible, "URL は、コピーできないときだけ出す")
	assert_eq(main.hud._room.text, "招待コード ABC234")
	main._physics_process(DT)
	assert_eq(main.play.buffer.latest().players.size(), 1 + Rules.ROOM_BOTS)
	main.leave()
	main.start()
	await wait_process_frames(4)
	assert_false(main.menu.invite.visible, "1人遊びでは出さない")
	main._physics_process(DT)
	var solo: Array[Snapshot.PlayerView] = main.play.buffer.latest().players
	assert_eq([solo.size(), solo.filter(func(p: Snapshot.PlayerView) -> bool: return p.bot).size()], [4, 3], "1人用は、自分とボット3体")
	assert_eq(main.hud._room.text, "")
	main.leave()


func test_招待コードで入り_親が退出するとタイトルに戻る() -> void:
	var host: Seat = _host()
	_run([host], 2)
	var main: Main = _main()
	main.menu.online.code = "abc234"
	main.join_room()
	await wait_process_frames(4)
	for i: int in 5:
		main._physics_process(DT)
		_run([host], 1)
	assert_false(main.paused)
	assert_false(main.menu.visible)
	main._process(DT)
	assert_eq(main.arena._avatars.size(), 1)
	host.session.leave()
	main._physics_process(DT)
	assert_null(main.play)
	assert_true(main.menu.visible)
	assert_eq(main.menu._status.text, "部屋を作った人が退出しました。")


func test_入れないときは理由を出し_やり直せる() -> void:
	var main: Main = _main()
	main.menu.online.code = "ABC"
	main.join_room()
	assert_eq(main.menu._status.text, "招待コードは6文字です。")
	main.menu.online.code = "ZZZZZZ"
	main.join_room()
	await wait_process_frames(4)
	main._physics_process(DT)
	assert_eq(main.menu._status.text, "部屋が見つかりません。")
	assert_false(main.menu.online._join.disabled)
	assert_null(main.play)


func test_オンラインの相手の銃声と着弾が_その場所から鳴る() -> void:
	var host: Seat = _host()
	_run([host], 2)
	var main: Main = _main()
	main.menu.online.code = "abc234"
	main.join_room()
	await wait_process_frames(4)
	for i: int in 5:
		main._physics_process(DT)
		_run([host], 1)
	var recorder: SoundRecorder = autofree(SoundRecorder.new())
	main.soundscape = Soundscape.new(recorder)
	_face(host, -5.0)
	host.play.yaw = PI # 参加者には当てず、壁を撃つ
	host.play.controls.firing = true
	_run([host], 1)
	host.play.controls.firing = false
	for i: int in 5:
		_run([host], 1)
		main._physics_process(DT)
	var shots: Array[Array] = recorder.heard.filter(func(row: Array) -> bool: return row[1] == "shot")
	assert_eq(shots.size(), 1)
	assert_almost_eq(shots[0][2] as float, -5.0, 0.5, "撃った人の場所から")
	assert_eq(recorder.heard.filter(func(row: Array) -> bool: return (row[1] as String).begins_with("impact")).size(), 1)
	main.leave()

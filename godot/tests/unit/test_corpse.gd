extends GutTest
## 倒された人の体が残り、触れた1人が吸収して、体力と弾が戻ること。

const DT: float = 1.0 / 60.0
## 広く空いた所
const X: float = 0.0
const Z: float = -18.0

var _world: GameWorld
var _me: Fighter
var _foe: Fighter
var _other: Fighter
var _time: float = 0.0


func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(1))
	_me = _world.add("自分")
	_foe = _world.add("相手")
	_other = _world.add("ほかの人")
	_put(_me, 10.0)
	_put(_foe, 0.0)
	_put(_other, -10.0)


func after_each() -> void:
	Arena.use(Arena.FIRST)


## 残る体から far m 離れた所に立たせる。
func _put(p: Fighter, far: float) -> void:
	p.x = X + far
	p.y = 0.0
	p.z = Z


func _kill(by: Fighter, target: Fighter) -> void:
	target.guard_until = 0.0
	_world._damage(by, target, false, Rules.MAX_HP)


func _go(seconds: float) -> void:
	for i: int in ceili(seconds / DT):
		_world.update(DT)


func _absorbs() -> Array[GameEvent]:
	return _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.ABSORB)


func test_倒しても_その場では回復も弾込めもしない() -> void:
	var bot: Fighter = _world.add("ボット", true)
	for by: Fighter in [_me, bot]:
		by.hp = 10
		by.weapon.ammo = 3
		_foe.alive = true
		_kill(by, _foe)
		_world.update(DT)
		_kill(by, _world.clones_of(_foe.id)[0])
		assert_eq([by.hp, by.weapon.ammo], [10, 3], by.name)


func test_目の前で倒しても_倒れきるまでは吸収できない() -> void:
	_me.hp = 10
	_put(_me, 0.5)
	_kill(_me, _foe)
	_go(Corpse.READY - 0.1)
	assert_eq(_me.hp, 10)
	_go(0.2)
	assert_eq(_me.hp, 10 + Corpse.HEAL)


func test_触れると体力が戻り_上限は超えず_弾は込めた知らせで満タンになる() -> void:
	for row: Array in [[10, 30, 20], [90, 100, 10], [100, 100, 0]]: # [前, 後, 戻った量]
		_put(_me, 10.0)
		_foe.alive = true
		_kill(_other, _foe)
		_go(1.0)
		_world.take_events()
		_me.hp = row[0]
		_me.weapon.ammo = 2
		_me.weapon.start_reload()
		_put(_me, Corpse.REACH - 0.05)
		_world.update(DT)
		var events: Array[GameEvent] = _absorbs()
		assert_eq(events.size(), 1)
		assert_eq([events[0].by, events[0].healed, _me.hp], [_me.id, row[2], row[1]])
		assert_eq(_world.corpses.all.size(), 0, "吸収した体は消える")
		assert_eq(_me.weapon.ammo, 2, "人の弾は、本人の画面と順番を合わせる")
		_world.refill(_me.id, _me.life)
		assert_eq([_me.weapon.ammo, _me.weapon.reloading], [Rules.MAGAZINE, false])
		_me.weapon.ammo = 5
		_world.refill(_me.id, _me.life)
		assert_eq(_me.weapon.ammo, 5, "吸収していないのに、込めたことにはできない")


func test_1つの体は_近い1人だけが1回だけ吸収する_倒した人でなくてもよい() -> void:
	_kill(_me, _foe)
	_go(1.0)
	for p: Fighter in [_me, _other]:
		p.hp = 10
	_put(_me, 1.0)
	_put(_other, -0.6)
	_world.take_events()
	_go(1.0)
	assert_eq(_absorbs().map(func(e: GameEvent) -> int: return e.by), [_other.id])
	assert_eq([_me.hp, _other.hp], [10, 10 + Corpse.HEAL])


func test_倒された本人も_復活した後に吸収できる() -> void:
	_kill(_me, _foe)
	_world.respawn(_foe.id, _foe.life)
	_go(1.0)
	_foe.hp = 30
	_put(_foe, 0.0)
	_world.update(DT)
	assert_eq(_foe.hp, 30 + Corpse.HEAL)


func test_満タンの人と分身と倒れた人が触れても_体は残る() -> void:
	_kill(_me, _foe)
	_kill(_foe, _other)
	_world.update(DT)
	var clone: Fighter = _world.clones_of(_foe.id)[0]
	clone.hp = 10
	_me.guard_until = INF # 分身に撃たれて、途中で満タンでなくならないようにする
	for p: Fighter in [clone, _me, _other]:
		_go(0.7)
		_put(clone, 20.0)
		_put(_me, 10.0)
		_put(p, 0.2)
		clone.brain = BotBrain.new()
		_world.corpses.update(DT, [p])
		assert_eq(_world.corpses.all.size(), 2, p.name)


func test_壁や床の向こうの体には_触れられない() -> void:
	var corpse: Corpse = Corpse.of(_foe)
	assert_true(corpse.touches(_foe))
	_put(_me, 0.3)
	_me.y = Corpse.REACH_HEIGHT + 0.1
	assert_false(corpse.touches(_me), "上の階")
	# 箱をはさんだ両側
	var seen: int = 0
	for b: MapBox in Arena.boxes:
		if b.y0 == 0.0 and b.y1 > 2.0 and b.x1 - b.x0 < 0.5:
			corpse.x = b.x0 - 0.35
			corpse.z = (b.z0 + b.z1) / 2.0
			corpse.y = 0.0
			_me.x = b.x1 + 0.35
			_me.y = 0.0
			_me.z = corpse.z
			if corpse.distance_to(_me) < Corpse.REACH:
				seen += 1
				assert_false(corpse.touches(_me), "壁の向こう")
	assert_gt(seen, 0, "薄い壁のある所を見ている")


func test_時間で消え_空中で倒されたら床まで落ちる() -> void:
	_foe.y = 3.0
	_kill(_me, _foe)
	_foe.respawn_at = INF
	_world._fallen.clear() # 分身に、ほかの人を倒させない
	_go(1.0)
	assert_almost_eq(_world.corpses.all[0].y, 0.0, 0.001)
	_go(Corpse.SECONDS - 1.1)
	assert_eq(_world.corpses.all.size(), 1)
	_go(0.2)
	assert_eq(_world.corpses.all.size(), 0)
	assert_eq(_world.snapshot().corpses.size(), 0)


func test_数には上限があり_マップが替わると消える() -> void:
	for i: int in Corpses.LIMIT + 3:
		_foe.alive = true
		_kill(_me, _foe)
	assert_eq(_world.corpses.all.size(), Corpses.LIMIT)
	_world.change_map(Arena.after(_world.map))
	assert_eq(_world.corpses.all.size(), 0)


func test_ラウンドの合間は_残りの時間が進まない() -> void:
	_kill(_me, _foe)
	_world.update(DT)
	var left: float = _world.corpses.all[0].left
	_world.clock.left = DT / 2.0
	_world.update(DT)
	assert_true(_world.clock.resting)
	_go(1.0)
	assert_eq(_world.corpses.all[0].left, left)


func test_体力の減ったボットは_近くの体を吸収しに行く_元気なら行かない() -> void:
	for hp: int in [40, Rules.MAX_HP]:
		_world = GameWorld.new(SeededRandom.new(3))
		var bot: Fighter = _world.add("ボット", true)
		_foe = _world.add("相手")
		_put(_foe, 0.0)
		_put(bot, 8.0)
		_kill(bot, _foe)
		_foe.respawn_at = INF
		_world.update(DT)
		for clone: Fighter in _world.clones_of(_foe.id):
			_world.players.erase(clone.id)
		bot.hp = hp
		_go(0.1)
		if hp == Rules.MAX_HP:
			assert_eq(bot.brain._corpse_id, 0)
			continue
		bot.weapon.ammo = 5
		_go(4.0)
		assert_eq([bot.hp, bot.weapon.ammo], [40 + Corpse.HEAL, Rules.MAGAZINE], "ボットは、吸収したらすぐ弾も満タン")
		assert_eq(_world.corpses.all.size(), 0)


func test_ボットは_高さが違っても_20mまでの体へ向かう() -> void:
	for row: Array in [[15.0, 2.0, true], [20.0, 0.0, true], [19.9, 2.5, false], [20.1, 0.0, false]]: # [水平の距離, 高低差, 向かうか]
		_world = GameWorld.new(SeededRandom.new(3))
		var bot: Fighter = _world.add("ボット", true)
		bot.x = X
		bot.y = 0.0
		bot.z = Z
		bot.hp = 40
		var corpse: Corpse = Corpse.of(bot)
		corpse.id = 7
		corpse.x = X + (row[0] as float)
		corpse.y = row[1]
		corpse.on_ground = true
		_world.corpses.all.append(corpse)
		bot.brain._bot = bot
		bot.brain._seek_corpse(_world)
		assert_eq(bot.brain._corpse_id, 7 if row[2] else 0, str(row))


func test_ボットは_同じくらいの遠さなら_上り下りしない体を選ぶ() -> void:
	var bot: Fighter = _world.add("ボット", true)
	_put(bot, 0.0)
	bot.y = 0.0
	bot.hp = 40
	for row: Array in [[1, 8.0, 3.0], [2, 10.0, 0.0]]: # [番号, 水平の距離, 高低差]
		var corpse: Corpse = Corpse.of(bot)
		corpse.id = row[0]
		corpse.x = X + (row[1] as float)
		corpse.y = row[2]
		corpse.on_ground = true
		_world.corpses.all.append(corpse)
	bot.brain._bot = bot
	bot.brain._seek_corpse(_world)
	assert_eq(bot.brain._corpse_id, 2)


# ---- 通信 ----

func test_知らせの形() -> void:
	_kill(_me, _foe)
	_foe.skin = 3
	_kill(_me, _other)
	_world.update(DT)
	var raw: Dictionary = JSON.parse_string(JSON.stringify(Wire.from_snapshot(_world.snapshot())))
	var read: Snapshot = Wire.to_snapshot(raw)
	assert_eq(read.corpses.size(), 2)
	for i: int in 2:
		var want: Corpse = _world.corpses.all[i]
		var got: Snapshot.CorpseView = read.corpses[i]
		assert_eq([got.id, got.color, got.skin], [want.id, want.color, want.skin])
		assert_almost_eq(got.x, want.x, 1e-6)
		assert_almost_eq(got.left, want.left, 1e-6)
	for bad: Dictionary in [{"id": 0}, {"x": "1"}, {"left": null}, {"skin": 999}]:
		var broken: Dictionary = raw.duplicate(true)
		broken.corpses[0].merge(bad, true)
		assert_null(Wire.to_snapshot(broken), str(bad))
	raw.corpses = 3
	assert_null(Wire.to_snapshot(raw))
	var e: Dictionary = {"type": "absorb", "by": 2, "corpse": 5, "healed": 0, "from": [1.0, 2.0, 3.0]}
	assert_eq(Wire.from_event(Wire.to_event(e)), e)
	for key: String in e:
		var less: Dictionary = e.duplicate()
		less.erase(key)
		assert_null(Wire.to_event(less), key)
	assert_has(WireVersion.marks(), "corpse")


func test_オンラインでも_全員に同じ体が見え_吸収した参加者の弾が満タンになる() -> void:
	var rooms: Dictionary = {}
	var host: HostSession = HostSession.new("親", 0, FakeNetwork.new(rooms), SeededRandom.new(5))
	_world = host._world
	var plays: Array[Play] = [_join(host)]
	for name: String in ["参加者", "3人目"]:
		plays.append(_join(GuestSession.new(name, FakeNetwork.CODE, FakeNetwork.new(rooms))))
		_step(plays, 20)
	var guest: Play = plays[1]
	var victim: Fighter = _world.players[3]
	_kill(_world.players[1], victim)
	victim.respawn_at = INF
	_step(plays, 50)
	for play: Play in plays:
		var shown: Array[Snapshot.CorpseView] = play.buffer.latest().corpses
		assert_eq(shown.size(), 1)
		assert_almost_eq(shown[0].x, victim.x, 0.001)
		assert_almost_eq(shown[0].left, _world.corpses.all[0].left, 0.2)
	for clone: Fighter in _world.clones_of(3):
		_world.players.erase(clone.id)
	var sucked: Array = []
	for play: Play in plays:
		play.event_happened.connect(func(e: GameEvent) -> void:
			if e.kind == GameEvent.Kind.ABSORB:
				sucked.append([e.by, e.healed]))
	_world.players[2].hp = 20
	guest.weapon.ammo = 4
	_world.players[2].weapon.ammo = 4
	guest.body = PlayerBody.at(victim.x, victim.y, victim.z)
	_step(plays, 20)
	assert_eq(sucked, [[2, Corpse.HEAL], [2, Corpse.HEAL], [2, Corpse.HEAL]], "全員に、だれが吸収したかが届く")
	assert_eq([guest.hp, guest.weapon.ammo, _world.players[2].weapon.ammo], [20 + Corpse.HEAL, Rules.MAGAZINE, Rules.MAGAZINE])
	for play: Play in plays:
		assert_eq(play.buffer.latest().corpses.size(), 0)
	for network: FakeNetwork in rooms.values():
		network._links.clear()


## 知らせが1往復する間に2体を吸収し、1体目の知らせと2体目の知らせの間に全弾を撃つ。
func test_参加者が続けて吸収して間に全弾を撃っても_弾の数がずれない() -> void:
	var rooms: Dictionary = {}
	var host: HostSession = HostSession.new("親", 0, FakeNetwork.new(rooms), SeededRandom.new(5))
	_world = host._world
	var network: FakeNetwork = FakeNetwork.new(rooms)
	var plays: Array[Play] = [_join(host), _join(GuestSession.new("参加者", FakeNetwork.CODE, network))]
	_step(plays, 20)
	var guest: Play = plays[1]
	var p: Fighter = _world.players[2]
	p.hp = 20
	p.weapon.ammo = 2
	guest.weapon.ammo = 2
	var firsts: int = 0
	network.silent = true # 知らせは、参加者の手元に届く前でたまる
	for i: int in 2:
		var corpse: Corpse = Corpse.of(p)
		corpse.id = 100 + i
		corpse.age = Corpse.READY
		_world.corpses.all.append(corpse)
		for frame: int in 10:
			host.tick(DT)
		if i == 0:
			firsts = network._queue.size()
	assert_eq([p.hp, p.fills_owed], [20 + Corpse.HEAL * 2, 2])
	var due: Array[Callable] = network._queue.duplicate()
	network._queue.clear()
	for i: int in due.size():
		if i == firsts: # 1体目の知らせだけが届いた
			assert_eq(guest.weapon.ammo, Rules.MAGAZINE)
			guest.controls.scoping = true
			guest._shoot()
			assert_eq([guest.weapon.ammo, guest.weapon.reloading], [0, true])
		due[i].call()
	host.tick(DT)
	assert_eq([guest.weapon.ammo, guest.weapon.reloading], [Rules.MAGAZINE, false])
	assert_eq([p.weapon.ammo, p.weapon.reloading, p.fills_owed], [Rules.MAGAZINE, false, 0])
	_world.take_events()
	p.weapon.credit = 1.0
	assert_true(_world.fire(p, 0.0, 0.0, _world.time, false), "すぐ次が撃てる")
	p.weapon.ammo = 5
	_world.refill(p.id, p.life)
	assert_eq(p.weapon.ammo, 5, "吸収した回数より多くは込められない")
	for each: FakeNetwork in rooms.values():
		each._links.clear()


func _join(session: Session) -> Play:
	session.open()
	session.wait(DT)
	return Play.new(session)


func _step(plays: Array[Play], frames: int) -> void:
	for i: int in frames:
		_time += DT
		for play: Play in plays:
			if play.session.my_id == 0:
				play.session.wait(DT)
			else:
				play.tick(DT, _time)


# ---- 見た目と表示 ----

func _view(left: float) -> Snapshot.CorpseView:
	var c: Snapshot.CorpseView = Snapshot.CorpseView.new()
	c.id = 7
	c.x = X
	c.z = Z
	c.left = left
	return c


func test_消える前だけ薄くなる() -> void:
	assert_eq(CorpseFigure.opacity_at(Corpse.FADE), 1.0)
	assert_lt(CorpseFigure.opacity_at(Corpse.FADE - 0.3), 0.9)
	assert_lt(CorpseFigure.opacity_at(0.1), 0.2)


func test_どこで倒れても_横たわる体は壁に埋まらない向きになる() -> void:
	for i: int in range(0, Arena.waypoints.size(), 3):
		var c: Snapshot.CorpseView = _view(10.0)
		c.x = Arena.waypoints[i]
		c.y = Arena.waypoints[i + 1]
		c.z = Arena.waypoints[i + 2]
		var figure: CorpseFigure = autofree(CorpseFigure.new(c))
		var head: Vector3 = figure.transform * (figure._body.transform * Vector3(0.0, 1.7, 0.0))
		assert_almost_eq(head.y, c.y + Avatar.TORSO.z / 2.0, 0.01, "寝ている")
		var way: Vector3 = Vector3(head.x - c.x, 0.0, head.z - c.z)
		var far: float = BodyPhysics.ray_map(PackedFloat64Array([c.x, c.y + 0.3, c.z]), PackedFloat64Array([way.x, 0.0, way.z]), 1.0)
		assert_eq(far, 1.0, str(Vector3(c.x, c.y, c.z)))


func test_吸収された体は_吸い込まれて消え_遅れて届いた様子では戻らない() -> void:
	var figures: CorpseFigures = add_child_autofree(CorpseFigures.new())
	figures.show_all([_view(10.0)], Vector3.ZERO, false)
	assert_eq(figures.get_child_count(), 1)
	var e: GameEvent = GameEvent.new(GameEvent.Kind.ABSORB)
	e.by = 2
	e.corpse = 7
	figures.absorb(e)
	figures.show_all([_view(9.9)], Vector3.ZERO, false)
	assert_eq(figures._shown.size(), 0)
	var to: Vector3 = Vector3(X + 1.0, 1.0, Z)
	figures.advance(CorpseFigure.SUCK_SECONDS * 0.9, func(_id: int) -> Vector3: return to)
	assert_lt((figures.get_child(0) as Node3D).position.distance_to(to), 0.6)
	figures.advance(CorpseFigure.SUCK_SECONDS, func(_id: int) -> Variant: return null)
	assert_eq(figures._sucked.size(), 0)


func test_自分が倒れている間は_視点のすぐそばの体を描かない() -> void:
	var figures: CorpseFigures = add_child_autofree(CorpseFigures.new())
	var eye: Vector3 = Vector3(X, 0.4, Z)
	for fallen: bool in [true, false]:
		figures.show_all([_view(10.0)], eye, fallen)
		assert_eq(figures._shown[7].visible, not fallen)


func test_戻ったものが_体力の横と照準の下に少しの間だけ出る() -> void:
	var hud: Hud = add_child_autofree(Hud.new())
	var play: Play = Play.new(SoloSession.new("自分", 1, SeededRandom.new(1)))
	play.tick(DT, 0.0)
	hud.show_play(play, 0.0, DT)
	assert_false(hud._heal.visible or hud.absorb_note.visible)
	hud.show_absorb(30)
	hud.show_play(play, 0.0, DT)
	assert_true(hud._heal.visible and hud.absorb_note.visible)
	assert_eq(hud._heal.text, "+30")
	assert_string_contains(hud.absorb_note._text.text, "体力 +30")
	assert_string_contains(hud.absorb_note._text.text, "弾 満タン")
	hud.show_absorb(0)
	assert_false(hud.absorb_note._text.text.contains("体力"))
	hud.show_play(play, 0.0, maxf(Hud.HEAL_SECONDS, AbsorbNote.SECONDS))
	assert_false(hud._heal.visible or hud.absorb_note.visible)

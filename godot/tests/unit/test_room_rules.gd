extends GutTest
## 部屋のルールが、全員に同じように届いて効くか。決められるのが部屋を作った人だけか。

const DT: float = 1.0 / 60.0

var _rooms: Dictionary = {}


func after_each() -> void:
	RoomRules.new().apply()
	Arena.use(Arena.FIRST)
	for network: FakeNetwork in _rooms.values():
		network._links.clear() # 互いに持ち合っているので、放すと消える
	_rooms.clear()
	if FileAccess.file_exists(Settings.path):
		DirAccess.remove_absolute(Settings.path)


func _rules(changed: Dictionary) -> RoomRules:
	return RoomRules.from_dict(changed)


func _host(changed: Dictionary = {}) -> HostSession:
	var session: HostSession = HostSession.new("親", 0, FakeNetwork.new(_rooms), SeededRandom.new(1))
	session.listed = true
	session.set_room(_rules(changed))
	session.open()
	session.wait(DT)
	return session


func _guest() -> GuestSession:
	var session: GuestSession = GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(_rooms))
	session.open()
	return session


func _run(host: HostSession, guests: Array[GuestSession], frames: int = 6) -> void:
	for i: int in frames:
		host.tick(DT)
		for guest: GuestSession in guests:
			if guest.my_id == 0:
				guest.wait(DT)
			else:
				guest.tick(DT)


func _kill(world: GameWorld, by: Fighter, target: Fighter) -> void:
	target.guard_until = 0.0
	world._damage(by, target, false, 9999)


func test_初めは今までどおりのルール() -> void:
	var room: RoomRules = RoomRules.new()
	assert_true(room.to_dict().is_empty())
	assert_eq(room.minutes * 60.0, Tuning.usual("RoundClock.PLAY_SECONDS") as float)
	for key: String in RoomRules.KEYS:
		assert_has(RoomRules.choices(key), room.get(key), key)
		assert_true(RoomRules.CAPTIONS.has(key) and RoomRules.NOTES.has(key), key)


func test_送っても保存しても同じで_選べない値は既定になる() -> void:
	for key: String in RoomRules.KEYS:
		for choice: Variant in RoomRules.choices(key):
			var room: RoomRules = RoomRules.new().with(key, choice)
			assert_eq(RoomRules.from_dict(JSON.parse_string(JSON.stringify(room.to_dict()))).to_dict(), room.to_dict())
			var settings: Settings = Settings.new()
			settings.room = room
			settings.save()
			assert_eq(Settings.read().room.to_dict(), room.to_dict())
	for broken: Variant in [null, 5, "なし", [], {"clones": 0}, {"clones": "false"}, {"health": 3.0}, {"health": true}, {"health": NAN}, {"minutes": 0}, {"minutes": "5"},
			{"map": -1}, {"map": Arena.COUNT + 1}, {"知らない名前": 1}]:
		assert_true(_rules({} if not broken is Dictionary else broken).to_dict().is_empty(), str(broken))
		assert_true(RoomRules.from_dict(broken).to_dict().is_empty(), str(broken))


func test_分身なしでは_倒されても分身が出ず_途中で変えるとすぐに消える() -> void:
	for clones: bool in [false, true]:
		var session: SoloSession = SoloSession.new("自分", 2, SeededRandom.new(1))
		session.set_room(RoomRules.new().with("clones", clones))
		var world: GameWorld = session._world
		var me: Fighter = world.players[session.my_id]
		for bot: Fighter in world.players.values():
			if bot.bot:
				_kill(world, me, bot)
		_kill(world, me, me)
		session.tick(DT)
		var count: Callable = func() -> int: return world.players.values().filter(func(p: Fighter) -> bool: return p.owner != 0).size()
		assert_eq(count.call() > 0, clones)
		session.set_room(RoomRules.new().with("clones", false))
		assert_eq(count.call(), 0)


func test_吸収なしでは_体に触れても何も戻らず_体は残る() -> void:
	for absorb: bool in [false, true]:
		var session: SoloSession = SoloSession.new("自分", 1, SeededRandom.new(1))
		session.set_room(_rules({"absorb": absorb, "clones": false}))
		var world: GameWorld = session._world
		var me: Fighter = world.players[session.my_id]
		var bot: Fighter = world.players.values()[1]
		bot.x = me.x
		bot.z = me.z
		me.hp = 50
		_kill(world, me, bot)
		for i: int in 60:
			world.corpses.update(DT, [me], world.time)
		assert_eq([me.hp > 50, world.corpses.all.is_empty()], [absorb, absorb])


func test_懸賞金なしでは_1位にかからず_倒してもいつもの点() -> void:
	for offered: bool in [false, true]:
		var session: SoloSession = SoloSession.new("自分", 1, SeededRandom.new(1))
		session.set_room(_rules({"bounty": offered}))
		var world: GameWorld = session._world
		var me: Fighter = world.players[session.my_id]
		var first: Fighter = world.players.values()[1]
		first.kills = 5
		assert_eq(Bounty.shown(world.snapshot().players) == first.id, offered, "印")
		_kill(world, me, first)
		assert_eq(me.round_points(), Points.KILL + (Points.BOUNTY if offered else 0))


func test_体力を変えると_減っている割合を保って全員に効く() -> void:
	var session: SoloSession = SoloSession.new("自分", 1, SeededRandom.new(1))
	var full: int = Rules.MAX_HP
	var me: Fighter = session._world.players[session.my_id]
	me.hp = roundi(full * 0.5)
	session.set_room(_rules({"health": 2.0}))
	assert_eq([Rules.MAX_HP, me.hp, session._world.players.values()[1].hp], [full * 2, full, full * 2])
	session.set_room(_rules({"health": 0.5}))
	assert_eq([Rules.MAX_HP, me.hp], [roundi(full * 0.5), roundi(full * 0.25)])
	assert_false(Tuning.is_changed(), "デバッグの値で遊んでいることにはならない")


func test_体力の上限が下がっただけでは_撃たれた音は鳴らない() -> void:
	for late: bool in [false, true]: # 参加者には、合わせ直した体力が後から届く
		RoomRules.new().apply()
		var session: SoloSession = SoloSession.new("自分", 1, SeededRandom.new(1))
		var recorder: SoundRecorder = autofree(SoundRecorder.new())
		var ears: Soundscape = Soundscape.new(recorder)
		var play: Play = Play.new(session)
		play.alive = true
		play.hp = Rules.MAX_HP
		ears.own(play, 0.01)
		var full: int = Rules.MAX_HP
		_rules({"health": 0.5}).apply()
		if late:
			ears.own(play, 0.01)
		play.hp = roundi(full * 0.5)
		ears.own(play, 0.01)
		assert_false(_hurt_in(recorder), "合わせ直しただけ")
		play.hp -= 10
		ears.own(play, 0.01)
		assert_true(_hurt_in(recorder), "その後に撃たれたら鳴る")


func _hurt_in(recorder: SoundRecorder) -> bool:
	return recorder.heard.any(func(row: Array) -> bool: return row[1] == "hurt")


func test_ラウンドを短くしても_急には終わらない() -> void:
	var session: SoloSession = SoloSession.new("自分", 0, SeededRandom.new(1))
	var clock: RoundClock = session._world.clock
	session.set_room(_rules({"minutes": 10}))
	assert_eq(clock.left, 600.0)
	clock.left = 200.0
	session.set_room(_rules({"minutes": 3}))
	assert_eq(clock.left, RoundClock.SHORTENED_SECONDS)
	session.set_room(_rules({"minutes": 10}))
	assert_eq(clock.left, 200.0, "押し間違いを戻せば、残りも元に戻る")
	clock.left = 10.0
	session.set_room(_rules({"minutes": 3}))
	assert_eq(clock.left, 10.0, "もともと短ければ、そのまま")


func test_マップを決めると_投票をせずに_そのマップが続く() -> void:
	var session: SoloSession = SoloSession.new("自分", 0, SeededRandom.new(1))
	var world: GameWorld = session._world
	session.set_room(_rules({"map": 3}))
	assert_eq(world.map, Arena.FIRST, "途中のラウンドは、今のマップのまま")
	for number: int in [2, 3]:
		world.clock.left = DT
		session.tick(DT)
		assert_true(world.clock.resting)
		assert_almost_eq(world.clock.until_change(), RoundClock.RESULT_SECONDS, 0.01)
		world.clock.left = DT
		session.tick(DT)
		assert_eq([world.clock.number, world.clock.resting, world.clock.voting, world.map], [number, false, false, 3])
	assert_eq(RoundVote.reason(world.snapshot()), "ルールで決まっているマップです")
	session.set_room(_rules({}))
	for i: int in 2:
		world.clock.left = DT
		session.tick(DT)
	assert_true(world.clock.voting, "投票に戻る")
	session.set_room(_rules({"map": 2}))
	session.tick(DT)
	assert_eq([world.clock.voting, world.map], [false, 2], "投票の途中で決めると、すぐに始まる")


func test_ルールが_入ったときにも途中で変えたときにも_全員に届く() -> void:
	var host: HostSession = _host({"clones": false, "health": 2.0})
	var first: GuestSession = _guest()
	_run(host, [first])
	assert_eq(first.room.to_dict(), {"clones": false, "health": 2.0})
	var log_of: Callable = func(session: Session) -> Play: return Play.new(session)
	var plays: Array = [log_of.call(host), log_of.call(first)]
	assert_eq(plays[1].kill_log.texts(), PackedStringArray(["この部屋のルール: 分身 なし・体力 2倍"]), "入った人にだけ知らせる")
	assert_eq(plays[0].kill_log.texts(), PackedStringArray())
	RoomRules.new().apply() # 同じ画面の中で動かしているので、参加者の側だけで効くかを見る
	host.set_room(_rules({"health": 2.0, "minutes": 3}))
	RoomRules.new().apply()
	_run(host, [first], 2)
	assert_eq(first.room.to_dict(), {"health": 2.0, "minutes": 3})
	assert_eq(Rules.MAX_HP, (Tuning.usual("Rules.MAX_HP") as int) * 2)
	for play: Play in plays:
		assert_eq(play.kill_log.texts()[-1], "ルール変更: 分身 あり・ラウンド 3分")
	var late: GuestSession = _guest()
	_run(host, [first, late])
	assert_eq(late.room.to_dict(), host.room.to_dict(), "途中から入った人")


func test_変えられるのは_部屋を作った人だけ() -> void:
	var host: HostSession = _host({"clones": false})
	var guest: GuestSession = _guest()
	_run(host, [guest])
	guest.set_room(RoomRules.new())
	guest._network.send(guest._link, Wire.room(_rules({"health": 2.0}))) # 改造した画面から送っても
	guest._network.send(guest._link, {"type": "rules", "rules": {"Clone.LIMIT": 4}})
	_run(host, [guest])
	for session: Session in [host, guest]:
		assert_eq(session.room.to_dict(), {"clones": false})
	assert_eq([Clone.LIMIT, Rules.MAX_HP], [0, Tuning.usual("Rules.MAX_HP")])


func test_一覧で_いつもと違うルールが分かる() -> void:
	var host: HostSession = _host({"clones": false})
	host.tick(DT)
	var list: RoomList = RoomList.new(FakeNetwork.new(_rooms))
	var row: RoomBrowser.Row = RoomBrowser.Row.new()
	autofree(row)
	for step: Array in [[{"clones": false}, true, "ルール: 分身 なし"], [{"map": 2}, true, "ルール: マップ " + Arena.name_of(2)], [{}, false, "ルール: "]]:
		host.set_room(_rules(step[0]))
		host.tick(DT)
		list.update(DT)
		row.show_card(list.cards.values()[0])
		assert_eq([row.rules.visible, row.rules.text], [step[1], step[2]], "待たずに変わる")
	var other: Dictionary = Wire.card("ABC234", "親", 1, 1, RoundClock.new(), null, _rules({"clones": false}))
	assert_eq(Wire.to_card(other).room.to_dict(), {"clones": false})
	assert_true(Wire.to_card(other.merged({"version": "別の版"}, true)).room.to_dict().is_empty())
	assert_not_null(Wire.to_card(other.merged({"room": "壊れた"}, true)))


# ---- 画面 ----

func _main() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	main.make_network = func() -> Network: return FakeNetwork.new(_rooms)
	add_child_autofree(main)
	main.set_physics_process(false) # 時間はテストが進める
	return main


func _press(main: Main, key: String, choice: Variant) -> void:
	var buttons: Dictionary[Button, Variant] = main.menu.rules._lines[key].buttons
	(buttons.find_key(choice) as Button).pressed.emit()


func _shown(main: Main) -> String:
	return main.menu._page_buttons[Menu.Page.RULES].text


func test_始める前に選んだルールで始まり_途中でも変えられ_次も同じになる() -> void:
	var main: Main = _main()
	assert_eq(_shown(main), "標準")
	_press(main, "clones", false)
	_press(main, "map", 2)
	assert_eq(_shown(main), "分身 なし・マップ " + Arena.name_of(2))
	for begin: Callable in [main.start, main.create_room]:
		begin.call()
		await wait_process_frames(4)
		for i: int in 4:
			main._physics_process(DT)
		assert_eq([main.play.session.room.to_dict(), main.play.map, Clone.LIMIT], [{"clones": false, "map": 2}, 2, 0])
		_press(main, "health", 2.0)
		assert_eq(main.play.session.room.health, 2.0)
		_press(main, "health", 1.0)
		main.leave()
		assert_gt(Clone.LIMIT, 0, "終わった試合のルールは残らない")
	assert_eq(_shown(_main()), _shown(main), "次に開いたときも同じ")


func test_入った人には_今のルールを見せるだけで_出ると自分のルールに戻る() -> void:
	var main: Main = _main()
	_press(main, "minutes", 10)
	var host: HostSession = _host({"clones": false})
	main.menu.online.code = FakeNetwork.CODE
	main.join_room()
	await wait_process_frames(4)
	for i: int in 6:
		main._physics_process(DT)
		host.tick(DT)
	main.pause()
	main.menu.open_page(Menu.Page.RULES)
	assert_eq(_shown(main), "分身 なし")
	for key: String in RoomRules.KEYS:
		var line: RulesPage.Line = main.menu.rules._lines[key]
		assert_eq([line.grid.is_visible_in_tree(), line.value.is_visible_in_tree(), line.value.text], [false, true, RoomRules.name_of(key, host.room.get(key))])
	host.set_room(_rules({"absorb": false}))
	main._physics_process(DT)
	assert_eq(_shown(main), "体の吸収 なし", "開いたままでも、すぐに変わる")
	main.leave()
	assert_eq(_shown(main), "ラウンド 10分")
	assert_true(main.menu.rules._lines["clones"].grid.visible)

extends GutTest
## デバッグの画面で数値を変える仕組み。変えると計算に効く・既定に戻る・残る・取り出せる・部屋の全員に届く・開発者以外は開けないこと。

const DT: float = 1.0 / 60.0

var _rooms: Dictionary = {}


func before_each() -> void:
	_clean()


func after_each() -> void:
	for network: FakeNetwork in _rooms.values():
		network._links.clear() # 互いに持ち合っているので、放すと消える
	_rooms.clear()
	_clean()


func _clean() -> void:
	Tuning.apply({})
	if not _uses_test_folder(): # 手元で保存した設定は消さない
		return
	if FileAccess.file_exists(TuningStore.path):
		DirAccess.remove_absolute(TuningStore.path)


func _uses_test_folder() -> bool:
	return not TuningStore.path.begins_with("user://") and not Settings.path.begins_with("user://")


func test_保存先は_手元で遊ぶときと別になっている() -> void:
	assert_true(_uses_test_folder(), "tests/use_test_folder.gd が動いていません。.gutconfig.json の pre_run_script を確かめてください")


# ---- 数値の一覧 ----

## 画面で出せない既定の値や、同じ名前があると、既定に戻せなかったり、読み込みで別の値になったりする。
func test_どの数値も_既定が範囲と刻みに乗り_変えて戻せる() -> void:
	var seen: Dictionary = {}
	for item: Tuning.Item in Tuning.items():
		assert_false(seen.has(item.key), item.key)
		seen[item.key] = true
		assert_between(float(item.start), item.low, item.high, item.key)
		assert_almost_eq(snappedf(item.start - item.low, item.step), item.start - item.low, 1e-9, "%s の刻み" % item.key)
		for edge: float in [item.low, item.high]:
			Tuning.apply({item.key: edge})
			assert_almost_eq(float(item.now()), edge, 1e-9, item.key)
			assert_eq(typeof(item.now()), typeof(item.start), item.key)
		Tuning.apply({})
		assert_eq(item.now(), item.start, item.key)
	assert_gt(seen.size(), 50)
	assert_false(Tuning.is_changed())


func test_書き出して読み込むと_同じ値になる() -> void:
	Tuning.apply({"Rules.BODY_DAMAGE": 40, "Rules.SPRINT_SPEED": 7.5, "BotStrength.WEAK.aim_error": 0.07})
	var text: String = Tuning.to_text(Tuning.changed())
	var values: Dictionary = Tuning.changed()
	Tuning.apply({})
	Tuning.apply(Tuning.from_text(text).values)
	assert_eq(Tuning.changed(), values)
	assert_eq([Rules.BODY_DAMAGE, Rules.SPRINT_SPEED, BotStrength.of(BotStrength.Level.WEAK).aim_error], [40, 7.5, 0.07])


func test_おかしな値は_飛ばすか端に寄せる() -> void:
	for text: String in ["", "x", "[1]", "3", "{"]:
		assert_null(Tuning.from_text(text), text)
	var reading: Tuning.Reading = Tuning.from_text('{"Rules.MAX_HP": 99999, "Rules.JUMP_SPEED": -3, "Rules.RADIUS": 5, "Rules.GRAVITY": "弱い", "Rules.BODY_DAMAGE": 25, "Rules.HEAD_DAMAGE": 60.4}')
	assert_eq(reading.values, {"Rules.MAX_HP": 1000, "Rules.JUMP_SPEED": 0.0, "Rules.HEAD_DAMAGE": 60}, "既定と同じものは除く")
	assert_eq(Array(reading.limited), ["Rules.JUMP_SPEED", "Rules.MAX_HP"])
	assert_eq(Array(reading.skipped), ["Rules.GRAVITY", "Rules.RADIUS"])
	assert_true(Tuning.read({"Rules.MAX_HP": NAN, "Rules.GRAVITY": INF}).values.is_empty())


# ---- 試合に効く ----

func test_変えた数値が_威力と動きの計算に効く() -> void:
	Tuning.apply({"Rules.BODY_DAMAGE": 80, "Rules.SCOPED_HEAD_DAMAGE": 33, "Rules.FALLOFF_MIN": 1.0, "Rules.SPRINT_SPEED": 12.0, "Rules.JUMP_SPEED": 10.0})
	assert_eq(Rules.bullet_damage(false, 100.0, false), 80, "離れても下がらない")
	assert_eq(Rules.bullet_damage(true, 0.0, true), 33)
	Arena.use(Arena.FIRST)
	var body: PlayerBody = PlayerBody.at(-21.0, 0.0, 28.0)
	var input: MoveInput = MoveInput.new()
	input.forward = 1.0
	input.yaw = -PI / 2.0
	for i: int in 10:
		body.step(input, DT)
	assert_almost_eq(body.x, -21.0 + 12.0 / 6.0, 0.01, "歩く速さ")
	input.jump = true
	body.step(input, DT)
	assert_almost_eq(body.vy, 10.0 - Rules.GRAVITY * DT, 1e-6, "ジャンプ")


func _solo(bots: int = 1) -> SoloSession:
	return SoloSession.new("自分", bots, SeededRandom.new(1))


func test_試合の途中で変えても_すぐに効く() -> void:
	var session: SoloSession = _solo()
	var play: Play = Play.new(session)
	play.tick(DT, DT)
	var world: GameWorld = session._world
	var me: Fighter = world.players[1]
	var bot: Fighter = world.players[2]
	me.hp = 50
	bot.alive = false
	bot.respawn_at = world.time + 3.0
	me.guard_until = world.time + 5.0
	me.skill_ready_at = world.time + 12.0
	play.skill_wait = 12.0
	play.body.blink_wait = 2.0
	session.change_rules({"Rules.MAX_HP": 300, "Rules.RESPAWN_DELAY": 1.0, "Rules.GUARD_TIME": 0.5, "Rules.SCAN_INTERVAL": 4.0,
		"Rules.BLINK_INTERVAL": 0.5, "Rules.MAGAZINE": 5})
	assert_eq(me.hp, 150, "割合を保つ")
	assert_almost_eq(bot.respawn_at - world.time, 1.0, 1e-6)
	assert_almost_eq(world.guard_left(me), 0.5, 1e-6)
	assert_almost_eq(me.skill_ready_at - world.time, 4.0, 1e-6)
	assert_eq([play.skill_wait, play.body.blink_wait, play.weapon.ammo, me.weapon.ammo], [4.0, 0.5, 5, 5])
	session.change_rules({})
	assert_eq(me.hp, 50)


func test_体力の割合は_少しずつ変えても一度に変えても同じ() -> void:
	var session: SoloSession = _solo(0)
	var me: Fighter = session._world.players[1]
	me.hp = 30
	for hp: int in range(101, 201):
		session.change_rules({"Rules.MAX_HP": hp})
	assert_eq(me.hp, 60)
	for hp: int in [1, 3, 1000]:
		session.change_rules({"Rules.MAX_HP": hp})
	assert_eq(me.hp, 300)
	session.change_rules({})
	assert_eq(me.hp, 30)
	session.change_rules({"Rules.MAX_HP": 200})
	me.hp -= 20 # 撃たれたら、そこからの割合になる
	session.change_rules({})
	assert_eq(me.hp, 20)
	session.change_rules({"Rules.MAX_HP": 1})
	session._world._spawn(me) # 復活したら満タン
	session.change_rules({})
	assert_eq(me.hp, 100)


func test_体力の上限を下げても_撃たれた表示は出ない() -> void:
	var session: SoloSession = _solo()
	var play: Play = Play.new(session)
	play.tick(DT, DT)
	watch_signals(play)
	session.change_rules({"Rules.MAX_HP": 50})
	for i: int in 5:
		play.tick(DT, (i + 2) * DT)
	assert_eq(play.hp, 50)
	assert_signal_not_emitted(play, "hurt")
	var world: GameWorld = session._world
	world._damage(world.players[2], world.players[1], false, 10)
	play.tick(DT, 7 * DT)
	assert_signal_emit_count(play, "hurt", 1, "撃たれたら出る")


func test_ラウンドの長さは_過ぎた時間を残して変わる() -> void:
	var session: SoloSession = _solo(0)
	session._world.clock.advance(100.0)
	session.change_rules({"RoundClock.PLAY_SECONDS": 200, "RoundClock.RESULT_SECONDS": 3})
	assert_almost_eq(session._world.clock.left, 100.0, 1e-6)
	session.change_rules({"RoundClock.PLAY_SECONDS": 50, "RoundClock.RESULT_SECONDS": 3})
	session._world.clock.advance(DT)
	assert_true(session._world.clock.resting, "もう過ぎていれば、すぐ終わる")
	assert_eq(session._world.clock.left, 3.0)
	session._world.clock.advance(3.0)
	session._world.clock.advance(RoundClock.VOTE_SECONDS) # 結果の後に、次のマップの投票がある
	assert_eq(session._world.clock.left, 50.0, "次のラウンドも新しい長さ")


func test_ボットの数と分身の上限は_その場で増減する() -> void:
	var session: SoloSession = _solo(2)
	var world: GameWorld = session._world
	var count: Callable = func() -> int: return world.players.values().filter(func(p: Fighter) -> bool: return p.bot and p.owner == 0).size()
	session.change_rules({"Rules.MAX_HP": 50})
	assert_eq(count.call(), 2, "ボットの数を変えなければ、そのまま")
	session.change_rules({"Rules.SOLO_BOTS": 5})
	assert_eq(count.call(), 5)
	var names: Array = world.players.values().map(func(p: Fighter) -> String: return p.name)
	assert_eq(names, ["自分", "ボット1", "ボット2", "ボット3", "ボット4", "ボット5"])
	var me: Fighter = world.players[1]
	world._add_clones(me, Pose.of(me, 0.0, 0.0, 1), 4)
	var newest: int = world.clones_of(1)[-1].id
	session.change_rules({"Rules.SOLO_BOTS": 0, "Clone.LIMIT": 1})
	assert_eq([count.call(), world.clones_of(1).size(), world.clones_of(1)[0].id], [0, 1, newest])


# ---- 部屋 ----

func _host() -> HostSession:
	return HostSession.new("親", 0, FakeNetwork.new(_rooms), SeededRandom.new(1))


## 部屋を作り、参加者を1人入れる。同じ数値を共有してしまうので、参加者に届くかは、数値を既定に戻してから知らせを読ませて見る。
func _pair() -> Array[Session]:
	var host: HostSession = _host()
	host.open()
	host.wait(DT)
	var guest: GuestSession = GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(_rooms))
	guest.open()
	for i: int in 3:
		guest.wait(DT)
		host.tick(DT)
	return [host, guest]


func test_数値を変えた部屋に入ると_同じ数値になる() -> void:
	Tuning.apply({"Rules.BODY_DAMAGE": 70})
	var host: HostSession = _host()
	host.open()
	host.wait(DT)
	var guest: GuestSession = GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(_rooms))
	guest.open()
	guest.wait(DT)
	host.tick(DT) # 入室の返事を送ったところ
	Tuning.apply({"Rules.MAX_HP": 5}) # 参加者が自分で決めていた数値
	assert_eq(guest.my_id, 0)
	guest.wait(DT)
	assert_ne(guest.my_id, 0)
	assert_eq(Tuning.changed(), {"Rules.BODY_DAMAGE": 70}, "自分の数値は残らない")


func test_試合の途中の変更が_参加者に届く() -> void:
	var pair: Array[Session] = _pair()
	watch_signals(pair[1])
	for hp: int in [150, 200, 250]: # つまみを動かしている間
		pair[0].change_rules({"Rules.MAX_HP": hp})
		pair[0].tick(DT)
		assert_eq(Rules.MAX_HP, 150, "続けて変えた分は、部屋の親でも、配るときまで効かない")
	Tuning.apply({})
	pair[1].tick(DT)
	assert_eq(Tuning.changed(), {"Rules.MAX_HP": 150}, "続けて変えても、送りすぎない")
	for i: int in 10:
		pair[0].tick(DT)
	Tuning.apply({})
	pair[1].tick(DT)
	assert_eq(Tuning.changed(), {"Rules.MAX_HP": 250}, "最後の値は必ず届く")
	assert_signal_emit_count(pair[1], "rules_changed", 2)


## 部屋の親の判定と参加者の画面で、残りの弾が同じ。間の数値を親だけが使うと、参加者は弾があるつもりで撃っても出ない。
func test_弾の数を続けて変えても_参加者と残りの弾がずれない() -> void:
	var pair: Array[Session] = _pair()
	var play: Play = Play.new(pair[1])
	var weapon: Weapon = (pair[0] as HostSession)._world.players[pair[1].my_id].weapon
	pair[0].change_rules({"Rules.MAGAZINE": 20})
	for magazine: int in [12, 1, 12]:
		pair[0].change_rules({"Rules.MAGAZINE": magazine})
	for i: int in 10:
		pair[0].tick(DT)
		play.tick(DT, i * DT)
	assert_eq([Rules.MAGAZINE, weapon.ammo, play.weapon.ammo], [12, 12, 12])
	for magazine: int in [1, 12]: # 間を空けて変えたら、どちらも途中の数まで減る
		pair[0].change_rules({"Rules.MAGAZINE": magazine})
		for i: int in 10:
			pair[0].tick(DT)
			play.tick(DT, i * DT)
	assert_eq([Rules.MAGAZINE, weapon.ammo, play.weapon.ammo], [12, 1, 1])


func test_参加者は変えられず_送っても部屋の親は受け取らない() -> void:
	var pair: Array[Session] = _pair()
	pair[1].change_rules({"Rules.MAX_HP": 1})
	assert_false(Tuning.is_changed())
	(pair[1] as GuestSession)._network.send(1, Wire.rules({"Rules.MAX_HP": 1}))
	pair[0].tick(DT)
	assert_false(Tuning.is_changed())
	assert_null(Wire.parse_guest(Wire.rules({"Rules.MAX_HP": 1})))


func test_部屋の親からの壊れた数値は使わない() -> void:
	for raw: Variant in [null, 3.0, [], "x", {"Rules.MAX_HP": "x"}, {"Rules.RADIUS": 3.0}]:
		assert_eq(Wire.to_rules({"type": "rules", "rules": raw}), {}, str(raw))
	assert_eq(Wire.to_rules({"type": "welcome"}), {}, "欄がなければ、すべて既定")


## ボットと分身をいちばん多くしても、1つの知らせが上限(超えると接続が切れる)を超えない。
func test_数をいちばん多くしても_知らせが上限に収まる() -> void:
	Tuning.apply({"Clone.LIMIT": 99, "Rules.ROOM_BOTS": 99, "Rules.PELLETS_MAX": 99})
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	for i: int in Rules.MAX_HUMANS + Rules.ROOM_BOTS:
		world.add("ながいなまえの人%d" % i, i >= Rules.MAX_HUMANS)
	for p: Fighter in world.players.values():
		world._add_clones(p, Pose.of(p, 0.0, 0.0, p.life), Clone.LIMIT)
	var events: Array[GameEvent] = []
	for p: Fighter in world.players.values():
		for kind: GameEvent.Kind in [GameEvent.Kind.SHOT, GameEvent.Kind.HIT]:
			var e: GameEvent = GameEvent.new(kind)
			e.by = p.id
			e.target = p.id % world.players.size() + 1
			e.from = PackedFloat64Array([p.x + world.random.next(), 1.6, p.z + world.random.next()])
			e.to = PackedFloat64Array([world.random.next() * 60.0, world.random.next(), world.random.next() * 60.0])
			if kind == GameEvent.Kind.SHOT:
				for n: int in Rules.PELLETS_MAX - 1:
					e.more.append(PackedFloat64Array([world.random.next() * 60.0, world.random.next() * 7.0, world.random.next() * 60.0]))
			else:
				e.hits = Rules.PELLETS_MAX
			events.append(e)
	var size: int = JSON.stringify(Wire.pack(Wire.state_of_match(world.snapshot(), events))).to_utf8_buffer().size()
	gut.p("%d体が一度に撃って当てた知らせは %d バイト" % [world.players.size(), size])
	assert_lt(size, FakeNetwork.TOO_BIG)
	var all: Dictionary = {}
	for item: Tuning.Item in Tuning.items():
		all[item.key] = item.low if item.low != item.start else item.high
	assert_lt(JSON.stringify(Wire.rules(Tuning.read(all).values)).to_utf8_buffer().size(), roundi(FakeNetwork.TOO_BIG / 2.0), "すべての数値を変えたとき")


# ---- 画面 ----

func _main(debug: bool) -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	main.debug = debug
	main.make_network = func() -> Network: return FakeNetwork.new(_rooms)
	add_child_autofree(main)
	main.set_physics_process(false) # 時間はテストが進める
	return main


func _press(main: Main, code: Key) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.physical_keycode = code
		event.pressed = pressed
		main._input(event)


func _row(main: Main, key: String) -> TuningPanel.Row:
	return main.tuning._rows.filter(func(r: TuningPanel.Row) -> bool: return r.item.key == key)[0]


func test_デバッグで開いていなければ_画面は開けず_保存した値も使わない() -> void:
	TuningStore.save({"Rules.MAX_HP": 5})
	var main: Main = _main(false)
	_press(main, KEY_F2)
	assert_null(main.tuning)
	assert_eq(Rules.MAX_HP, 100)
	main.start()
	await wait_process_frames(4)
	_press(main, KEY_F2)
	assert_null(main.tuning)
	assert_false(main.paused)
	main.leave()


func test_画面で変えると試合に効き_次に開いたときも残る() -> void:
	var main: Main = _main(true)
	main.start()
	await wait_process_frames(4)
	main._physics_process(DT)
	_press(main, KEY_F2)
	assert_true(main.tuning.visible and main.paused and not main.menu.visible)
	main.tuning.show_page(3)
	_row(main, "Rules.MAX_HP").bar.value = 300
	assert_eq([Rules.MAX_HP, (main.play.session as SoloSession)._world.players[1].hp], [300, 300])
	assert_eq(_row(main, "Rules.MAX_HP").number.value, 300.0, "数の欄もそろう")
	_row(main, "Rules.BODY_DAMAGE").number.value = 60
	main._physics_process(DT)
	main._process(DT)
	assert_true(main.hud._tuned.visible, "デバッグの値で遊んでいる印")
	_press(main, KEY_ESCAPE)
	assert_false(main.tuning.visible or main.paused or main.menu.visible, "閉じると、そのまま続きを遊べる")
	main.leave()
	assert_eq(Rules.MAX_HP, 300, "試合が終わっても残る")
	var again: Main = _main(true)
	assert_eq([Rules.MAX_HP, Rules.BODY_DAMAGE], [300, 60], "次に開いたとき")
	_press(again, KEY_F2)
	_row(again, "Rules.MAX_HP").reset.pressed.emit()
	assert_eq([Rules.MAX_HP, Rules.BODY_DAMAGE], [100, 60], "1つだけ既定に戻す")
	again.tuning._reset_all.pressed.emit()
	assert_false(Tuning.is_changed(), "全部を既定に戻す")
	assert_true(TuningStore.read().is_empty())


func test_保存しないで試すと_次に開いたときは前の値() -> void:
	TuningStore.save({"Rules.MAX_HP": 200})
	var main: Main = _main(true)
	main.tuning._saving.button_pressed = false
	_row(main, "Rules.MAX_HP").bar.value = 300
	assert_eq(Rules.MAX_HP, 300)
	_main(true)
	assert_eq(Rules.MAX_HP, 200)
	Tuning.apply({"Rules.MAX_HP": 300})
	main.tuning._saving.button_pressed = true
	assert_eq(TuningStore.read(), {"Rules.MAX_HP": 300}, "もう一度入れると、今の値を残す")


func test_画面から書き出して読み込める() -> void:
	var main: Main = _main(true)
	main._on_change_wanted({"Rules.SPRINT_SPEED": 12.0})
	main.tuning._toggle_exchange()
	var text: String = main.tuning._sheet.text
	assert_eq(JSON.parse_string(text), {"Rules.SPRINT_SPEED": 12.0})
	main._on_change_wanted({})
	main.tuning._sheet.text = "こわれた文字"
	main.tuning._load.pressed.emit()
	assert_string_contains(main.tuning._message.text, "読み込めません")
	assert_eq(Rules.SPRINT_SPEED, 9.0)
	main.tuning._sheet.text = text
	main.tuning._load.pressed.emit()
	assert_eq(Rules.SPRINT_SPEED, 12.0)


func test_参加者の画面では見るだけで_出ると自分の値に戻る() -> void:
	Tuning.apply({"Rules.MAX_HP": 250})
	var host: HostSession = _host()
	host.open()
	host.wait(DT)
	TuningStore.save({"Rules.MAX_HP": 50})
	var main: Main = _main(true)
	Tuning.apply({"Rules.MAX_HP": 250}) # 同じ数値を共有しているので、親の分に戻す
	main.menu.online.code = FakeNetwork.CODE
	main.join_room()
	await wait_process_frames(4)
	for i: int in 5:
		main._physics_process(DT)
		host.tick(DT)
	assert_not_null(main.play)
	main._process(DT)
	assert_true(main.hud._tuned.visible, "参加者にも印が出る")
	_press(main, KEY_F2)
	var row: TuningPanel.Row = _row(main, "Rules.MAX_HP")
	assert_true(main.tuning._rule.visible)
	assert_eq([row.bar.value, row.bar.editable, row.number.editable, row.reset.disabled, main.tuning._load.disabled, main.tuning._reset_all.visible], [250.0, false, false, true, true, false])
	main._on_change_wanted({"Rules.MAX_HP": 1})
	assert_eq(Rules.MAX_HP, 250)
	assert_eq(TuningStore.read(), {"Rules.MAX_HP": 50}, "自分の保存は変わらない")
	host.change_rules({"Rules.MAX_HP": 400})
	for i: int in 10:
		host.tick(DT)
		main._physics_process(DT)
	assert_eq(row.bar.value, 400.0, "開いている間に親が変えても、見えている値が変わる")
	main.leave()
	assert_eq(Rules.MAX_HP, 50)
	assert_false(main.tuning.read_only)


## 狭い窓でも、どの数値の操作も板の幅に収まる。
func test_小さい窓でも_操作が板の幅に収まる() -> void:
	var window: SubViewport = SubViewport.new()
	add_child_autofree(window)
	var panel: TuningPanel = TuningPanel.new()
	window.add_child(panel)
	panel.visible = true
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(800, 450), Vector2i(480, 320)]:
		window.size = size
		for page: int in panel._pages.size():
			panel.show_page(page)
			await wait_process_frames(2)
			var frame: Rect2 = panel._scroll.get_global_rect().grow(1.0)
			assert_true(Rect2(Vector2.ZERO, size).encloses(panel._scroll.get_global_rect()), "%s: 板が窓に収まる" % size)
			for row: TuningPanel.Row in panel._rows:
				if row.bar.is_visible_in_tree():
					for part: Control in [row.label, row.bar, row.number, row.reset]:
						var at: Rect2 = part.get_global_rect()
						assert_true(at.position.x >= frame.position.x and at.end.x <= frame.end.x, "%s: %s" % [size, row.item.key])

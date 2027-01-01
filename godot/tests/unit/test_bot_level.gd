extends GutTest
## ボットの強さが、撃ち方・保存・画面・オンラインの部屋に届くかを確かめる。「中」が今までと同じ動きかは test_match.gd の試合まるごとが確かめる。

const DT: float = 1.0 / 60.0
const WEAK: BotStrength.Level = BotStrength.Level.WEAK
const NORMAL: BotStrength.Level = BotStrength.Level.NORMAL
const STRONG: BotStrength.Level = BotStrength.Level.STRONG

var _saved: Settings
var _rooms: Dictionary = {}


func before_each() -> void:
	_saved = Settings.read()
	Settings.new().save() # 初めて開いたときの設定から始める


func after_each() -> void:
	_saved.save()
	for network: FakeNetwork in _rooms.values():
		network._links.clear() # 互いに持ち合っているので、放すと消える
	_rooms.clear()


func _open() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	main.make_network = func() -> Network: return FakeNetwork.new(_rooms)
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false) # 時間はテストが進める
	return main


## タイトル(0)か一時停止(1)の「弱」「中」「強」を押す。
func _press(main: Main, text: String, at: int) -> void:
	var found: Array[Button] = []
	for button: Button in main.menu._title_level._buttons.keys() + main.menu.bots.level._buttons.keys():
		if button.text == text:
			found.append(button)
	assert_eq(found.size(), 2, "タイトルと一時停止の両方にある")
	found[at].button_pressed = not found[at].button_pressed
	found[at].pressed.emit()


func _chosen(main: Main) -> Array[String]:
	var names: Array[String] = []
	for button: Button in main.menu._title_level._buttons.keys() + main.menu.bots.level._buttons.keys():
		if button.button_pressed:
			names.append(button.text)
	return names


func _world(session: Session) -> GameWorld:
	return (session as SoloSession)._world


## 10m 先で立っている人をボットが見つけてから、[最初に撃つまでの秒、10秒間に撃った数、当たった割合]。10回の平均。
func _shooting(level: BotStrength.Level, strength: BotStrength = null) -> Array[float]:
	var first: float = 0.0
	var shots: int = 0
	var hits: int = 0
	for i: int in 10:
		var world: GameWorld = GameWorld.new(SeededRandom.new(i + 1))
		world.bot_level = level
		world.bots_use_skills = false # 通常の射撃だけを比べる
		var me: Fighter = world.add("人")
		var bot: Fighter = world.add("ボット", true, strength)
		for pair: Array in [[me, -5.0], [bot, 5.0]]:
			(pair[0] as Fighter).x = pair[1]
			(pair[0] as Fighter).z = -18.0
		var started: bool = false
		for frame: int in 600:
			me.hp = Rules.MAX_HP # 倒れて場所が変わらないようにする
			world.update(DT)
			for e: GameEvent in world.take_events():
				if e.kind == GameEvent.Kind.SHOT:
					shots += 1
					if not started:
						started = true
						first += world.time
				hits += int(e.kind == GameEvent.Kind.HIT)
	return [first / 10.0, shots / 10.0, float(hits) / shots]


func test_中は今までの数値で_初めも中() -> void:
	var strength: BotStrength = BotStrength.of(NORMAL)
	assert_eq([strength.reaction, strength.fire_rate, strength.aim_error], [0.5, 3.0, 0.07])
	assert_eq(BotStrength.DEFAULT, NORMAL)
	assert_eq(GameWorld.new().bot_level, NORMAL)
	assert_eq(_chosen(_open()), ["中", "中"] as Array[String])


func test_強いほど_早く撃ち始め_多く撃ち_よく当てる() -> void:
	var weak: Array[float] = _shooting(WEAK)
	var normal: Array[float] = _shooting(NORMAL)
	var strong: Array[float] = _shooting(STRONG)
	for pair: Array in [[weak, normal], [normal, strong]]:
		assert_gt(pair[0][0], pair[1][0] + 0.15, "撃ち始めるまでの秒")
		assert_lt(pair[0][1], pair[1][1] * 0.85, "撃つ数")
		assert_lt(pair[0][2], pair[1][2] - 0.1, "当たる割合")


func test_強さを個別に決めたボットは_試合の設定に従わない() -> void:
	var fixed: BotStrength = BotStrength.of(NORMAL)
	var normal: Array[float] = _shooting(NORMAL)
	for level: BotStrength.Level in [WEAK, STRONG]:
		assert_eq(_shooting(level, fixed), normal)
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	world.bot_level = STRONG
	var bot: Fighter = world.add("分身", true, fixed)
	world._spawn(bot)
	assert_eq(world.strength_of(bot), fixed, "復活しても変わらない")
	assert_eq(world.strength_of(world.add("ボット", true)), BotStrength.of(STRONG))


func test_選んだ強さは両方の画面に映り_次に開いても残る() -> void:
	var main: Main = _open()
	_press(main, "強", 0)
	assert_eq(_chosen(main), ["強", "強"] as Array[String])
	_press(main, "強", 1)
	assert_eq(_chosen(main), ["強", "強"] as Array[String], "もう一度押しても外れない")
	assert_eq(_chosen(_open()), ["強", "強"] as Array[String])
	_press(main, "弱", 1)
	assert_eq(_chosen(_open()), ["弱", "弱"] as Array[String])


func test_保存した値が無いか壊れていれば_中に戻る() -> void:
	for bad: Variant in ["", "abc", "WEAK", 0, 2, null, true]:
		assert_eq(Settings._bot_level(bad), NORMAL, str(bad))
	var file: ConfigFile = ConfigFile.new()
	file.set_value("player", "name", "テスト")
	file.save(Settings.path)
	assert_eq(Settings.read().bot_level, NORMAL, "強さを保存する前の設定")
	assert_eq(Settings.read().player_name, "テスト")


func test_1人用では選んだ強さで始まり_一時停止で変えるとすぐ効く() -> void:
	var main: Main = _open()
	_press(main, "弱", 0)
	main.start()
	await wait_process_frames(4)
	main._physics_process(DT)
	var world: GameWorld = _world(main.play.session)
	assert_eq(world.bot_level, WEAK)
	assert_false(main.menu.bots._rule.visible)
	main.pause()
	_press(main, "強", 1)
	for p: Fighter in world.players.values():
		if p.bot:
			assert_eq(world.strength_of(p), BotStrength.of(STRONG))
	main.leave()


func test_オンラインでは_部屋を作った人の設定だけで決まる() -> void:
	var host: Main = _open()
	_press(host, "強", 0)
	host.menu.online._with_bots.button_pressed = true
	host.create_room()
	await wait_process_frames(4)
	host._physics_process(DT)
	host._physics_process(DT)
	var world: GameWorld = _world(host.play.session)
	assert_eq(world.bot_level, STRONG)
	assert_false(host.menu.bots._rule.visible, "作った人には断りを出さない")
	var guest: Main = _open()
	_press(guest, "弱", 0)
	guest.menu.online.code = FakeNetwork.CODE
	guest.join_room()
	await wait_process_frames(4)
	for i: int in 5:
		guest._physics_process(DT)
		host._physics_process(DT)
	assert_not_null(guest.play, "部屋に入れた")
	guest.pause()
	assert_true(guest.menu.bots._rule.visible, "参加者には、部屋の決まりを伝える")
	_press(guest, "中", 1)
	for i: int in 5:
		guest._physics_process(DT)
		host._physics_process(DT)
	assert_eq(world.bot_level, STRONG, "参加者が変えても変わらない")
	_press(host, "弱", 1)
	assert_eq(world.bot_level, WEAK, "作った人が変えると変わる")
	guest.leave()
	host.leave()

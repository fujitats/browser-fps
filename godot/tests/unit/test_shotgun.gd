extends GutTest
## ショットガン。威力と、離れたときの減り方、近いほど多く当たること、右クリックの短い押しと長押しの区別。

const DT: float = 1.0 / 60.0

var _world: GameWorld
var _shooter: Fighter
var _target: Fighter
var _main: Main
var _time: float = 0.0


func before_each() -> void:
	Tuning.apply({})
	Arena.use(Arena.FIRST)
	_world = GameWorld.new(SeededRandom.new(5))
	_shooter = _world.add("撃つ人")
	_target = _world.add("相手")


func after_each() -> void:
	Tuning.apply({})


## far m 先の相手の、足元から height の所を ammo 発で撃つ。[撃った知らせ, 当たった知らせ(なければ null)] を返す。
func _shoot(far: float, height: float, shotgun: bool, ammo: int = Rules.MAGAZINE) -> Array[GameEvent]:
	for pair: Array in [[_shooter, -20.5], [_target, -20.5 + far]]:
		var p: Fighter = pair[0]
		p.x = pair[1]
		p.y = 0.0
		p.z = -18.0
	_world._history.clear()
	_shooter.weapon.refill()
	_shooter.weapon.ammo = ammo
	_target.hp = Rules.MAX_HP * 10
	_world.take_events()
	assert_true(_world.fire(_shooter, -PI / 2.0, atan2(height - Rules.EYE, far), _world.time, not shotgun, shotgun))
	var events: Array[GameEvent] = _world.take_events()
	return [events[0], events[1] if events.size() > 1 else null]


## 決めた威力を数で確かめる。弾1発の、頭以外と頭。
func test_威力の値() -> void:
	for row: Array in [[0.0, 10, 20], [5.0, 9, 19], [10.0, 8, 16], [15.0, 6, 12], [20.0, 4, 8], [25.0, 2, 4], [30.0, 0, 0], [100.0, 0, 0]]:
		assert_eq([Shotgun.bullet_damage(false, row[0]), Shotgun.bullet_damage(true, row[0])], [row[1], row[2]], "%s m" % row[0])


func test_減る割合は_同じ距離の通常の射撃の2倍() -> void:
	Tuning.apply({"Rules.BODY_DAMAGE": 200, "Shotgun.BODY_DAMAGE": 100}) # 丸めの分を小さくする
	for far: float in [2.0, 5.0, 10.0, 15.0, 20.0, 25.0, 28.0]:
		var normal: float = 1.0 - Rules.bullet_damage(false, far, false) / 200.0
		assert_almost_eq(1.0 - Shotgun.bullet_damage(false, far) / 100.0, normal * 2.0, 0.011, "%s m" % far)


func test_全部当たった合計は_弾1発の威力に_残りの弾の数を掛けたもの() -> void:
	for height: float in [1.0, 1.6]: # 胴と頭
		for ammo: int in range(1, Rules.MAGAZINE + 1):
			for i: int in 5:
				var hit: GameEvent = _shoot(1.5, height, true, ammo)[1]
				var head: bool = height > Rules.NECK
				assert_eq([hit.hits, hit.amount, hit.head], [Shotgun.PELLETS, ammo * Shotgun.bullet_damage(head, 1.5), head], "高さ %s、残り %d 発" % [height, ammo])


func test_残りの弾をすべて使い_散弾の行き先を全部知らせる() -> void:
	var shot: GameEvent = _shoot(5.0, 1.0, true, 7)[0]
	assert_eq([shot.shotgun, shot.scoped, shot.bullets, shot.more.size()], [true, false, 7, Shotgun.PELLETS - 1])
	assert_eq(_shooter.weapon.ammo, 0)
	assert_false(_world.fire(_shooter, 0.0, 0.0, _world.time, false, true), "弾がなければ撃てない")


func test_近いほど強く_遠いとばらけて弱い() -> void:
	var means: Array[float] = []
	for far: float in [3.0, 8.0, 15.0, 25.0]:
		var total: float = 0.0
		for i: int in 60:
			var hit: GameEvent = _shoot(far, 1.0, true)[1]
			total += hit.amount if hit != null else 0
		means.append(total / 60.0)
	gut.p("体の真ん中を狙ったときの平均: 3m %.0f、8m %.0f、15m %.0f、25m %.0f" % means)
	for i: int in 3:
		assert_gt(means[i], means[i + 1] * 1.1)
	assert_gt(means[0], 110.0)
	assert_lt(means[3], 10.0)


func test_知らせは通信しても変わらず_おかしなものは断る() -> void:
	var shot: GameEvent = _shoot(5.0, 1.0, true)[0]
	var back: GameEvent = Wire.to_event(Wire.from_event(shot))
	assert_eq([back.shotgun, back.scoped, back.bullets, back.more.size()], [true, false, Rules.MAGAZINE, Shotgun.PELLETS - 1])
	var pose: Pose = Pose.of(_shooter, 0.0, 0.0, 1)
	var sent: Dictionary = Wire.fire(pose, 1.0, false, true)
	assert_true(Wire.parse_guest(sent).shotgun)
	assert_false(Wire.parse_guest(Wire.fire(pose, 1.0, true)).shotgun)
	assert_null(Wire.parse_guest(sent.merged({"scoped": true}, true)), "スコープと両方にはならない")
	assert_null(Wire.parse_guest(sent.merged({"shotgun": 1}, true)))


# ---- 右クリックの短い押しと長押し ----

func _start() -> void:
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(_main)
	_main.start()
	await wait_process_frames(4)
	_main.set_physics_process(false) # 時間はテストが進める
	_main.holds_mouse = func() -> bool: return true
	_main.play = Play.new(SoloSession.new("テスト", 0, SeededRandom.new(1)))
	_main.play.shot.connect(_main._on_shot)
	_main.play.shotgun_fired.connect(_main._on_shotgun_fired)
	_run(2)
	watch_signals(_main.play)


func _run(frames: int) -> void:
	for i: int in frames:
		_time += DT
		_main.play.tick(DT, _time)


func _button(index: MouseButton, pressed: bool = true) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	_main._input(event)


func _fired() -> int:
	return get_signal_emit_count(_main.play, "shotgun_fired")


func test_短く押して離すと撃ち_スコープは一度も出ない() -> void:
	await _start()
	_button(MOUSE_BUTTON_RIGHT)
	for i: int in 9: # 0.15秒
		_run(1)
		assert_false(_main.play.controls.scoping)
	assert_eq(_fired(), 0, "離すまで撃たない")
	_button(MOUSE_BUTTON_RIGHT, false)
	assert_eq([_fired(), _main.play.weapon.ammo, _main.play.weapon.reloading], [1, 0, true], "撃った後は自動でリロードする")
	_run(5)
	_button(MOUSE_BUTTON_RIGHT)
	_button(MOUSE_BUTTON_RIGHT, false)
	_run(120)
	assert_eq([_fired(), _main.play.weapon.ammo], [1, Rules.MAGAZINE], "リロード中の合図は、終わってから撃たない")


func test_押し続けるとスコープになり_離しても撃たない() -> void:
	await _start()
	_button(MOUSE_BUTTON_RIGHT)
	_run(ceili(Shotgun.HOLD / DT))
	assert_true(_main.play.controls.scoping)
	_run(30)
	_button(MOUSE_BUTTON_RIGHT, false)
	_run(30)
	assert_eq([_fired(), _main.play.controls.scoping, _main.play.weapon.ammo], [0, false, Rules.MAGAZINE])


func test_スコープに切り替わる前に左を押しても_待たずにスコープの一発になる() -> void:
	await _start()
	_button(MOUSE_BUTTON_RIGHT)
	_run(2)
	_button(MOUSE_BUTTON_LEFT)
	_run(1)
	assert_signal_emitted_with_parameters(_main.play, "shot", [true])
	_button(MOUSE_BUTTON_LEFT, false)
	_button(MOUSE_BUTTON_RIGHT, false)
	_run(5)
	assert_eq(_fired(), 0)


func test_連射の直後の短い押しも_取りこぼさない() -> void:
	await _start()
	_button(MOUSE_BUTTON_LEFT)
	_run(1)
	_button(MOUSE_BUTTON_RIGHT)
	_run(1)
	_button(MOUSE_BUTTON_RIGHT, false)
	assert_eq(_fired(), 0, "連射の間隔は守る")
	_run(ceili(Rules.FIRE_INTERVAL / DT))
	assert_eq(_fired(), 1)


func test_一時停止や復活をはさむと_離しても撃たない() -> void:
	await _start()
	_button(MOUSE_BUTTON_RIGHT)
	_main._release_all()
	_button(MOUSE_BUTTON_RIGHT, false)
	assert_eq(_fired(), 0)
	_button(MOUSE_BUTTON_RIGHT)
	_main.play.life = 0 # 次の知らせで、復活したことになる
	_run(4)
	_button(MOUSE_BUTTON_RIGHT, false)
	_run(20)
	assert_eq(_fired(), 0)


func test_撃てるようになるのを待つ間に一時停止すると_撃たない() -> void:
	await _start()
	_button(MOUSE_BUTTON_LEFT)
	_run(1)
	_button(MOUSE_BUTTON_LEFT, false)
	_button(MOUSE_BUTTON_RIGHT)
	_button(MOUSE_BUTTON_RIGHT, false)
	_main.pause()
	_run(ceili(Rules.FIRE_INTERVAL / DT) * 2)
	assert_eq([_fired(), _main.play.weapon.ammo], [0, Rules.MAGAZINE - 1])


func test_弾が残っていても_リロード中の合図は_終わってから撃たない() -> void:
	await _start()
	_button(MOUSE_BUTTON_LEFT)
	_run(1)
	_button(MOUSE_BUTTON_LEFT, false)
	_main.play.reload()
	_run(roundi((Rules.RELOAD_TIME - 0.1) / DT))
	assert_true(_main.play.weapon.reloading, "終わる少し前")
	_button(MOUSE_BUTTON_RIGHT)
	_button(MOUSE_BUTTON_RIGHT, false)
	_run(30)
	assert_eq([_fired(), _main.play.weapon.ammo, _main.play.weapon.reloading], [0, Rules.MAGAZINE, false])


# ---- ボット ----

func test_ボットのまとめ撃ちは_すぐ近くならショットガン_離れていればスコープの一発() -> void:
	for row: Array in [[4.0, true], [12.0, false]]:
		_world = GameWorld.new(SeededRandom.new(3))
		var me: Fighter = _world.add("人")
		var bot: Fighter = _world.add("ボット", true)
		var first: GameEvent = null
		for i: int in 60:
			me.hp = Rules.MAX_HP * 100
			for pair: Array in [[me, -row[0] / 2.0], [bot, row[0] / 2.0]]:
				(pair[0] as Fighter).x = pair[1]
				(pair[0] as Fighter).z = -18.0
			if i == 1:
				bot.brain._aim_left = DT / 2.0 # 構え終わる
			_world.update(DT)
			for e: GameEvent in _world.take_events():
				if e.kind == GameEvent.Kind.SHOT and first == null:
					first = e
		assert_eq([first.shotgun, first.scoped], [row[1], not row[1]], "%s m" % row[0])

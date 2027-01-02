extends GutTest
## 画面を開かずに本物の入口(main.tscn)を動かし、キーとマウスの入力で一通り遊べるかを確かめる。見た目は確かめない。

const DT: float = 1.0 / 60.0

var _main: Main


func before_each() -> void:
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(_main)
	_main.start()
	await wait_process_frames(4)
	_main.set_physics_process(false) # 時間はテストが進める
	_main.holds_mouse = func() -> bool: return true # 画面を開かずに動かすと、本当には固定できない
	# ボットに邪魔されないよう、相手を1人だけにした試合に差し替える
	_use(SoloSession.new("テスト", 1, SeededRandom.new(1)))


func _use(session: SoloSession) -> void:
	var play: Play = Play.new(session)
	play.event_happened.connect(_main._on_event)
	play.shot.connect(_main._on_shot)
	play.hurt.connect(_main._on_hurt)
	_main.play = play
	_run(2)
	_main._process(DT) # 最初の表示を済ませる。最初の表示では、前の命の弧を消す


var _time: float = 0.0


func _run(frames: int) -> void:
	for i: int in frames:
		_time += DT
		_main.play.tick(DT, _time)
		_drop_clones(_main.play.session._world)


## 分身が割り込むと、2人だけの場面を作れない。分身そのものは test_clone.gd で確かめる。
func _drop_clones(world: GameWorld) -> void:
	for p: Fighter in world.players.values():
		if p.owner != 0:
			world.players.erase(p.id)


func _key(code: Key, pressed: bool = true, location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.location = location
	event.pressed = pressed
	_main._input(event)


func _button(index: MouseButton, pressed: bool = true) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	_main._input(event)


func test_歩く_走る_滑る() -> void:
	var body: PlayerBody = _main.play.body
	var x: float = body.x
	var z: float = body.z
	_key(KEY_W)
	_run(10)
	assert_almost_eq(sqrt((body.x - x) ** 2 + (body.z - z) ** 2), 1.0, 0.01, "10フレームで1m歩く")
	_key(KEY_SHIFT)
	_run(5)
	assert_true(body.sprinting)
	_key(KEY_C)
	_run(2)
	assert_true(body.sliding)


func test_同じ操作のキーは_片方を離しても続く() -> void:
	var controls: Controls = _main.play.controls
	_key(KEY_C)
	_key(KEY_CTRL)
	_key(KEY_CTRL, false)
	assert_true(controls.crouch)
	_key(KEY_C, false)
	assert_false(controls.crouch)
	_key(KEY_SHIFT, true, KEY_LOCATION_LEFT)
	_key(KEY_SHIFT, true, KEY_LOCATION_RIGHT)
	_key(KEY_SHIFT, false, KEY_LOCATION_LEFT)
	assert_true(controls.sprint)
	_key(KEY_SHIFT, false, KEY_LOCATION_RIGHT)
	assert_false(controls.sprint)


func test_視点は真上と真下の手前で止まる() -> void:
	_main.play.look(0.5, 9.0)
	assert_eq(_main.play.pitch, Play.PITCH_LIMIT)
	_main.play.look(0.0, -9.0)
	assert_eq(_main.play.pitch, -Play.PITCH_LIMIT)


func test_跳んでブリンク() -> void:
	_key(KEY_SPACE)
	_run(2)
	assert_false(_main.play.body.on_ground)
	_key(KEY_SPACE, false)
	_run(10)
	_key(KEY_SPACE)
	_run(1)
	assert_gt(_main.play.body.blink_left, 0.0)


func test_連射すると散り_リロードできる() -> void:
	_button(MOUSE_BUTTON_LEFT)
	_run(60)
	assert_between(_main.play.weapon.ammo, 5, 8, "1秒で5発前後")
	assert_gt(_main.play.weapon.heat, 0.3)
	_button(MOUSE_BUTTON_LEFT, false)
	_key(KEY_R)
	assert_true(_main.play.weapon.reloading)
	_run(90)
	assert_eq(_main.play.weapon.ammo, Rules.MAGAZINE)


func test_スコープは全弾を使う() -> void:
	watch_signals(_main.play)
	_button(MOUSE_BUTTON_RIGHT)
	_button(MOUSE_BUTTON_LEFT)
	_run(1)
	assert_signal_emitted_with_parameters(_main.play, "shot", [true])
	assert_true(_main.play.weapon.reloading, "撃った後は自動でリロードする")
	assert_false(_main.play.controls.firing)


func test_サーチは12秒に1回() -> void:
	watch_signals(_main.play)
	_key(KEY_E)
	_run(1)
	assert_signal_emit_count(_main.play, "event_happened", 1)
	assert_almost_eq(_main.play.skill_wait, 12.0, 0.1)
	_key(KEY_E)
	_run(1)
	assert_signal_emit_count(_main.play, "event_happened", 1)


## 人数や向きを文字で出すと、得点の表と比べて分身がいると分かる。見つけた相手は影だけで見せる。
func test_サーチを使っても_影だけを見せ_文字は増えない() -> void:
	_run(2)
	_main._process(DT)
	var before: PackedStringArray = _shown_texts()
	_key(KEY_E)
	_run(1)
	_main._process(DT)
	assert_gt(_main.play.shown_marks().size(), 0)
	assert_eq(_main.arena._ghosts.get_child_count(), _main.play.shown_marks().size(), "影は今までどおり出る")
	assert_eq(_shown_texts(), before)


## 試合中の画面に出ている文字。能力のアイコンの秒数は除く。
func _shown_texts() -> PackedStringArray:
	var texts: PackedStringArray = []
	for label: Label in _main.hud.find_children("*", "Label", true, false):
		if label.visible and not label.text.is_empty() and not _main.hud._abilities.is_ancestor_of(label):
			texts.append(label.text)
	return texts


func test_倒されると名前が出て復活する() -> void:
	var texts: Array[String] = []
	var died: bool = false
	for i: int in 200: # 動かずにいれば、いつかボットに倒される
		_run(30)
		_main._process(DT)
		if not _main.play.alive:
			died = true
			texts.append(_main.hud._dead.words())
			break
	assert_true(died, "100秒以内に倒される")
	assert_string_starts_with(texts[0] if died else "", "ボット1 に倒されました\nスペースでリスポーン(")
	var life: int = _main.play.life
	_run(200)
	assert_eq(_main.play.life, life + 1)
	assert_true(_main.play.hp > 0)


## 自分が倒されて復活したところまで進める。
func _revive() -> void:
	var world: GameWorld = _main.play.session._world
	world._damage(world.players[2], world.players[1], false, Rules.MAX_HP)
	world.corpses.clear() # 同じ所に復活するので、自分の体を吸収しないようにする
	_run(2)
	assert_false(_main.play.alive)
	_run(184)
	assert_true(_main.play.alive)
	_main._process(DT)


func _fall() -> void:
	var world: GameWorld = _main.play.session._world
	world._damage(world.players[2], world.players[1], false, Rules.MAX_HP)
	_run(2)
	assert_false(_main.play.alive)


func test_倒された後に_Space_ですぐ復活し_押したままでは跳ばない() -> void:
	_fall()
	var life: int = _main.play.life
	_key(KEY_SPACE)
	_run(3)
	assert_true(_main.play.alive, "待たずに復活する")
	assert_eq(_main.play.life, life + 1)
	assert_true(_main.play.guarded, "復活後の無敵は同じように付く")
	_key(KEY_W) # ほかのキーを押しても、押したままの Space は数えない
	_run(20)
	assert_true(_main.play.body.on_ground, "復活に使った Space で跳ばない")
	assert_eq(_main.play.body.y, 0.0)
	_key(KEY_SPACE, false)
	_run(1)
	_key(KEY_SPACE)
	_run(2)
	assert_false(_main.play.body.on_ground, "押し直せば跳ぶ")
	assert_eq(_main.play.life, life + 1, "生きている間の Space では復活しない")


func test_跳ぶために押していた_Space_では復活しない() -> void:
	_key(KEY_SPACE)
	_fall()
	var echo: InputEventKey = InputEventKey.new()
	echo.physical_keycode = KEY_SPACE
	echo.pressed = true
	echo.echo = true
	_main._input(echo)
	_run(10)
	assert_false(_main.play.alive)
	_run(180)
	assert_true(_main.play.alive, "押し直さなければ3秒後")
	assert_true(_main.play.body.on_ground, "復活しても、押したままの Space では跳ばない")


## サーチとブリンクを使った直後に倒されても、待たずに復活しても3秒後に復活しても、すぐに両方使える。
func test_復活すると_能力の待ち時間が消える() -> void:
	for by_space: bool in [true, false]:
		var label: String = "Space で復活" if by_space else "3秒後に復活"
		_key(KEY_E)
		_run(1)
		_key(KEY_E, false)
		_main.play.body.blink_wait = Rules.BLINK_INTERVAL
		_main.play.body.slide_wait = Rules.SLIDE_INTERVAL
		_fall()
		_main._process(DT)
		assert_eq(_main.hud._skill.shown.state, Ability.State.OFF)
		assert_eq(_main.hud._skill.seconds.text, "12", "倒れている間は待ち時間のまま")
		if by_space:
			_key(KEY_SPACE)
			_key(KEY_SPACE, false)
		for i: int in 200:
			_run(1)
			assert_eq(_main.play.skill_wait == 0.0, _main.play.alive, label + ": 復活と同時に消える")
			if _main.play.alive:
				break
		assert_true(_main.play.alive, label)
		_main._process(DT)
		for icon: AbilityIcon in [_main.hud._skill, _main.hud._blink]:
			assert_eq(icon.shown.state, Ability.State.READY, label)
			assert_eq(icon.shown.fill, 1.0, label)
			assert_eq(icon.seconds.text, "", label)
		assert_eq(_main.hud._blink.shown.uses, 1, label)
		assert_eq(_main.play.body.slide_wait, 0.0, label)
		_key(KEY_E)
		_run(1)
		_key(KEY_E, false)
		assert_almost_eq(_main.play.skill_wait, Rules.SCAN_INTERVAL, 0.1, label + ": すぐに使えて、次は12秒待つ")
		_key(KEY_SPACE) # 跳んで、空中でもう一度
		_run(2)
		_key(KEY_SPACE, false)
		_run(2)
		_key(KEY_SPACE)
		_run(1)
		_key(KEY_SPACE, false)
		assert_gt(_main.play.body.blink_left, 0.0, label + ": すぐにブリンクできる")
		_run(800) # 次の回のために、待ち時間と無敵が終わるまで進める


## 倒しただけでは待ち時間のまま。影が残っている間に体を吸収しても、右下のアイコンはすぐ使える表示に戻り、実際に使える。
func test_体を吸収すると_能力の待ち時間が消え_すぐ使える表示に戻る() -> void:
	var world: GameWorld = _main.play.session._world
	world.add("ほかの人")
	_key(KEY_E)
	_run(2)
	_key(KEY_E, false)
	_main.play.body.blink_wait = Rules.BLINK_INTERVAL
	_main.play.body.slide_wait = Rules.SLIDE_INTERVAL
	_run(3)
	_main._process(DT)
	assert_eq(_main.hud._skill.shown.state, Ability.State.ACTIVE)
	assert_eq(_main.hud._blink.shown.state, Ability.State.COOLING)
	world._damage(world.players[1], world.players[2], false, Rules.MAX_HP)
	_run(1)
	_main._process(DT)
	assert_eq(_main.hud._skill.shown.state, Ability.State.ACTIVE, "倒しただけでは変わらない")
	assert_eq(_main.hud._blink.shown.state, Ability.State.COOLING)
	assert_gt(_main.play.body.slide_wait, 0.0)
	world.corpses.leave(world.players[1])
	world.corpses.all[-1].age = Corpse.READY
	_run(1)
	_main._process(DT)
	assert_gt(_main.play.shown_marks().size(), 0, "残りの相手の影は、消えずに残る")
	for icon: AbilityIcon in [_main.hud._skill, _main.hud._blink]:
		assert_eq(icon.shown.state, Ability.State.READY)
		assert_eq(icon.shown.fill, 1.0)
		assert_eq(icon.seconds.text, "")
	assert_eq(_main.hud._blink.shown.uses, 1)
	assert_eq(_main.play.body.slide_wait, 0.0)
	_key(KEY_E)
	_run(1)
	_key(KEY_E, false)
	assert_almost_eq(_main.play.skill_wait, Rules.SCAN_INTERVAL, 0.1, "すぐに使えて、次は12秒待つ")
	_main._process(DT)
	assert_eq(_main.hud._skill.shown.state, Ability.State.ACTIVE)


func _guard_shown() -> bool:
	return _main.play.guarded and _main.hud._guard.visible and _main.hud.aim.guarded


func test_復活後の無敵は_左右どちらのクリックでも終わる() -> void:
	assert_false(_guard_shown(), "最初の出現では無敵にならない")
	for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_button(button) # 押したまま倒される
		_revive()
		assert_true(_guard_shown())
		assert_eq(_main.hud._guard.text, "無敵 5")
		assert_false(_main.play.controls.firing or _main.play.controls.scoping, "押し続けていたボタンは数えない")
		_button(button, false)
		_main.play.weapon.ammo = 1 # 弾が減っていないと、R で装填が始まらない
		for key: Key in [KEY_W, KEY_SPACE, KEY_E, KEY_R]:
			_key(key)
		_run(10)
		assert_true(_main.play.weapon.reloading)
		for key: Key in [KEY_W, KEY_SPACE, KEY_E, KEY_R]:
			_key(key, false)
		assert_true(_main.play.guarded, "ほかの操作では終わらない")
		_button(button)
		_button(button, false)
		_run(3)
		_main._process(DT)
		assert_false(_main.play.guarded or _main.hud._guard.visible or _main.hud.aim.guarded, "ボタン %d で終わる" % button)


func test_復活後の無敵は_5秒で終わる() -> void:
	_revive()
	_run(280)
	assert_true(_main.play.guarded)
	_run(25)
	_main._process(DT)
	assert_false(_main.play.guarded or _main.hud._guard.visible)


func test_無敵の相手は体が半透明に光り_終わると戻る() -> void:
	var p: Snapshot.PlayerView = _main.play.buffer.latest().find(2).copy()
	var avatar: Avatar = Avatar.new(p)
	add_child_autofree(avatar)
	assert_eq(avatar._materials.size(), 8, "体のすべての部品と、リロードの左手と弾倉")
	for guard: float in [0.0, 3.0, 0.0]:
		p.guard = guard
		avatar.show_state(p.copy()) # 画面は、位置を補った写しを描く
		for material: StandardMaterial3D in avatar._materials:
			assert_eq(material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED, guard > 0.0)
			assert_eq(material.albedo_color.a < 1.0, guard > 0.0)
			assert_eq(material.emission_enabled, guard > 0.0)


## 照準の下の、無敵・当てた数字・倒した相手の3行・吸収・スコープの残弾が、この順に重ならず、低い画面にも収まるか。
func test_撃破の表示は無敵のすぐ下に出て_低い画面でもほかの表示と重ならない() -> void:
	var screen: Control = Control.new()
	add_child_autofree(screen)
	screen.size = Vector2(960, 720)
	var hud: Hud = Hud.new()
	screen.add_child(hud)
	_main.play.controls.scoping = true
	for i: int in KillLog.MOST_LINES:
		_main.play.kill_log.add("あいうえおかきくけこさし", "あいうえおかきくけこさし", SkinLook.new(3, 1), SkinLook.new(3, 1))
	hud.show_play(_main.play, 0.0, DT)
	for i: int in 3:
		hud.add_kill("ボット%d" % (i + 1), SkinLook.new(3, 1))
	hud.flash_hit(true, 120, 9)
	hud.show_absorb(Corpse.HEAL)
	hud._guard.visible = true
	for height: int in [1080, 720, 480, 360, 240]: # 表示したまま窓の高さを変えても合う
		screen.size = Vector2(960, height)
		await wait_process_frames(2)
		assert_true(hud._scope_text.visible)
		assert_eq(hud._kills.get_child_count(), 3)
		assert_lte(hud._feed.get_global_rect().end.y, hud._scope_text.get_global_rect().position.y, "高さ %d の左上の記録" % height)
		var above: Rect2 = hud._guard.get_global_rect().merge(hud._hit.get_global_rect())
		assert_almost_eq(hud._kills.get_global_rect().position.y, hud._guard.get_global_rect().end.y, 6.0, "無敵のすぐ下")
		for line: Label in hud._kills.get_children() + [hud.absorb_note._text, hud._scope_text]:
			var rect: Rect2 = line.get_global_rect()
			assert_gte(rect.position.y, above.end.y, "高さ %d の「%s」の上端" % [height, line.text])
			above = rect
		assert_lte(above.end.y, float(height), "高さ %d の下端" % height)


func test_倒すと左上に記録が出る() -> void:
	var kill: GameEvent = GameEvent.new(GameEvent.Kind.KILL)
	kill.by_name = "ボット1"
	kill.target_name = "テスト"
	_main.play.session.event_happened.emit(kill)
	_main._process(DT)
	assert_eq(_main.hud._feed.words(), "ボット1 が テスト を倒しました")
	_main.hud.reset()
	assert_eq(_main.hud._feed.text, "", "次の試合に残さない")


func test_ほかの人の頭の上に名前を出さない() -> void:
	_main._process(DT)
	assert_eq(_main.arena._avatars.size(), 1)
	assert_eq(_main.arena.find_children("*", "Label3D", true, false).size(), 0)


func test_固定を取り直すクリックでは_撃たず_無敵も終わらない() -> void:
	var play: Play = _main.play
	watch_signals(play)
	_revive()
	assert_true(play.guarded, "復活した直後は無敵")
	_main.holds_mouse = func() -> bool: return false
	for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]: # 取り直しを断られて、もう一度押すときも
		_button(button)
		_run(2)
		assert_false(play.controls.firing)
		assert_false(play.controls.scoping)
		_button(button, false)
	_button(MOUSE_BUTTON_LEFT)
	_main.holds_mouse = func() -> bool: return true # 押している間に固定された
	_run(2)
	assert_signal_not_emitted(play, "shot")
	assert_true(play.guarded)
	_button(MOUSE_BUTTON_LEFT, false)
	_button(MOUSE_BUTTON_LEFT)
	_run(2)
	assert_signal_emitted(play, "shot", "次のクリックからは撃つ")
	assert_false(play.guarded)


func test_マウスが固定されなければ知らせ_一時停止の間は隠す() -> void:
	_main.holds_mouse = func() -> bool: return false
	var notice: Label = _main.hud._unheld
	_main.resume()
	_main._watch_mouse(DT)
	assert_false(notice.visible, "すぐには出さない")
	_main._watch_mouse(Main.HOLD_NOTICE)
	assert_true(notice.visible)
	assert_false(_main.paused, "固定されるまでも遊べる")
	_main.hud._playing.visible = false
	assert_true(notice.is_visible_in_tree(), "ラウンドの結果を見せている間も出す")
	var yaw: float = _main.play.yaw
	for x: float in [100.0, -100.0, -100.0]:
		var moved: InputEventMouseMotion = InputEventMouseMotion.new()
		moved.relative = Vector2(x, 0.0)
		_main._input(moved)
		assert_eq(_main.play.yaw, yaw, "固定されていなければ、左右どちらにも回らない")
	_main.pause()
	_main._watch_mouse(DT)
	assert_false(notice.visible)
	_button(MOUSE_BUTTON_LEFT) # 一時停止の間のクリックでは再開しない
	assert_true(_main.paused)
	_main.resume()
	_main._watch_mouse(Main.HOLD_NOTICE)
	assert_true(notice.visible)
	_button(MOUSE_BUTTON_LEFT)
	_main._watch_mouse(DT)
	assert_false(notice.visible, "クリックで、固定を頼み直す")


func test_固定が外れると一時停止になる() -> void:
	_main.resume()
	_main._watch_mouse(DT)
	assert_false(_main.paused)
	_main.holds_mouse = func() -> bool: return false
	_main._watch_mouse(DT)
	assert_true(_main.paused)
	assert_true(_main.menu.visible)


func test_一時停止と退出() -> void:
	_key(KEY_W)
	_key(KEY_ESCAPE)
	assert_true(_main.paused)
	assert_true(_main.menu.visible)
	assert_false(_main.play.controls.forward, "押しっぱなしにしない")
	_main.resume()
	assert_false(_main.menu.visible)
	_main.leave()
	assert_null(_main.play)
	await wait_process_frames(2)
	assert_true(_main.menu.visible)


func test_撃たれると_撃った時点の相手の方に弧が出て_復活で消える() -> void:
	var world: GameWorld = _main.play.session._world
	var shooter: Fighter = world.players[2]
	var hurt: HurtFrom = _main.hud.hurt_from
	shooter.x = _main.play.body.x + 8.0
	shooter.y = 0.0
	shooter.z = _main.play.body.z
	_main.play.yaw = 0.0
	world._damage(shooter, world.players[1], false, 25)
	shooter.x -= 16.0 # 撃った後に動いても、撃った場所を指す
	_run(2)
	_main._process(DT)
	assert_eq(hurt.marks.keys(), [2])
	assert_almost_eq(hurt.marks[2].angle, PI / 2.0, 0.01, "右から")
	_main.play.look(PI / 2.0, 0.0)
	_main._process(DT)
	assert_almost_eq(absf(hurt.marks[2].angle), PI, 0.01, "左へ向くと後ろになる")
	world._damage(shooter, world.players[1], false, Rules.MAX_HP)
	_run(2)
	_main._process(DT)
	assert_true(hurt.faint, "倒された後は薄くする")
	_run(184)
	_main._process(DT)
	assert_true(_main.play.alive)
	assert_eq(hurt.marks.size(), 0)


func test_アイコンが能力の状態を映す() -> void:
	_main._process(DT)
	assert_eq(_main.hud._skill.shown.state, Ability.State.READY)
	var body: PlayerBody = _main.play.body
	var foe: Fighter = _main.play.session._world.players[2]
	foe.x = body.x
	foe.y = body.y
	foe.z = body.z
	_key(KEY_E)
	_run(2)
	_main._process(DT)
	assert_eq(_main.hud._skill.shown.state, Ability.State.ACTIVE)
	_main.play.scan_left = 0.0
	body.blink_wait = 1.5
	_main._process(DT)
	assert_eq(_main.hud._skill.shown.state, Ability.State.COOLING)
	assert_eq(_main.hud._skill.seconds.text, "12")
	assert_eq(_main.hud._blink.seconds.text, "2")
	_button(MOUSE_BUTTON_LEFT)
	_run(1)
	_button(MOUSE_BUTTON_LEFT, false)
	_key(KEY_R)
	_main._process(DT)
	assert_true(_main.hud._reloading.visible)
	assert_eq(_main.hud._ammo.text, "11 / 12", "リロード中も残りの弾数を出す")

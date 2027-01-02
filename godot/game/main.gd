class_name Main
extends Node
## 画面の組み立てと操作。キーとマウスを試合に伝え、起きたことを表示と音に振り分ける。

## 感度が 1.00 のとき、マウスの1目盛りで視点が回る角度(ラジアン)
const MOUSE_SPEED: float = 0.0022
## マウスの固定を断られたとき、頼み直す間隔と、あきらめるまでの秒。Esc で外した直後の約1秒は、ブラウザが必ず断る
const HOLD_RETRY: float = 1.0
const HOLD_GIVE_UP: float = 4.5
## これだけ待っても固定されなければ、クリックするように知らせる
const HOLD_NOTICE: float = 0.5

## 参加中の試合。タイトル画面では null
var play: Play = null
## オンラインの試合に使う通信。テストで差し替える
var make_network: Callable = func() -> Network: return BrowserNetwork.new()
## マウスが固定されているか。テストで差し替える
var holds_mouse: Callable = func() -> bool: return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
## つながるのを待っている試合
var _joining: Session = null
## 相手の都合で終わった理由。更新の途中では片付けず、終わってから片付ける
var _ended: String = ""
var paused: bool = false
var arena: ArenaView = ArenaView.new()
var hud: Hud = Hud.new()
var menu: Menu = Menu.new()
var skins: SkinPicker = SkinPicker.new()
var browser: RoomBrowser = RoomBrowser.new()
## 見ている間だけある、開いている部屋の一覧
var _rooms: RoomList = null
var sounds: Sounds = Sounds.new()
var soundscape: Soundscape = null
var _settings: Settings
## 開発者向けに、数値を変える画面(tuning)を使えるようにして開いたか
var debug: bool = false
## 数値を変える画面。debug でなければ作らないので、ふつうに遊ぶ人は開けない
var tuning: TuningPanel = null
## 自分で決めた数値。人の部屋にいる間は、その部屋の数値で遊び、出たらこれに戻す
var _own_rules: Dictionary = {}
## 最初のマップの番号。ふつうは 1 で、開発者は起動時に選べる(_chosen_map)
var first_map: int = Arena.FIRST
## 開発者がマップを選んで起動したか。M キーで次のマップに切り替えられる
var _testing_maps: bool = false
## 自分の、いちばん新しい射撃で当てた分
var _own_hits: HitTally = HitTally.new()
## 今押されているキー。左右の Shift のように同じ操作のキーが複数あるので、1つずつ覚える
var _held: Dictionary[int, Key] = {}
## マウスが一度でも固定されたか。固定が外れたら(Esc など)一時停止にする
var _was_captured: bool = false
## 遊び始めてから、まだ一度も固定されていない秒
var _unheld_for: float = 0.0


func _ready() -> void:
	# 画素の細かい画面でも文字が小さくならないようにする
	_fit_scale()
	get_window().size_changed.connect(_fit_scale)
	var first_time: bool = not FileAccess.file_exists(Settings.path)
	_settings = Settings.read()
	add_child(arena)
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	layer.add_child(menu)
	layer.add_child(skins)
	layer.add_child(browser)
	add_child(sounds)
	hud.visible = false
	menu.player_name = _settings.player_name
	menu.start_pressed.connect(start)
	menu.online.create_pressed.connect(create_room)
	menu.online.join_pressed.connect(join_room)
	menu.online.browse_pressed.connect(_open_browser)
	browser.chosen.connect(_join_listed)
	browser.closed.connect(_close_rooms)
	menu.invite.copy_pressed.connect(func() -> void: Browser.copy(Browser.invite_url(play.session.code), menu.invite.show_copied))
	menu.resume_pressed.connect(resume)
	menu.leave_pressed.connect(leave)
	menu.skin_pressed.connect(func() -> void:
		menu.covered = true
		skins.open(_settings.skin))
	skins.closed.connect(func() -> void: menu.covered = false)
	menu.show_skin(_settings.skin)
	skins.chosen.connect(_on_skin_chosen)
	menu.display.reticle_pressed.connect(_toggle_reticle)
	menu.fullscreen_pressed.connect(_toggle_fullscreen)
	menu.sound.volume_changed.connect(_on_volume_changed)
	menu.sound.volume_chosen.connect(sounds.play_name.bind(SoundCue.Name.SHOT)) # 決めた音量を聞かせる
	menu.display.fov_changed.connect(_on_fov_changed)
	menu.display.max_fps_changed.connect(_on_max_fps_changed)
	menu.sensitivity.changed.connect(_on_sensitivity_changed)
	menu.bot_level_changed.connect(_on_bot_level_changed)
	menu.rules.changed.connect(_on_room_changed)
	hud.select.chosen.connect(_on_skill_chosen)
	_show_reticle()
	_show_volume()
	_show_fov()
	_show_max_fps()
	menu.sensitivity.show_values(_settings.sensitivities)
	_show_bot_level()
	_show_room()
	if first_time:
		menu.open_page(Menu.Page.HELP) # 初めての人には、操作方法を開いて見せる
	_prepare_tuning()
	var chosen: int = _chosen_map()
	if Arena.has(chosen):
		first_map = chosen
		_testing_maps = true
	menu.online.code = Network.normalize_code(Browser.invited_code())
	if not menu.online.code.is_empty():
		menu.show_status("招待されています。名前を入れて「部屋に入る」を押してください。")


## デバッグで開いたときだけ、前に変えた数値を読み、変える画面を用意する。
func _prepare_tuning() -> void:
	debug = debug or Browser.debugging()
	_own_rules = TuningStore.read() if debug else {}
	Tuning.apply(_own_rules)
	if not debug:
		return
	tuning = TuningPanel.new()
	menu.get_parent().add_child(tuning)
	tuning.change_wanted.connect(_on_change_wanted)
	tuning.copy_wanted.connect(func(text: String) -> void: Browser.copy(text, tuning.show_copied))
	tuning.close_pressed.connect(_close_tuning)
	var hint: Label = Hud.make_text(12, MenuLook.SOFT)
	hint.text = "F2: ゲームの数値を変える（デバッグ）"
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 8)
	menu.add_child(hint)


## 今の試合。始める用意をしている間のものも含む。
func _session() -> Session:
	return play.session if play != null else _joining


func _on_change_wanted(values: Dictionary) -> void:
	var session: Session = _session()
	if session != null and not session.is_host: # 数値を決めるのは部屋を作った人だけ
		_show_tuning()
		return
	if session != null:
		session.change_rules(values)
	else:
		Tuning.apply(values)
	_own_rules = Tuning.read(values).values
	if tuning.saving:
		TuningStore.save(_own_rules)
	_show_tuning()


func _show_tuning() -> void:
	if tuning == null:
		return
	var guest: bool = _session() != null and not _session().is_host
	tuning.show_values(Tuning.changed() if guest else _own_rules, guest)


func _open_tuning() -> void:
	if play != null and not paused: # 一時停止と同じく操作は止めるが、試合は続くので、変えた様子が後ろに見える
		paused = true
		_release_all()
		hud.select.close()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	tuning.show_message("")
	_show_tuning()
	tuning.visible = true


func _close_tuning() -> void:
	tuning.visible = false
	if play != null and not menu.visible:
		resume()


## 開発者向け。Web ではアドレスの ?map=番号、ほかでは起動の引数の最後の「-- --map=番号」で選んだマップ。選んでいなければ 0。
func _chosen_map() -> int:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--map="):
			return argument.trim_prefix("--map=").to_int()
	return Browser.first_map().to_int()


func _fit_scale() -> void:
	var scale: float = maxf(1.0, DisplayServer.screen_get_scale())
	if get_window().content_scale_factor != scale:
		get_window().content_scale_factor = scale


func start() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED # ブラウザは、押した直後でないとマウスを固定させてくれない
	_open("準備しています…", func() -> Session: return SoloSession.new(menu.player_name, Rules.SOLO_BOTS, null, _start_map()))


func create_room() -> void:
	_open("部屋を作っています…", func() -> Session:
		var session: HostSession = HostSession.new(menu.player_name, Rules.ROOM_BOTS if menu.online.with_bots else 0, make_network.call(), null, _start_map())
		session.listed = menu.online.listed
		menu.invite.show_listing(session.listed, false)
		session.listing_changed.connect(func(shown: bool) -> void: menu.invite.show_listing(true, shown))
		return session)


func join_room() -> void:
	var code: String = Network.normalize_code(menu.online.code)
	if code.is_empty():
		menu.show_status("招待コードは6文字です。")
		return
	_join(code)


func _join(code: String) -> void:
	_open("部屋に接続しています…", func() -> Session: return GuestSession.new(menu.player_name, code, make_network.call()))


func _open_browser() -> void:
	_rooms = RoomList.new(make_network.call())
	browser.show_list(_rooms)
	menu.covered = true
	browser.open()


func _close_rooms() -> void:
	menu.covered = false
	_rooms.close()
	_rooms = null


## 一覧で選んだ部屋に入る。
func _join_listed(code: String) -> void:
	browser.close()
	_join(code)


func _open(message: String, make_session: Callable) -> void:
	menu.set_busy(true, message)
	Browser.set_preparing(true)
	_settings.player_name = menu.player_name
	_settings.save()
	# 用意をする間は画面が止まるので、待っていることを先に描く
	await get_tree().process_frame
	await get_tree().process_frame
	arena.prepare_maps() # 試合中の切り替えで止まらないようにする。参加者も、いつ切り替わるか分からない
	await arena.warm_up()
	_joining = make_session.call()
	_joining.set_bot_level(_settings.bot_level)
	_joining.set_room(_settings.room)
	_joining.wear(_settings.skin)
	if Browser.round_seconds() > 0.0:
		_joining.set_round_seconds(Browser.round_seconds())
	_joining.entered.connect(_on_entered)
	_joining.failed.connect(_on_failed)
	_joining.rules_changed.connect(_show_tuning)
	_show_tuning()
	_joining.open()


func _on_failed(message: String) -> void:
	_joining = null
	Browser.set_preparing(false)
	menu.set_busy(false, message)
	_show_tuning()


func _on_entered() -> void:
	var session: Session = _joining
	_joining = null
	_ended = ""
	play = Play.new(session, _now())
	play.skill = _settings.skill
	session.status_changed.connect(hud.show_notice)
	session.room_changed.connect(func(_before: RoomRules) -> void: _show_room())
	_show_room()
	session.ended.connect(func(reason: String) -> void: _ended = reason)
	session.snapshot_ready.connect(func(snapshot: Snapshot) -> void: soundscape.meet(snapshot.players, session.my_id))
	play.event_happened.connect(_on_event)
	play.shot.connect(_on_shot)
	play.shotgun_fired.connect(_on_shotgun_fired)
	play.reload_started.connect(sounds.play_name.bind(SoundCue.Name.RELOAD))
	soundscape = Soundscape.new(sounds)
	play.moved.connect(_on_moved)
	play.map_changed.connect(func(_number: int) -> void: arena.show_map())
	play.hurt.connect(_on_hurt)
	hud.reset()
	hud.show_room(session.code)
	menu.invite.show_room(session.code, Browser.invite_url(session.code), session.is_host)
	menu.bots.show_rule(not session.is_host)
	hud.visible = true
	Browser.set_playing(true)
	Browser.set_preparing(false)
	if tuning != null: # 用意をしている間に開いていたら、試合に移る
		tuning.visible = false
	if session.is_host and not session.code.is_empty():
		pause() # まず招待URLを見せる
	else:
		resume()


func resume() -> void:
	paused = false
	menu.visible = false
	_was_captured = false
	_unheld_for = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func pause() -> void:
	paused = true
	hud.select.close()
	_release_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_pause()


## message は、タイトル画面に出す終わった理由。
func leave(message: String = "") -> void:
	play.session.leave()
	play = null
	RoomRules.new().apply() # 人の部屋のルールを、次の試合に残さない
	_show_room()
	Tuning.apply(_own_rules)
	_show_tuning()
	_held.clear()
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	arena.clear()
	hud.visible = false
	menu.show_title()
	menu.show_status(message)
	Browser.set_playing(false)


func _notification(what: int) -> void:
	if play != null and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT):
		_release_all() # 離したことが届かないので、押されたままにしない


func _release_all() -> void:
	_held.clear()
	play.release_all()


func _input(event: InputEvent) -> void:
	if tuning != null and event is InputEventKey and _on_tuning_key(event as InputEventKey):
		get_viewport().set_input_as_handled()
		return
	if play == null or paused:
		return
	if play.voting and _on_vote_input(event):
		get_viewport().set_input_as_handled()
		return
	if hud.select.visible and hud.select.take(event, holds_mouse.call()):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		_on_key(event as InputEventKey)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and holds_mouse.call():
		var speed: float = MOUSE_SPEED * _settings.sensitivities[Settings.Sensitivity.NORMAL]
		if play.controls.scoping:
			speed *= ArenaView.scope_sensitivity() * _settings.sensitivities[Settings.Sensitivity.SCOPE]
		var moved: Vector2 = (event as InputEventMouseMotion).relative
		play.look(-moved.x * speed, -moved.y * speed)


## 投票の間の操作。数字キーか、マウスで動かす矢印のクリックで選ぶ。使ったものなら true。
## マウスの固定は外さない。外すと、次のラウンドの初めに、ブラウザが固定を断ることがある。
func _on_vote_input(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed:
		var digit: int = RoundVote.digit_of((event as InputEventKey).physical_keycode)
		if digit > 0 and not event.echo:
			play.vote(digit)
		return digit > 0
	if event is InputEventMouseMotion:
		if holds_mouse.call():
			hud.ballot.move_pointer((event as InputEventMouseMotion).relative)
		else:
			hud.ballot.put_pointer((event as InputEventMouseMotion).position, false)
		return true
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var held: bool = holds_mouse.call()
		if not held:
			hud.ballot.put_pointer((event as InputEventMouseButton).position, false)
		play.vote(hud.ballot.pointed())
		return held # 固定されていなければ、続けて固定を取り直す
	return false


## F2 で開け閉めし、Esc でも閉じる。使ったキーなら true。
func _on_tuning_key(event: InputEventKey) -> bool:
	var closing: bool = tuning.visible and event.physical_keycode == KEY_ESCAPE
	if not closing and event.physical_keycode != KEY_F2:
		return false
	if event.pressed and not event.echo:
		if tuning.visible:
			_close_tuning()
		else:
			_open_tuning()
	return true


func _on_key(event: InputEventKey) -> void:
	var id: int = event.physical_keycode * 4 + event.location # 左右を分ける
	if event.pressed:
		_held[id] = event.physical_keycode
	else:
		_held.erase(id)
	var held: Array[Key] = _held.values()
	var controls: Controls = play.controls
	controls.forward = held.has(KEY_W)
	controls.back = held.has(KEY_S)
	controls.left = held.has(KEY_A)
	controls.right = held.has(KEY_D)
	controls.jump = held.has(KEY_SPACE)
	controls.crouch = held.has(KEY_SHIFT) or held.has(KEY_C) or held.has(KEY_CTRL)
	if not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_SPACE:
			play.respawn()
		KEY_R:
			play.reload()
		KEY_E:
			play.use_skill()
		KEY_TAB when not event.alt_pressed: # Alt + Tab は、窓の切り替え
			_toggle_select()
		KEY_M when _testing_maps:
			play.session.next_map()
		KEY_ESCAPE:
			pause()


## スキルの選択を開け閉めする。開いている間は矢印を動かすので、撃つのと覗くのはやめる。移動は続けられる。
func _toggle_select() -> void:
	if hud.select.visible or play.resting:
		hud.select.close()
		return
	play.drop_triggers()
	hud.select.open()
	hud.select.show_state(play.skill, play.skill_wait)


func _on_skill_chosen(kind: Skill.Kind) -> void:
	play.skill = kind
	_settings.skill = kind
	_settings.save()


func _on_button(event: InputEventMouseButton) -> void:
	var controls: Controls = play.controls
	if event.pressed and not holds_mouse.call():
		resume() # ブラウザが固定を断っていたら、クリックで取り直す。このクリックでは撃たず、覗かず、無敵も終えない
		return
	if event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		play.click()
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			controls.press_fire()
		else:
			controls.firing = false
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			controls.press_aim()
		else:
			play.release_aim()


func _physics_process(delta: float) -> void:
	if _rooms != null:
		_rooms.update(delta)
		browser.show_list(_rooms)
	if _joining != null:
		var joining: Session = _joining # 待つ間に _joining が空になっても、終わるまで消さない
		joining.wait(delta)
		return
	if play == null:
		return
	_watch_mouse(delta)
	play.tick(delta, _now())
	arena.follow(play)
	soundscape.settle()
	if not _ended.is_empty():
		leave(_ended)


## マウスの固定は、頼んだ後に断られたり、Esc やウィンドウの切り替えで外れたりする。外れたら一時停止にし、断られたら頼み直して知らせる。
func _watch_mouse(delta: float) -> void:
	var captured: bool = holds_mouse.call()
	if paused:
		if captured: # 頼んでいた固定が、一時停止の後に届いた
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif captured:
		_was_captured = true
		_unheld_for = 0.0
	elif _was_captured:
		pause()
	else:
		var before: float = _unheld_for
		_unheld_for += delta
		if _unheld_for < HOLD_GIVE_UP and floorf(before / HOLD_RETRY) != floorf(_unheld_for / HOLD_RETRY):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.show_unheld(not paused and not captured and _unheld_for >= HOLD_NOTICE)


func _process(delta: float) -> void:
	if play == null:
		arena.show_title(_now(), delta)
		return
	if play.buffer.latest() == null or play.buffer.latest().find(play.session.my_id) == null:
		return
	var now: float = _now()
	var players: Array[Snapshot.PlayerView] = play.buffer.sample(now)
	sounds.mixer.listen(PackedFloat64Array([play.body.x, play.body.eye_height(), play.body.z]), play.yaw)
	soundscape.others(players, play.session.my_id, now)
	var latest: Snapshot = play.buffer.latest()
	# 位置は少し過去を映すが、懸賞金は得点の表と同じ、いちばん新しい得点で決める
	arena.show_players(play.drawn(players), play.session.my_id, not play.alive, now, Bounty.shown(latest.players))
	arena.show_corpses(play.buffer.corpses(now), not play.alive)
	arena.show_marks(play.shown_marks(), minf(1.0, play.scan_left))
	arena.show_play(play, delta)
	play.sight = arena.sight(hud.size)
	var spread: float = 0.0
	if play.alive: # 視野の角度が決まった後に、輪の大きさを決める
		spread = arena.angle_to_pixels(Spread.angle(play.weapon.heat, play.body), hud.size.x)
	if play.resting:
		hud.select.close()
	hud.show_play(play, spread, delta)
	menu.match_state.show_match(latest.find(play.session.my_id).hp, latest.clock)


static func _now() -> float:
	return Time.get_ticks_usec() / 1e6


func _on_event(e: GameEvent) -> void:
	soundscape.event(e, play.session.my_id, play.streak.stage)
	var mine: bool = e.by == play.session.my_id
	match e.kind:
		GameEvent.Kind.SHOT:
			arena.add_tracer(e, mine)
			if mine:
				_own_hits = HitTally.new()
		GameEvent.Kind.HIT when e.target == play.session.my_id:
			hud.hurt_from.add(e.by, e.from, e.amount)
		GameEvent.Kind.HIT when mine:
			_own_hits.add(e) # 何人かに当たったときは、1回の射撃の合計を見せる
			hud.flash_hit(e.head, _own_hits.amount, _own_hits.hits)
		GameEvent.Kind.KILL:
			if mine:
				hud.add_kill(e.target_name, e.target_look)
				_show_kill(e)
			if e.target == play.session.my_id:
				hud.set_killer(e.by_name, e.by_look)
		GameEvent.Kind.ABSORB:
			arena.absorb(e)
			if mine:
				hud.show_absorb(e.healed)
		GameEvent.Kind.SCANNED:
			hud.alert_seen()


## 倒した瞬間の演出。続けて倒すほど派手にし、懸賞金のかかった1位なら、さらに派手にする。
func _show_kill(e: GameEvent) -> void:
	var style: KillStyle = KillStyle.of(e.target_clone, play.streak.stage, e.bounty)
	arena.burst(e.target, style)
	_own_hits.add_kill(style, e.gained)
	hud.kill_mark.strike(_own_hits.style, play.streak.count, _own_hits.gained)


func _on_shot(scoped: bool) -> void:
	arena.kick(scoped)
	soundscape.own_shot(scoped)


func _on_shotgun_fired() -> void:
	arena.kick_shotgun()
	soundscape.own_shot(false, true)


func _on_moved(dt: float) -> void:
	soundscape.own(play, dt)


func _on_hurt() -> void:
	hud.flash_hurt()


func _on_skin_chosen(skin: int) -> void:
	_settings.skin = skin
	_settings.save()
	menu.show_skin(skin)


func _toggle_reticle() -> void:
	_settings.cross_reticle = not _settings.cross_reticle
	_settings.save()
	_show_reticle()


func _show_reticle() -> void:
	hud.aim.cross = _settings.cross_reticle
	menu.display.show_reticle(_settings.cross_reticle)


func _on_volume_changed(kind: Settings.Volume, value: int) -> void:
	_settings.volumes[kind] = value
	_settings.save()
	_show_volume()


func _show_volume() -> void:
	var volumes: Dictionary[Settings.Volume, int] = _settings.volumes
	sounds.mixer.set_volume(volumes[Settings.Volume.MASTER] / 100.0, volumes[Settings.Volume.EFFECTS] / 100.0)
	menu.sound.show_volume(volumes)


func _on_fov_changed(value: float) -> void:
	_settings.fov = value
	_settings.save()
	_show_fov()


func _show_fov() -> void:
	arena.fov = _settings.fov
	menu.display.show_fov(_settings.fov)


func _on_max_fps_changed(value: int) -> void:
	_settings.max_fps = value
	_settings.save()
	_show_max_fps()


## 自動(0)では上限を付けない。描く回数はディスプレイの周期に合うので、その速さまで出る。
func _show_max_fps() -> void:
	Engine.max_fps = _settings.max_fps
	menu.display.show_max_fps(_settings.max_fps)


func _on_sensitivity_changed(kind: Settings.Sensitivity, value: float) -> void:
	_settings.sensitivities[kind] = value
	_settings.save()
	menu.sensitivity.show_values(_settings.sensitivities)


func _on_bot_level_changed(value: BotStrength.Level) -> void:
	_settings.bot_level = value
	_settings.save()
	_show_bot_level()
	for session: Session in [_joining, play.session if play != null else null]:
		if session != null: # 試合中のボットにも、すぐに効かせる
			session.set_bot_level(value)


## 参加者の画面では、ルールを選べないので届かない。
func _on_room_changed(room: RoomRules) -> void:
	_settings.room = room
	_settings.save()
	if _session() != null:
		_session().set_room(room)
	_show_room()


## 人の部屋にいる間は、その部屋のルールを見せるだけにする。
func _show_room() -> void:
	var guest: bool = play != null and not play.session.is_host
	menu.show_rules(play.session.room if guest else _settings.room, not guest)


## 初めのマップ。ルールで決めてあれば、そのマップから始める。開発者が選んで起動したときは、そちらを使う。
func _start_map() -> int:
	return first_map if _testing_maps or _settings.room.map == RoomRules.VOTED else _settings.room.map


func _show_bot_level() -> void:
	menu.show_bot_level(_settings.bot_level)


func _toggle_fullscreen() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		Browser.keep_keys()

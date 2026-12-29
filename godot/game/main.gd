class_name Main
extends Node
## 画面の組み立てと操作。キーとマウスを試合に伝え、起きたことを表示と音に振り分ける。

const MOUSE_SPEED: float = 0.0022

## 参加中の試合。タイトル画面では null
var play: Play = null
## オンラインの試合に使う通信。テストで差し替える
var make_network: Callable = func() -> Network: return BrowserNetwork.new()
## つながるのを待っている試合
var _joining: Session = null
## 相手の都合で終わった理由。更新の途中では片付けず、終わってから片付ける
var _ended: String = ""
var paused: bool = false
var arena: ArenaView = ArenaView.new()
var hud: Hud = Hud.new()
var menu: Menu = Menu.new()
var sounds: Sounds = Sounds.new()
var _settings: Settings
## 今押されているキー。左右の Shift のように同じ操作のキーが複数あるので、1つずつ覚える
var _held: Dictionary[int, Key] = {}
## マウスが一度でも固定されたか。固定が外れたら(Esc など)一時停止にする
var _was_captured: bool = false


func _ready() -> void:
	# 画素の細かい画面でも文字が小さくならないようにする
	_fit_scale()
	get_window().size_changed.connect(_fit_scale)
	_settings = Settings.read()
	add_child(arena)
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	layer.add_child(menu)
	add_child(sounds)
	hud.visible = false
	menu.player_name = _settings.player_name
	menu.start_pressed.connect(start)
	menu.create_pressed.connect(create_room)
	menu.join_pressed.connect(join_room)
	menu.copy_pressed.connect(func() -> void: Browser.copy(Browser.invite_url(play.session.code), menu.show_copied))
	menu.resume_pressed.connect(resume)
	menu.leave_pressed.connect(leave)
	menu.reticle_pressed.connect(_toggle_reticle)
	menu.fullscreen_pressed.connect(_toggle_fullscreen)
	_show_reticle()
	menu.code = Network.normalize_code(Browser.invited_code())
	if not menu.code.is_empty():
		menu.show_status("招待されています。名前を入れて「部屋に入る」を押してください。")


func _fit_scale() -> void:
	var scale: float = maxf(1.0, DisplayServer.screen_get_scale())
	if get_window().content_scale_factor != scale:
		get_window().content_scale_factor = scale


func start() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED # ブラウザは、押した直後でないとマウスを固定させてくれない
	_open("準備しています…", func() -> Session: return SoloSession.new(menu.player_name))


func create_room() -> void:
	_open("部屋を作っています…", func() -> Session:
		return HostSession.new(menu.player_name, Rules.ROOM_BOTS if menu.with_bots else 0, make_network.call()))


func join_room() -> void:
	var code: String = Network.normalize_code(menu.code)
	if code.is_empty():
		menu.show_status("招待コードは6文字です。")
		return
	_open("部屋に接続しています…", func() -> Session: return GuestSession.new(menu.player_name, code, make_network.call()))


func _open(message: String, make_session: Callable) -> void:
	menu.set_busy(true, message)
	_settings.player_name = menu.player_name
	_settings.save()
	# ボットの道を作る間は画面が止まるので、待っていることを先に描く
	await get_tree().process_frame
	await get_tree().process_frame
	_joining = make_session.call()
	_joining.entered.connect(_on_entered)
	_joining.failed.connect(_on_failed)
	_joining.open()


func _on_failed(message: String) -> void:
	_joining = null
	menu.set_busy(false, message)


func _on_entered() -> void:
	var session: Session = _joining
	_joining = null
	_ended = ""
	play = Play.new(session, _now())
	session.status_changed.connect(hud.show_notice)
	session.ended.connect(func(reason: String) -> void: _ended = reason)
	play.event_happened.connect(_on_event)
	play.shot.connect(_on_shot)
	play.reload_started.connect(sounds.play.bind(Sounds.Name.RELOAD))
	play.blinked.connect(sounds.play.bind(Sounds.Name.BLINK))
	play.hurt.connect(_on_hurt)
	hud.reset()
	hud.show_room(session.code)
	menu.show_invite(session.code, Browser.invite_url(session.code))
	hud.visible = true
	Browser.set_playing(true)
	if session.is_host and not session.code.is_empty():
		pause() # まず招待URLを見せる
	else:
		resume()


func resume() -> void:
	paused = false
	menu.visible = false
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func pause() -> void:
	paused = true
	_release_all()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_pause()


## message は、タイトル画面に出す終わった理由。
func leave(message: String = "") -> void:
	play.session.leave()
	play = null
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
	play.controls.release_all()


func _input(event: InputEvent) -> void:
	if play == null or paused:
		return
	if event is InputEventKey:
		_on_key(event as InputEventKey)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var speed: float = MOUSE_SPEED * (ArenaView.scope_sensitivity() if play.controls.scoping else 1.0)
		var moved: Vector2 = (event as InputEventMouseMotion).relative
		play.look(-moved.x * speed, -moved.y * speed)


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
	controls.sprint = held.has(KEY_SHIFT)
	controls.crouch = held.has(KEY_C) or held.has(KEY_CTRL)
	if not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_R:
			play.reload()
		KEY_E:
			play.scan()
		KEY_ESCAPE:
			pause()


func _on_button(event: InputEventMouseButton) -> void:
	var controls: Controls = play.controls
	if event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		resume() # ブラウザが固定を断っていたら、クリックで取り直す
	if event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		play.click()
	if event.button_index == MOUSE_BUTTON_LEFT:
		controls.firing = event.pressed
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		controls.scoping = event.pressed
		if event.pressed:
			controls.firing = false # 連射中に覗いても、押し直すまで全弾は撃たない


func _physics_process(delta: float) -> void:
	if _joining != null:
		var joining: Session = _joining # 待つ間に _joining が空になっても、終わるまで消さない
		joining.wait(delta)
		return
	if play == null:
		return
	if not paused:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_was_captured = true
		elif _was_captured:
			pause()
	play.tick(delta, _now())
	if not _ended.is_empty():
		leave(_ended)


func _process(delta: float) -> void:
	if play == null:
		arena.show_title(_now(), delta)
		return
	if play.buffer.latest() == null or play.buffer.latest().find(play.session.my_id) == null:
		return
	arena.show_players(play.buffer.sample(_now()), play.session.my_id)
	arena.show_marks(play.shown_marks(), minf(1.0, play.scan_left))
	arena.show_play(play, delta)
	var spread: float = 0.0
	if play.alive: # 視野の角度が決まった後に、輪の大きさを決める
		spread = arena.angle_to_pixels(Spread.angle(play.weapon.heat, play.body), hud.size.y)
	hud.show_play(play, spread, delta)


static func _now() -> float:
	return Time.get_ticks_usec() / 1e6


func _on_event(e: GameEvent) -> void:
	var mine: bool = e.by == play.session.my_id
	match e.kind:
		GameEvent.Kind.SHOT:
			arena.add_tracer(e.from, e.to, mine, e.scoped)
			if not mine:
				var far: float = sqrt((e.from[0] - play.body.x) ** 2 + (e.from[2] - play.body.z) ** 2)
				sounds.play(Sounds.Name.HEAVY_SHOT if e.scoped else Sounds.Name.SHOT, maxf(0.1, 1.0 - far / 40.0))
		GameEvent.Kind.HIT when e.target == play.session.my_id:
			hud.hurt_from.add(e.by, e.from, e.amount)
		GameEvent.Kind.HIT when mine:
			hud.flash_hit(e.head, e.amount)
			sounds.play(Sounds.Name.HIT)
		GameEvent.Kind.KILL:
			if mine:
				hud.add_kill(e.target_name)
				sounds.play(Sounds.Name.KILL)
			if e.target == play.session.my_id:
				hud.set_killer(e.by_name)
		GameEvent.Kind.SCAN:
			hud.alert_found(play.scan_summary(e.marks))
			sounds.play(Sounds.Name.SCAN)
		GameEvent.Kind.SCANNED:
			hud.alert_seen()
			sounds.play(Sounds.Name.SCANNED)


func _on_shot(scoped: bool) -> void:
	arena.kick(scoped)
	sounds.play(Sounds.Name.HEAVY_SHOT if scoped else Sounds.Name.SHOT)


func _on_hurt() -> void:
	hud.flash_hurt()
	sounds.play(Sounds.Name.HURT)


func _toggle_reticle() -> void:
	_settings.cross_reticle = not _settings.cross_reticle
	_settings.save()
	_show_reticle()


func _show_reticle() -> void:
	hud.aim.cross = _settings.cross_reticle
	menu.show_reticle(_settings.cross_reticle)


func _toggle_fullscreen() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		Browser.keep_keys()

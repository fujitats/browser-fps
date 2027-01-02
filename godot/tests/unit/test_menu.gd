extends GutTest
## 低い窓や狭い窓でも、タイトルと一時停止の全部の項目に届いて押せるか、キーボードでも使えるかを確かめる。

const LOW: Vector2i = Vector2i(800, 280)
const NORMAL: Vector2i = Vector2i(1280, 720)

var _window: SubViewport
var _menu: Menu


func before_each() -> void:
	_window = SubViewport.new()
	_window.size = LOW
	add_child_autofree(_window)
	_menu = Menu.new()
	_window.add_child(_menu)


func _wheel(at: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		_click(at, pressed, button)


func _click(at: Vector2, pressed: bool, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = at
	event.global_position = at
	_window.push_input(event, true)


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		_window.push_input(event, true)


## 招待の欄とボットの断りまで出る、いちばん長いとき。
func _fill() -> void:
	_menu.invite.show_room("ABC234", "https://example.com/?room=ABC234")
	_menu.invite._url.visible = true
	_menu.bots.show_rule(true)
	_menu.sound.show_volume({Settings.Volume.MASTER: 100, Settings.Volume.EFFECTS: 100})
	_menu.display.show_fov(Settings.DEFAULT_FOV)
	_menu.show_rules(RoomRules.from_dict({"clones": false, "absorb": false, "health": 2.0, "minutes": 10, "map": 2}), true)
	_menu.show_status("部屋はありますが、この回線からはつながりませんでした。少し待ってからやり直すか、別の回線で試してください。")


func _resize(size: Vector2i) -> void:
	_window.size = size
	await wait_process_frames(4)


## 見えるまでホイールを下へ回し、窓の中に全部入ったら真ん中を返す。
func _reach(item: Control) -> Vector2:
	var frame: Rect2 = _menu._scroll.get_global_rect().grow(1.0) # 枠の高さの端数ぶん
	_menu._scroll.scroll_vertical = 0
	await wait_process_frames(1)
	for i: int in 60:
		if frame.encloses(item.get_global_rect()):
			break
		_wheel(frame.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
		await wait_process_frames(1)
	assert_true(frame.encloses(item.get_global_rect()), "%s に届く" % item)
	return item.get_global_rect().get_center()


func _shown() -> Array[Control]:
	var items: Array[Control] = []
	for item: Node in _menu._columns.find_children("*", "Control", true, false):
		if (item as Control).is_visible_in_tree():
			items.append(item)
	return items


func _check_reach() -> void:
	await wait_process_frames(4)
	var items: Array[Control] = _shown().filter(func(item: Control) -> bool: return item is Button or item is HSlider)
	assert_gt(items.size(), 8)
	for item: Control in items:
		if item is Button and _menu._page_buttons.find_key(item) != null:
			await _reach(item) # 押すと開いているものが変わるので、届くことだけを見る
			continue
		var at: Vector2 = await _reach(item)
		if item is Button:
			watch_signals(item)
			_click(at, true)
			_click(at, false)
			assert_signal_emit_count(item, "pressed", 1, "%s が押せる" % (item as Button).text)
		else:
			var bar: HSlider = item
			bar.set_value_no_signal(bar.min_value)
			_click(at, true)
			_click(at, false)
			assert_almost_eq(bar.ratio, 0.5, 0.05, "つまみが動く")


func test_低い窓でも_タイトルと設定の全部の項目に届いて押せる() -> void:
	_menu.show_title()
	_menu.open_page(Menu.Page.SETTINGS)
	await _check_reach()


func test_低い窓でも_一時停止の全部の項目に届いて押せる() -> void:
	_fill()
	_menu.show_pause()
	await _check_reach()


func test_つまみの上でホイールを回すと_値は変わらず画面が動く() -> void:
	_menu.show_pause()
	await wait_process_frames(4)
	var bar: HSlider = _menu.sound._sliders[0].bar
	bar.set_value_no_signal(50.0)
	var at: Vector2 = await _reach(bar)
	var before: int = _menu._scroll.scroll_vertical
	_wheel(at, MOUSE_BUTTON_WHEEL_DOWN if before == 0 else MOUSE_BUTTON_WHEEL_UP)
	assert_ne(_menu._scroll.scroll_vertical, before)
	assert_eq(bar.value, 50.0)


func test_普通の窓と全画面では_どの画面もスクロールせずに収まる() -> void:
	_fill()
	for size: Vector2i in [NORMAL, Vector2i(1366, 768), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3440, 1440)]:
		for page: Menu.Page in [Menu.Page.SETTINGS, Menu.Page.RULES, Menu.Page.HELP]:
			for title: bool in [true, false]:
				if title:
					_menu.show_title()
					_menu.show_status("つながりませんでした。回線や招待コードを確かめて、もう一度試してください。")
				else:
					_menu.show_pause()
				_menu.open_page(page)
				await _resize(size)
				assert_false(_menu._columns.vertical, "2本の柱が横に並ぶ")
				assert_false(_menu._scroll.get_v_scroll_bar().visible, "%s でスクロールしない" % size)
				assert_lte(_menu._pane.get_global_rect().end.x, float(size.x))


func test_大きい窓では_文字もボタンも同じ割合で大きくなる() -> void:
	await _resize(NORMAL)
	var before: Rect2 = _menu._start.get_global_rect()
	await _resize(Vector2i(1920, 1080))
	var after: Rect2 = _menu._start.get_global_rect()
	assert_almost_eq(after.size.x / before.size.x, 1.5, 0.02)
	assert_almost_eq(after.size.y / before.size.y, 1.5, 0.05)
	assert_eq(_menu._start.get_theme_font_size("font_size"), 30)
	await _resize(NORMAL)
	assert_eq(_menu._start.get_global_rect(), before, "戻すと元に戻る")


## 横にはスクロールできないので、はみ出した所は見ることも押すこともできない。
func test_狭い窓でも_横にはみ出さない() -> void:
	_fill()
	for width: int in [480, 560, 800, 959, 960, 1280]:
		for page: Menu.Page in [Menu.Page.SETTINGS, Menu.Page.RULES, Menu.Page.HELP]:
			for title: bool in [true, false]:
				if title:
					_menu.show_title()
				else:
					_menu.show_pause()
				_menu.open_page(page)
				await _resize(Vector2i(width, 720))
				var right: float = width
				if _menu._scroll.get_v_scroll_bar().visible:
					right = _menu._scroll.get_v_scroll_bar().get_global_rect().position.x
				for item: Control in _shown():
					assert_between(item.get_global_rect().end.x, 0.0, right + 0.5, "幅%dで右端まで見える: %s" % [width, item])


func test_視野角の桁が増えても_つまみの長さは変わらない() -> void:
	_menu.show_pause()
	_menu.display.show_fov(Settings.MIN_FOV)
	await _resize(NORMAL)
	assert_eq(_menu.display._fov_number.text, "80°")
	var length: float = _menu.display._fov_bar.size.x
	for fov: float in [Settings.DEFAULT_FOV, Settings.MAX_FOV]:
		_menu.display.show_fov(fov)
		await wait_process_frames(2)
		assert_eq(_menu.display._fov_bar.size.x, length)
	assert_eq(_menu.display._fov_number.text, "120°")


func test_設定と操作方法は_1つずつ開き_もう一度押すと閉じる() -> void:
	await _resize(NORMAL)
	assert_false(_menu._pane.visible, "タイトルでは閉じている")
	var start: Rect2 = _menu._start.get_global_rect()
	for step: Array in [[Menu.Page.SETTINGS, Menu.Page.SETTINGS], [Menu.Page.HELP, Menu.Page.HELP], [Menu.Page.HELP, Menu.Page.NONE]]:
		var at: Vector2 = _menu._page_buttons[step[0]].get_global_rect().get_center()
		_click(at, true)
		_click(at, false)
		await wait_process_frames(2)
		for page: Menu.Page in _menu._pages:
			assert_eq(_menu._pages[page].is_visible_in_tree(), page == step[1])
			assert_eq(_menu._page_buttons[page].button_pressed, page == step[1])
		assert_eq(_menu._start.get_global_rect(), start, "左の柱は動かない")
	_menu.show_pause()
	assert_true(_menu._pages[Menu.Page.SETTINGS].is_visible_in_tree(), "一時停止では設定を開いて出す")


func test_狭い窓では_押した設定が見える所まで動く() -> void:
	await _resize(Vector2i(600, 300))
	_menu._page_buttons[Menu.Page.SETTINGS].pressed.emit()
	await wait_process_frames(4)
	assert_almost_eq(_menu._pane.get_global_rect().position.y, 0.0, 1.0)


func test_ボットの強さは_タイトルでは始めるボタンの下_一時停止では設定にある() -> void:
	_menu.show_title()
	_menu.open_page(Menu.Page.SETTINGS)
	var shown: Callable = func() -> int: return [_menu._title_level, _menu.bots.level].filter(func(row: BotLevelRow) -> bool: return row.is_visible_in_tree()).size()
	assert_eq(shown.call(), 1, "同じものを2か所に出さない")
	_menu.show_pause()
	assert_eq(shown.call(), 1)


func test_照準は_選んでいないものを押したときだけ切り替わる() -> void:
	_menu.show_pause()
	_menu.display.show_reticle(false)
	await _resize(NORMAL)
	watch_signals(_menu.display)
	for step: Array in [[false, 0], [true, 1], [true, 1], [false, 2]]:
		var at: Vector2 = (_menu.display._reticle_buttons.find_key(step[0]) as Button).get_global_rect().get_center()
		_click(at, true)
		_click(at, false)
		assert_signal_emit_count(_menu.display, "reticle_pressed", step[1])
		for button: Button in _menu.display._reticle_buttons:
			assert_eq(button.button_pressed, _menu.display._reticle_buttons[button] == step[0])


func test_キーボードだけで_選んで始められる() -> void:
	await _resize(NORMAL)
	watch_signals(_menu)
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	assert_signal_not_emitted(_menu, "start_pressed", "選び始めるまでは、何も押さない")
	_key(KEY_DOWN)
	assert_eq(_window.gui_get_focus_owner(), _menu._start)
	_key(KEY_ENTER)
	assert_signal_emit_count(_menu, "start_pressed", 1)
	_menu.show_pause()
	await wait_process_frames(2)
	assert_null(_window.gui_get_focus_owner(), "隠れたボタンは選ばれたままにならない")
	_key(KEY_SPACE)
	assert_signal_not_emitted(_menu, "resume_pressed", "試合中に押していた Space で戻ってしまわない")
	_key(KEY_DOWN)
	assert_eq(_window.gui_get_focus_owner(), _menu._resume)
	_key(KEY_SPACE)
	assert_signal_emit_count(_menu, "resume_pressed", 1)


func test_スキンを選んでいる間は_後ろのボタンをキーボードで押せない() -> void:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	_window.add_child(main)
	_menu.visible = false
	await _resize(NORMAL)
	watch_signals(main.menu)
	main.menu._skin.grab_focus()
	main.menu._skin.pressed.emit()
	assert_null(_window.gui_get_focus_owner())
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	_key(KEY_SPACE)
	assert_signal_emit_count(main.menu, "skin_pressed", 1)
	assert_signal_not_emitted(main.menu, "start_pressed")
	_key(KEY_ESCAPE)
	assert_false(main.skins.visible)
	_key(KEY_DOWN)
	assert_eq(_window.gui_get_focus_owner(), main.menu._start, "閉じると、また選べる")


func test_招待コードがそろうと_部屋に入るボタンが目立つ() -> void:
	_menu.online.code = "ABC23"
	assert_eq(_menu.online._join.theme_type_variation, &"")
	_menu.online.code = "ABC234"
	assert_eq(_menu.online._join.theme_type_variation, &"Ready")


func test_コピーできなければ_自分でコピーできるようにURLを出す() -> void:
	_menu.invite.show_room("ABC234", "https://example.com/?room=ABC234")
	_menu.show_pause()
	_menu.invite.show_copied(true)
	assert_false(_menu.invite._url.visible)
	_menu.invite.show_copied(false)
	assert_true(_menu.invite._url.is_visible_in_tree())
	assert_eq(_menu.invite._url.get_selected_text(), "https://example.com/?room=ABC234")


func test_一時停止の間も_体力と残り時間が_何を開いていても見える() -> void:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false) # 時間はテストが進める
	var session: SoloSession = SoloSession.new("テスト", 1, SeededRandom.new(1))
	main._joining = session
	session.entered.connect(main._on_entered)
	session.open()
	for i: int in 10:
		main._physics_process(1.0 / 60.0)
	main.pause()
	var latest: Snapshot = main.play.buffer.latest()
	latest.find(main.play.session.my_id).hp = 25
	latest.clock.left = 9.2
	main._process(0.0)
	assert_eq([main.menu.match_state._health.text, main.menu.match_state._health_bar.value, main.menu.match_state._round.text, main.menu.match_state._left.text], ["25", 25.0, "ラウンド 1", "残り 0:10"])
	for page: Menu.Page in [Menu.Page.NONE, Menu.Page.SETTINGS, Menu.Page.HELP]:
		main.menu.open_page(page)
		await wait_process_frames(2)
		for shown: Control in [main.menu.match_state._health, main.menu.match_state._health_bar, main.menu.match_state._left]:
			assert_true(shown.is_visible_in_tree())
			assert_false(main.menu._pane.visible and shown.get_global_rect().intersects(main.menu._pane.get_global_rect()), "右の柱に隠れない")
	latest.clock.resting = true
	latest.clock.left = 5.5
	main._process(0.0)
	assert_eq([main.menu.match_state._round.text, main.menu.match_state._left.text], ["次のマップの投票まで", "6秒"])
	latest.clock.voting = true
	main._process(0.0)
	assert_eq([main.menu.match_state._round.text, main.menu.match_state._left.text], ["投票の締め切りまで", "6秒"])


func test_操作方法に_視点の動かし方と_一時停止のしかたがある() -> void:
	_menu.open_page(Menu.Page.HELP)
	var texts: Array = _shown().filter(func(item: Control) -> bool: return item is Label).map(func(item: Control) -> String: return (item as Label).text)
	for text: String in ["視点を動かす", "マウス", "一時停止と設定", "Esc"]:
		assert_has(texts, text)


func test_初めて開いた人にだけ_操作方法を開いて見せる() -> void:
	var saved: Settings = Settings.read()
	for known: bool in [false, true]:
		if known:
			saved.save()
		elif FileAccess.file_exists(Settings.path):
			DirAccess.remove_absolute(Settings.path)
		var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
		add_child_autofree(main)
		assert_eq(main.menu._pages[Menu.Page.HELP].is_visible_in_tree(), not known)

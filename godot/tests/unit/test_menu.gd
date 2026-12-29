extends GutTest
## 低い窓でも、タイトルと一時停止の全部の項目に、ホイールで届いて押せるかを確かめる。

const LOW: Vector2i = Vector2i(800, 280)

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


func _scroll(shade: Control) -> ScrollContainer:
	return shade.find_children("*", "ScrollContainer", true, false)[0]


## 見えるまでホイールを下へ回し、枠の中に全部入ったら真ん中を返す。
func _reach(scroll: ScrollContainer, item: Control) -> Vector2:
	var frame: Rect2 = scroll.get_global_rect().grow(1.0) # 枠の高さの端数ぶん
	for i: int in 60:
		if frame.encloses(item.get_global_rect()):
			break
		_wheel(frame.get_center(), MOUSE_BUTTON_WHEEL_DOWN)
		await wait_process_frames(1)
	assert_true(frame.encloses(item.get_global_rect()), "%s に届く" % item)
	return item.get_global_rect().get_center()


func _check(shade: Control) -> void:
	await wait_process_frames(3)
	var scroll: ScrollContainer = _scroll(shade)
	assert_true(Rect2(Vector2.ZERO, LOW).encloses(scroll.get_global_rect()), "板が窓に収まる")
	var items: Array[Control] = []
	for item: Node in scroll.get_child(0).find_children("*", "Control", true, false):
		if (item is Button or item is HSlider) and (item as Control).is_visible_in_tree():
			items.append(item)
	assert_gt(items.size(), 4)
	for item: Control in items:
		var at: Vector2 = await _reach(scroll, item)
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


func test_低い窓でも_タイトルの全部の項目に届いて押せる() -> void:
	_menu.show_title()
	await _check(_menu._title)


func test_低い窓でも_一時停止の全部の項目に届いて押せる() -> void:
	_menu.show_invite("ABC234", "https://example.com/?room=ABC234") # 招待の欄が出る、いちばん長いとき
	_menu.show_pause()
	await _check(_menu._pause)


func test_つまみの上でホイールを回すと_値は変わらず画面が動く() -> void:
	_menu.show_pause()
	await wait_process_frames(3)
	var scroll: ScrollContainer = _scroll(_menu._pause)
	var bar: HSlider = _menu._sliders[2].bar
	bar.set_value_no_signal(50.0)
	var at: Vector2 = await _reach(scroll, bar)
	var before: int = scroll.scroll_vertical
	_wheel(at, MOUSE_BUTTON_WHEEL_DOWN)
	assert_gt(scroll.scroll_vertical, before)
	assert_eq(bar.value, 50.0)


func test_普通の窓では_タイトルもスクロールしない() -> void:
	_window.size = Vector2i(1280, 720)
	_menu.show_title()
	await wait_process_frames(3)
	assert_false(_scroll(_menu._title).get_v_scroll_bar().visible)


func test_窓を縮めても戻しても_板が窓に合う() -> void:
	_menu.show_pause()
	_window.size = Vector2i(1280, 720)
	await wait_process_frames(3)
	var scroll: ScrollContainer = _scroll(_menu._pause)
	assert_false(scroll.get_v_scroll_bar().visible, "広い窓ではスクロールしない")
	var tall: float = scroll.size.y
	_window.size = LOW
	await wait_process_frames(3)
	assert_lt(scroll.get_global_rect().end.y, float(LOW.y))
	assert_true(scroll.get_v_scroll_bar().visible)
	_window.size = Vector2i(1280, 720)
	await wait_process_frames(3)
	assert_eq(scroll.size.y, tall)

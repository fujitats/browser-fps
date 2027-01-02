extends GutTest
## いつも走ることと、Shift・C・Ctrl のどれでもしゃがみとスライディングができることを、本物の入口(main.tscn)へのキー入力で確かめる。

const DT: float = 1.0 / 60.0
const LOW_KEYS: Array[Key] = [KEY_SHIFT, KEY_C, KEY_CTRL]

var _main: Main
var _body: PlayerBody
var _time: float = 0.0


func before_each() -> void:
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(_main)
	_main.start()
	await wait_process_frames(4)
	_main.set_physics_process(false) # 時間はテストが進める
	_main.holds_mouse = func() -> bool: return true
	_main.play = Play.new(SoloSession.new("テスト", 0, SeededRandom.new(1)))
	_run(2)
	_stand_at_open()


## 壁に当たらない、広い所に立つ。
func _stand_at_open() -> void:
	_body = PlayerBody.at(-18.0, 0.0, 18.0)
	_body.on_ground = true
	_main.play.body = _body
	_main.play.yaw = 0.0
	_main.play.controls.release_all()
	_main._held.clear()


func _run(frames: int) -> void:
	for i: int in frames:
		_time += DT
		_main.play.tick(DT, _time)


func _key(code: Key, pressed: bool = true) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	_main._input(event)


func _button(index: MouseButton, pressed: bool = true) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	_main._input(event)


## frames フレームの間の平均の速さ(m/秒)。
func _speed(frames: int = 10) -> float:
	var from: Vector2 = Vector2(_body.x, _body.z)
	_run(frames)
	return from.distance_to(Vector2(_body.x, _body.z)) / (frames * DT)


func test_移動キーだけで_どの向きへも走る() -> void:
	for keys: Array in [[KEY_W], [KEY_D], [KEY_S], [KEY_A], [KEY_W, KEY_D]]:
		_stand_at_open()
		for key: Key in keys:
			_key(key)
		assert_almost_eq(_speed(), Rules.SPRINT_SPEED, 0.01, str(keys))


func test_撃っていても_右ボタンを押していても走る() -> void:
	_key(KEY_W)
	_button(MOUSE_BUTTON_LEFT)
	assert_almost_eq(_speed(), Rules.SPRINT_SPEED, 0.01, "連射中")
	_button(MOUSE_BUTTON_LEFT, false)
	_button(MOUSE_BUTTON_RIGHT)
	_run(20)
	assert_true(_main.play.controls.scoping)
	assert_almost_eq(_speed(), Rules.SPRINT_SPEED, 0.01, "スコープ中")


func test_走っている間に押すと滑り_離すと立つ() -> void:
	for key: Key in LOW_KEYS:
		_stand_at_open()
		_key(KEY_W)
		_run(5)
		_key(key)
		_run(2)
		assert_true(_body.sliding, OS.get_keycode_string(key))
		_run(10)
		_key(key, false)
		_run(10)
		assert_eq([_body.sliding, _body.crouch], [false, 0.0], OS.get_keycode_string(key))


func test_止まっている間に押すとしゃがみ_そのまま動くとしゃがみ歩きになる() -> void:
	for key: Key in LOW_KEYS:
		_stand_at_open()
		_key(key)
		_run(10)
		assert_eq([_body.sliding, _body.crouch], [false, 1.0], OS.get_keycode_string(key))
		_key(KEY_W)
		assert_almost_eq(_speed(), Rules.CROUCH_SPEED, 0.01, OS.get_keycode_string(key))
		assert_false(_body.sliding, "押し直すまで滑らない")


## 撃ち合いで横や後ろへ動きながら低くなるときに、勝手に滑らない。
func test_横や後ろへ走っている間に押すと_しゃがむ() -> void:
	for way: Key in [KEY_A, KEY_S]:
		_stand_at_open()
		_key(way)
		_run(5)
		_key(KEY_SHIFT)
		_run(10)
		assert_eq([_body.sliding, _body.crouch], [false, 1.0], OS.get_keycode_string(way))


func test_跳んでいる間に押すと_着地で滑り出す() -> void:
	_key(KEY_W)
	_run(5)
	_key(KEY_SPACE)
	_run(5)
	_key(KEY_SPACE, false)
	_key(KEY_SHIFT)
	_run(5)
	assert_false(_body.sliding, "空中では低くなるだけ")
	for i: int in 60:
		_run(1)
		if _body.on_ground:
			break
	_run(1)
	assert_true(_body.sliding)

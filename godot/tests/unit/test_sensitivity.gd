extends GutTest
## マウスの感度の設定が、視点の回り方・保存・既定に戻すボタンに届くかを確かめる。

const NORMAL: Settings.Sensitivity = Settings.Sensitivity.NORMAL
const SCOPE: Settings.Sensitivity = Settings.Sensitivity.SCOPE

var _main: Main
var _saved: Settings


func before_each() -> void:
	_saved = Settings.read()
	Settings.new().save() # 初めて開いたときの設定から始める
	_main = _open()


func after_each() -> void:
	_saved.save()


func _open() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false)
	main.holds_mouse = func() -> bool: return true
	return main


func _start() -> void:
	var session: SoloSession = SoloSession.new("テスト", 1, SeededRandom.new(1))
	_main._joining = session
	session.entered.connect(_main._on_entered)
	session.open()


func _slider(main: Main, kind: Settings.Sensitivity) -> SensitivitySection.Bar:
	for slider: SensitivitySection.Bar in main.menu.sensitivity._sliders:
		if slider.kind == kind:
			return slider
	return null


func _values(main: Main) -> Array[float]:
	return [main._settings.sensitivities[NORMAL], main._settings.sensitivities[SCOPE]] as Array[float]


func _texts(main: Main) -> Array[String]:
	return [_slider(main, NORMAL).field.text, _slider(main, SCOPE).field.text] as Array[String]


func _reset_button() -> Button:
	var found: Array[Node] = _main.menu.find_children("*", "Button", true, false).filter(func(button: Button) -> bool: return button.text == "既定に戻す")
	assert_eq(found.size(), 1)
	return found[0]


## マウスを右へ100、下へ50動かしたときに、視点が回った角度
func _turned(scoping: bool) -> Vector2:
	_main.play.controls.scoping = scoping
	_main.play.yaw = 0.0
	_main.play.pitch = 0.0
	var moved: InputEventMouseMotion = InputEventMouseMotion.new()
	moved.relative = Vector2(100.0, 50.0)
	_main._input(moved)
	return Vector2(_main.play.yaw, _main.play.pitch)


func _assert_turned(normal: float, scope: float, why: String) -> void:
	var base: Vector2 = Vector2(-0.22, -0.11) # 感度の設定がなかったときの速さ
	for pair: Array in [[false, base * normal], [true, base * normal * ArenaView.scope_sensitivity() * scope]]:
		var turned: Vector2 = _turned(pair[0])
		var wanted: Vector2 = pair[1]
		assert_almost_eq(turned.x, wanted.x, 1e-5, why)
		assert_almost_eq(turned.y, wanted.y, 1e-5, why)


func _type(field: LineEdit, text: String) -> void:
	field.text = text
	field.text_changed.emit(text)


func test_初めは_設定がなかったときと同じ速さ() -> void:
	_start()
	assert_eq(_texts(_main), ["1.00", "1.00"] as Array[String])
	_assert_turned(1.0, 1.0, "初め")


func test_つまみを動かすと_試合中でもすぐに_左右と上下の速さが変わる() -> void:
	_start()
	_slider(_main, NORMAL).bar.value = 2.0
	_assert_turned(2.0, 1.0, "スコープ中も同じ割合で変わる")
	_slider(_main, SCOPE).bar.value = 0.5
	_assert_turned(2.0, 0.5, "スコープ中の設定は、スコープ中だけに効く")
	assert_eq(_texts(_main), ["2.00", "0.50"] as Array[String])


func test_次に開いても残る() -> void:
	_slider(_main, NORMAL).bar.value = 0.35
	_slider(_main, SCOPE).bar.value = 1.8
	var next: Main = _open()
	assert_almost_eq(_values(next)[0], 0.35, 1e-6)
	assert_almost_eq(_values(next)[1], 1.8, 1e-6)
	assert_eq(_texts(next), ["0.35", "1.80"] as Array[String])
	assert_almost_eq(_slider(next, SCOPE).bar.value, 1.8, 1e-6)


func test_既定に戻すと_両方が初めの速さに戻り_保存される() -> void:
	_start()
	_slider(_main, NORMAL).bar.value = 3.0
	_slider(_main, SCOPE).bar.value = 0.1
	_reset_button().pressed.emit()
	_assert_turned(1.0, 1.0, "戻した後")
	assert_eq(_texts(_main), ["1.00", "1.00"] as Array[String])
	assert_eq(_values(_open()), [1.0, 1.0] as Array[float])


func test_数字を打つと_打ち終える前から効き_打っている字は書き換えない() -> void:
	var field: LineEdit = _slider(_main, NORMAL).field
	_main.menu.open_page(Menu.Page.SETTINGS)
	field.grab_focus()
	for step: Array in [["", 1.0], ["0", 1.0], ["0.", 1.0], ["0.4", 0.4], ["0.45", 0.45], ["２．５", 2.5]]:
		_type(field, step[0])
		assert_eq(_values(_main)[0], step[1], "「%s」" % step[0])
		assert_eq(field.text, step[0])
	field.release_focus()
	assert_eq(field.text, "2.50")


func test_打ち終えた数字は_範囲の端に寄せ_数字でなければ元に戻す() -> void:
	var field: LineEdit = _slider(_main, SCOPE).field
	for step: Array in [["9", 3.0, "3.00"], ["abc", 3.0, "3.00"], ["0", 0.1, "0.10"], ["-5", 0.1, "0.10"], ["", 0.1, "0.10"], ["1.234", 1.23, "1.23"], ["nan", 1.23, "1.23"]]:
		_type(field, step[0])
		field.text_submitted.emit(step[0])
		assert_eq(_values(_main)[1], step[1], "「%s」" % step[0])
		assert_eq(field.text, step[2])


func test_ホーム画面と一時停止で_同じ値を変えられる() -> void:
	_main.menu.open_page(Menu.Page.SETTINGS)
	assert_true(_slider(_main, NORMAL).bar.is_visible_in_tree())
	_slider(_main, NORMAL).bar.value = 1.5
	_start()
	_main.pause()
	assert_true(_slider(_main, NORMAL).bar.is_visible_in_tree())
	assert_eq(_texts(_main)[0], "1.50")


func test_壊れた値と_感度を保存する前の設定では_初めの速さになる() -> void:
	for bad: Variant in ["abc", 0, 0.09, 3.1, -1.0, NAN, INF, null, true]:
		assert_eq(Settings._sensitivity(bad), 1.0, str(bad))
	var file: ConfigFile = ConfigFile.new()
	file.set_value("player", "name", "テスト")
	file.save(Settings.path)
	for kind: Settings.Sensitivity in [NORMAL, SCOPE]:
		assert_eq(Settings.read().sensitivities[kind], 1.0)

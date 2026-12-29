extends GutTest
## 視野角と最大FPS の設定が、画面・保存・描く回数の上限に届くかを確かめる。

const DT: float = 1.0 / 60.0

var _main: Main
var _saved: Settings


func before_each() -> void:
	_saved = Settings.read()
	Settings.new().save() # 初めて開いたときの設定から始める
	_main = _open()


func after_each() -> void:
	_saved.save()
	Engine.max_fps = 0


func _open() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false) # 時間はテストが進める
	return main


func _play() -> Play:
	var session: SoloSession = SoloSession.new("テスト", 1, SeededRandom.new(1))
	_main._joining = session
	session.entered.connect(_main._on_entered)
	session.open()
	for i: int in 10:
		_main._physics_process(DT)
	assert_true(_main.play.alive)
	return _main.play


## 視野の変化が落ち着くまで描く。
func _settle() -> float:
	for i: int in 60:
		_main._process(DT)
	return _main.arena._camera.fov


func _press_fps(main: Main, text: String, at: int) -> void:
	var found: Array[Button] = []
	for button: Button in main.menu._fps_buttons:
		if button.text == text:
			found.append(button)
	assert_eq(found.size(), 2, "タイトルと一時停止の両方にある")
	found[at].button_pressed = not found[at].button_pressed
	found[at].pressed.emit()


func _chosen(main: Main) -> Array[String]:
	var names: Array[String] = []
	for button: Button in main.menu._fps_buttons:
		if button.button_pressed:
			names.append(button.text)
	return names


func test_初めは視野75度と自動() -> void:
	assert_eq(_main.arena.fov, 75.0)
	assert_eq(_main.menu._fov_numbers[0].text, "75°")
	assert_eq(_chosen(_main), ["自動", "自動"] as Array[String])
	assert_eq(Engine.max_fps, 0, "自動では上限を付けない")
	assert_eq(DisplayServer.VSYNC_ENABLED, ProjectSettings.get_setting("display/window/vsync/vsync_mode"), "ディスプレイの周期に合わせる")


func test_視野角は両方の画面に映り_次に開いても残る() -> void:
	_main.menu._fov_bars[0].value = 110.0
	assert_eq(_main.menu._fov_bars[1].value, 110.0)
	assert_eq(_main.menu._fov_numbers[1].text, "110°")
	assert_almost_eq(_settle(), 110.0, 0.01, "タイトルの背景も変わる")
	assert_eq(_open().arena.fov, 110.0)


func test_最大FPSは両方の画面に映り_次に開いても残る() -> void:
	_press_fps(_main, "144", 1)
	assert_eq(Engine.max_fps, 144)
	assert_eq(_chosen(_main), ["144", "144"] as Array[String])
	_press_fps(_main, "144", 0)
	assert_eq(_chosen(_main), ["144", "144"] as Array[String], "もう一度押しても外れない")
	Engine.max_fps = 0
	assert_eq(_chosen(_open()), ["144", "144"] as Array[String])
	assert_eq(Engine.max_fps, 144)
	_press_fps(_main, "自動", 0)
	assert_eq(Engine.max_fps, 0)


func test_壊れた値は初めに戻る() -> void:
	for bad: Variant in ["abc", 0, 49, 111, NAN, null, true]:
		assert_eq(Settings._fov(bad), Settings.DEFAULT_FOV, str(bad))
	for bad: Variant in ["60", 1, -30, 61, 60.5, null, true]:
		assert_eq(Settings._max_fps(bad), Settings.AUTO_FPS, str(bad))


func test_スコープとブリンクは_設定した視野に対する倍率で効く() -> void:
	var play: Play = _play()
	var ratio: float = ArenaView.scope_sensitivity()
	for fov: int in [75, 50, 90, 110]:
		_main.menu._fov_bars[1].value = fov
		play.controls.scoping = false
		play.body.blink_left = 0.0
		assert_almost_eq(_settle(), float(fov), 0.01)
		var wide: float = _main.arena.angle_to_pixels(0.01, 720.0)
		play.controls.scoping = true
		var scoped: float = _settle()
		assert_almost_eq(wide / _main.arena.angle_to_pixels(0.01, 720.0), ratio, 1e-4, "拡大率と、視点の速さの倍率が合う")
		play.controls.scoping = false
		play.body.blink_left = 0.1
		var blink: float = _settle()
		assert_gt(blink, float(fov))
		assert_lt(blink, 125.0, "いちばん広い視野でも、広がりすぎない")
		if fov == 75:
			assert_almost_eq(scoped, 25.0, 0.01, "初めの視野では今までと同じ")
			assert_almost_eq(blink, 87.0, 0.01, "初めの視野では今までと同じ")
		if fov == 110:
			assert_almost_eq(scoped, 44.8, 0.05, "いちばん広い視野でも、同じ倍率で拡大する")


func test_体を進める間の描画は_前と後の位置をつなぎ_復活ではつながない() -> void:
	var play: Play = _play()
	var arena: ArenaView = _main.arena
	arena.follow(play)
	var before: float = play.body.x
	play.body.x += 0.1
	arena.follow(play)
	arena.show_play(play, DT)
	assert_almost_eq(arena._camera.position.x, lerpf(before, before + 0.1, Engine.get_physics_interpolation_fraction()), 1e-4)
	assert_almost_eq(arena._eye_from.x, before, 1e-4)
	play.body = PlayerBody.at(5.0, 0.0, 5.0)
	arena.show_play(play, DT)
	assert_almost_eq(arena._camera.position.x, 5.0, 1e-4)

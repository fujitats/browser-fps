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


func _window(shape: Vector2i) -> void:
	get_window().size = shape
	await wait_process_frames(2)


## 画面の中心から端までの、横と上下の角度を2倍したもの。カメラが実際に写す範囲から求める。
func _seen() -> Vector2:
	var camera: Camera3D = _main.arena._camera
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	var corner: Vector3 = camera.project_local_ray_normal(size)
	return Vector2(rad_to_deg(2.0 * atan(corner.x / -corner.z)), rad_to_deg(2.0 * atan(-corner.y / -corner.z)))


func test_初めは16対9で上下75度に当たる視野と_自動() -> void:
	assert_eq(_main.arena.fov, 107.5)
	assert_eq(_main.menu._fov_numbers[0].text, "107.5°")
	var before: Vector2i = get_window().size
	await _window(Vector2i(1280, 720))
	_settle()
	assert_almost_eq(_seen().y, 75.0, 0.02, "今までの見え方と同じ")
	await _window(before)
	assert_eq(_chosen(_main), ["自動", "自動"] as Array[String])
	assert_eq(Engine.max_fps, 0, "自動では上限を付けない")
	assert_eq(DisplayServer.VSYNC_ENABLED, ProjectSettings.get_setting("display/window/vsync/vsync_mode"), "ディスプレイの周期に合わせる")


func test_視野角は両方の画面に映り_次に開いても残る() -> void:
	_main.menu._fov_bars[0].value = 120.0
	assert_eq(_main.menu._fov_bars[1].value, 120.0)
	assert_eq(_main.menu._fov_numbers[1].text, "120°")
	assert_almost_eq(_settle(), 120.0, 0.01, "タイトルの背景も変わる")
	assert_eq(_open().arena.fov, 120.0)


func test_視野角を保存する前の設定でも_初めの視野で開く() -> void:
	var file: ConfigFile = ConfigFile.new()
	file.set_value("player", "name", "テスト")
	file.save(Settings.path)
	assert_eq(Settings.read().fov, Settings.DEFAULT_FOV)
	assert_eq(Settings.read().player_name, "テスト")


func test_画面の縦横比が変わっても_横の角度は同じ() -> void:
	var before: Vector2i = get_window().size
	for shape: Vector2i in [Vector2i(1280, 720), Vector2i(1680, 720), Vector2i(960, 720), Vector2i(560, 720)]:
		await _window(shape)
		for fov: float in [Settings.MIN_FOV, Settings.DEFAULT_FOV, Settings.MAX_FOV]:
			_main.menu._fov_bars[0].value = fov
			_settle()
			assert_almost_eq(_seen().x, fov, 0.05, "%s で横%s度" % [shape, fov])
	await _window(before)


func test_前に保存した上下の角度は_横の角度に読み替える() -> void:
	for pair: Array in [[75, 107.5], [60, 91.5], [50, 80.0], [85, 117.0], [90, 120.0], [110, 120.0], ["abc", 107.5], [200, 107.5]]:
		var file: ConfigFile = ConfigFile.new()
		file.set_value("display", "fov", pair[0])
		file.save(Settings.path)
		var settings: Settings = Settings.read()
		assert_eq(settings.fov, float(pair[1]), "上下%s度" % pair[0])
		settings.save()
		assert_eq(Settings.read().fov, float(pair[1]), "保存し直しても、二度は読み替えない")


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
	for bad: Variant in ["abc", 0, 79, 121, NAN, null, true]:
		assert_eq(Settings._fov(bad), Settings.DEFAULT_FOV, str(bad))
	for bad: Variant in ["60", 1, -30, 61, 60.5, null, true]:
		assert_eq(Settings._max_fps(bad), Settings.AUTO_FPS, str(bad))


## 16:9 の画面での、上下の角度
func _vertical(across: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(across) / 2.0) * 9.0 / 16.0))


func test_スコープとブリンクは_設定した視野に対する倍率で効く() -> void:
	var play: Play = _play()
	var ratio: float = ArenaView.scope_sensitivity()
	for fov: float in [107.5, 80.0, 90.0, 110.0, 120.0]:
		_main.menu._fov_bars[1].value = fov
		play.controls.scoping = false
		play.body.blink_left = 0.0
		assert_almost_eq(_settle(), fov, 0.01)
		var wide: float = _main.arena.angle_to_pixels(0.01, 1280.0)
		play.controls.scoping = true
		var scoped: float = _settle()
		assert_almost_eq(wide / _main.arena.angle_to_pixels(0.01, 1280.0), ratio, 1e-4, "拡大率と、視点の速さの倍率が合う")
		play.controls.scoping = false
		play.body.blink_left = 0.1
		var blink: float = _settle()
		assert_gt(blink, fov)
		assert_lt(blink, 135.0, "いちばん広い視野でも、広がりすぎない")
		if fov == Settings.DEFAULT_FOV:
			assert_almost_eq(_vertical(scoped), 25.0, 0.01, "初めの視野では、上下の角度が今までと同じ")
			assert_almost_eq(_vertical(blink), 87.0, 0.02, "初めの視野では、上下の角度が今までと同じ")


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

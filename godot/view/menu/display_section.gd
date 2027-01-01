class_name DisplaySection
extends VBoxContainer
## 設定の「画面」。視野角・照準・最大FPS。

signal fov_changed(value: float)
signal reticle_pressed
signal max_fps_changed(value: int)

var _fov_bar: HSlider
var _fov_number: Label
var _reticle_buttons: Dictionary[Button, bool] = {}
var _fps_buttons: Dictionary[Button, int] = {}


func _init() -> void:
	for item: Control in [MenuParts.make_heading("画面"), _fov(), _reticle(), _max_fps()]:
		add_child(item)


func show_fov(value: float) -> void:
	_fov_bar.set_value_no_signal(value)
	_fov_number.text = String.num(value, 1).trim_suffix(".0") + "°"


func show_reticle(cross: bool) -> void:
	for button: Button in _reticle_buttons:
		button.set_pressed_no_signal(_reticle_buttons[button] == cross)


func show_max_fps(value: int) -> void:
	for button: Button in _fps_buttons:
		button.set_pressed_no_signal(_fps_buttons[button] == value)


func _fov() -> HBoxContainer:
	_fov_bar = MenuParts.make_bar()
	_fov_bar.min_value = Settings.MIN_FOV
	_fov_bar.max_value = Settings.MAX_FOV
	_fov_bar.step = Settings.FOV_STEP
	_fov_bar.value_changed.connect(func(value: float) -> void: fov_changed.emit(value))
	_fov_number = MenuParts.make_number()
	return MenuParts.make_row([MenuParts.make_caption("視野角"), _fov_bar, _fov_number])


func _reticle() -> HBoxContainer:
	for cross: bool in [false, true]:
		var button: Button = MenuParts.make_choice("十字" if cross else "点", func() -> void:
			var changed: bool = (_reticle_buttons.find_key(cross) as Button).button_pressed # 選ばれていたものを押すと、外れた形で届く
			show_reticle(cross)
			if changed:
				reticle_pressed.emit())
		_reticle_buttons[button] = cross
	return MenuParts.make_row([MenuParts.make_caption("照準"), _reticle_buttons.find_key(false), _reticle_buttons.find_key(true)])


func _max_fps() -> HBoxContainer:
	var choices: Array[Control] = [MenuParts.make_caption("最大FPS")]
	for fps: int in Settings.FPS_CHOICES:
		var button: Button = MenuParts.make_choice("自動" if fps == Settings.AUTO_FPS else str(fps), func() -> void:
			show_max_fps(fps)
			max_fps_changed.emit(fps))
		_fps_buttons[button] = fps
		choices.append(button)
	return MenuParts.make_row(choices)

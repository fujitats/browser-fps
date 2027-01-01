class_name SensitivitySection
extends VBoxContainer
## 設定の「マウスの感度」。

signal changed(kind: Settings.Sensitivity, value: float)

const FIELD_WIDTH: float = 68.0 # 感度の数字の欄


## マウスの感度1つ。つまみでも、数字を打っても変えられる。
class Bar extends RefCounted:
	var kind: Settings.Sensitivity
	var bar: HSlider
	var field: LineEdit


var _sliders: Array[Bar] = []


func _init() -> void:
	for item: Control in [_heading(), _slider("ふだん", Settings.Sensitivity.NORMAL), _slider("スコープ中", Settings.Sensitivity.SCOPE),
			MenuParts.make_text("「ふだん」を変えると、スコープ中も同じ割合で変わります。", "Small")]:
		add_child(item)


func show_values(values: Dictionary[Settings.Sensitivity, float]) -> void:
	for slider: Bar in _sliders:
		slider.bar.set_value_no_signal(values[slider.kind])
		if not slider.field.has_focus(): # 打っている途中の数字は書き換えない
			_write(slider)


func _write(slider: Bar) -> void:
	slider.field.text = "%.2f" % slider.bar.value


func _heading() -> HBoxContainer:
	var row: HBoxContainer = MenuParts.make_heading("マウスの感度")
	var reset: Button = Button.new()
	reset.text = "既定に戻す"
	reset.pressed.connect(func() -> void:
		for slider: Bar in _sliders:
			changed.emit(slider.kind, Settings.DEFAULT_SENSITIVITY))
	row.add_child(reset)
	return row


func _slider(caption: String, kind: Settings.Sensitivity) -> HBoxContainer:
	var slider: Bar = Bar.new()
	slider.kind = kind
	slider.bar = MenuParts.make_bar()
	slider.bar.min_value = Settings.MIN_SENSITIVITY
	slider.bar.max_value = Settings.MAX_SENSITIVITY
	slider.bar.step = Settings.SENSITIVITY_STEP
	slider.bar.value_changed.connect(func(value: float) -> void: changed.emit(kind, snappedf(value, Settings.SENSITIVITY_STEP)))
	slider.field = LineEdit.new()
	slider.field.max_length = 5
	slider.field.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.field.select_all_on_focus = true
	slider.field.add_theme_constant_override("minimum_character_width", 0)
	MenuParts.keep_size(slider.field, Vector2(FIELD_WIDTH, 0.0))
	slider.field.text_changed.connect(func(text: String) -> void:
		var value: float = _typed_number(text)
		if value >= Settings.MIN_SENSITIVITY and value <= Settings.MAX_SENSITIVITY: # 範囲の外は、打っている途中かもしれないので待つ
			slider.bar.value = value)
	slider.field.text_submitted.connect(func(_text: String) -> void: _settle(slider))
	slider.field.focus_exited.connect(_settle.bind(slider))
	_sliders.append(slider)
	return MenuParts.make_row([MenuParts.make_caption(caption), slider.bar, slider.field])


## 打ち終えた数字を決める。範囲の外は端に寄せ、数字でなければ今の値に戻す。
func _settle(slider: Bar) -> void:
	var value: float = _typed_number(slider.field.text)
	if not is_nan(value):
		slider.bar.value = value # つまみが、範囲の端に寄せる
	_write(slider)


## 全角でも読む。数字でなければ NAN。
static func _typed_number(text: String) -> float:
	var half: String = ""
	for letter: String in text.strip_edges():
		var code: int = letter.unicode_at(0)
		half += String.chr(code - 0xfee0) if code >= 0xff01 and code <= 0xff5e else letter
	half = half.replace("。", ".").replace(",", ".")
	return half.to_float() if half.is_valid_float() else NAN

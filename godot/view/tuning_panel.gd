class_name TuningPanel
extends Control
## ゲームの数値を変える、開発者向けの画面。何をどの範囲で変えられるかは Tuning が決め、ここは並べて見せるだけ。
## 変えてよいかを決めて実際に変えるのは Main で、変えたら show_values() で見せ直す。

## 数値を変えたい。values は既定と違うものだけ
signal change_wanted(values: Dictionary)
signal copy_wanted(text: String)
signal close_pressed

const WIDTH: float = 960.0
const HEIGHT: float = 0.94
const ACCENT: int = 0xe0793d
const FAINT: int = 0x9fb0cc
const WARM: int = 0xffd27a
const READ_ONLY: String = "部屋を作った人が決めた数値です。見るだけで、変えられません。"


class Row extends RefCounted:
	var item: Tuning.Item
	var label: Label
	var bar: HSlider
	var number: SpinBox
	var reset: Button


## 変えた数値をブラウザーに残すか。外すと、保存してあるものはそのままで、開いている間だけ試せる
var saving: bool:
	get:
		return _saving.button_pressed

## 参加者には見せるだけにする
var read_only: bool = false
## 見せている数値。既定と違うものだけ
var _values: Dictionary = {}
var _count: Label = _text("", 14, WARM)
var _rule: Label = _text(READ_ONLY, 14, WARM)
var _saving: CheckBox = CheckBox.new()
var _reset_all: Button
var _exchange: VBoxContainer = VBoxContainer.new()
var _sheet: TextEdit = TextEdit.new()
var _load: Button
var _message: Label = _text("", 13, WARM)
var _rows: Array[Row] = []
var _tabs: Array[Button] = []
var _pages: Array[Control] = []
var _scroll: ScrollContainer = ScrollContainer.new()


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.04, 0.055, 0.086, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Shapes.color(0x1a2130)
	style.border_color = Shapes.color(ACCENT)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	panel.add_child(column)

	var title: Label = _text("デバッグ: ゲームの数値", 20)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	for item: Control in [title, _count, _button("閉じる (F2)", close_pressed.emit)]:
		head.add_child(item)
	column.add_child(head)

	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_scroll)
	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	_scroll.add_child(body)
	body.add_child(_rule)
	body.add_child(_actions())
	_fill_exchange()
	body.add_child(_exchange)
	body.add_child(_message)
	for long: Label in [_rule, _message]:
		long.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var tabs: HFlowContainer = HFlowContainer.new()
	body.add_child(tabs)
	for group: Tuning.Group in Tuning.groups():
		var tab: Button = _button(group.name, show_page.bind(_tabs.size()))
		tab.toggle_mode = true
		var chosen: StyleBoxFlat = (tab.get_theme_stylebox("pressed") as StyleBoxFlat).duplicate()
		chosen.bg_color = Shapes.color(ACCENT)
		for state: String in ["pressed", "hover_pressed"]:
			tab.add_theme_stylebox_override(state, chosen)
		for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
			tab.add_theme_color_override(state, Shapes.color(0x1a2130))
		_tabs.append(tab)
		tabs.add_child(tab)
		var page: VBoxContainer = VBoxContainer.new()
		page.add_theme_constant_override("separation", 7)
		for item: Tuning.Item in group.items:
			page.add_child(_row(item))
		_pages.append(page)
		body.add_child(page)
	show_page(0)
	show_values({}, false)
	var fit: Callable = func() -> void:
		panel.custom_minimum_size = Vector2(minf(WIDTH, size.x), size.y * HEIGHT)
	resized.connect(fit)


## 何番目のまとまりを見せるか。
func show_page(index: int) -> void:
	for i: int in _pages.size():
		_pages[i].visible = i == index
		_tabs[i].set_pressed_no_signal(i == index)


## values は既定と違うものだけ。ないものは既定の値を見せる。
func show_values(values: Dictionary, p_read_only: bool) -> void:
	_values = values
	read_only = p_read_only
	var changed: int = _values.size()
	_count.text = "すべて既定の値です" if changed == 0 else "%d 個を既定から変えています" % changed
	_rule.visible = read_only
	_saving.visible = not read_only
	_reset_all.visible = not read_only
	_reset_all.disabled = changed == 0
	_load.disabled = read_only
	for row: Row in _rows:
		var now: Variant = _values.get(row.item.key, row.item.start)
		var same: bool = now == row.item.start
		row.bar.set_value_no_signal(now)
		row.number.set_value_no_signal(now)
		row.bar.editable = not read_only
		row.number.editable = not read_only
		row.reset.disabled = read_only or same
		row.label.add_theme_color_override("font_color", Shapes.color(0xeef2f8 if same else WARM))


func show_message(text: String) -> void:
	_message.text = text
	_message.visible = not text.is_empty()


func show_copied(ok: bool) -> void:
	show_message("今の設定を書き出して、コピーしました。" if ok else "今の設定を書き出しました。下の文字を選んで、Ctrl+C でコピーしてください。")


func _actions() -> HFlowContainer:
	_saving.text = "変えた値を保存する（外すと、今だけ試せます）"
	_saving.button_pressed = true
	_saving.focus_mode = Control.FOCUS_NONE
	_saving.add_theme_font_size_override("font_size", 14)
	_saving.toggled.connect(func(on: bool) -> void:
		if on: # 試していた今の値を、ここで残す
			change_wanted.emit(_values))
	_reset_all = _button("全部を既定に戻す", func() -> void:
		show_message("")
		change_wanted.emit({}))
	var actions: HFlowContainer = HFlowContainer.new()
	for item: Control in [_reset_all, _button("書き出し・読み込み", _toggle_exchange), _saving]:
		actions.add_child(item)
	return actions


func _toggle_exchange() -> void:
	_exchange.visible = not _exchange.visible
	show_message("")
	if _exchange.visible:
		_sheet.text = Tuning.to_text(_values)


func _fill_exchange() -> void:
	_exchange.visible = false
	_message.visible = false
	_sheet.custom_minimum_size.y = 110.0
	_sheet.add_theme_font_size_override("font_size", 13)
	_load = _button("この文字を読み込む", _read_sheet)
	var buttons: HFlowContainer = HFlowContainer.new()
	buttons.add_child(_button("今の設定を書き出してコピー", func() -> void:
		_sheet.text = Tuning.to_text(_values)
		copy_wanted.emit(_sheet.text)))
	buttons.add_child(_load)
	var help: Label = _text("既定から変えた値だけが入ります。読み込むと、書いていない値は既定に戻ります。", 12, FAINT)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for item: Control in [help, _sheet, buttons]:
		_exchange.add_child(item)


func _read_sheet() -> void:
	var reading: Tuning.Reading = Tuning.from_text(_sheet.text)
	if reading == null:
		show_message("読み込めません。書き出した文字を、{ から } まで全部入れてください。")
		return
	var lines: PackedStringArray = PackedStringArray(["%d 個の値を読み込みました。" % reading.values.size()])
	if not reading.limited.is_empty():
		lines.append("範囲の外だったので、端の値にしました: %s" % ", ".join(reading.limited))
	if not reading.skipped.is_empty():
		lines.append("読めないので飛ばしました: %s" % ", ".join(reading.skipped))
	show_message("\n".join(lines))
	change_wanted.emit(reading.values)


## 狭い窓では、つまみと戻すボタンが次の行に回る。
func _row(item: Tuning.Item) -> HFlowContainer:
	var row: Row = Row.new()
	row.item = item
	row.label = _text(item.label, 14)
	var names: VBoxContainer = VBoxContainer.new()
	names.custom_minimum_size.x = 330.0
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_stretch_ratio = 1.5
	names.add_theme_constant_override("separation", -2)
	names.add_child(row.label)
	var small: Label = _text(item.key if item.note.is_empty() else "%s　%s" % [item.note, item.key], 11, FAINT)
	small.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	names.add_child(small)
	row.bar = HSlider.new()
	row.bar.custom_minimum_size.x = 130.0
	row.bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.bar.scrollable = false # 画面を送るホイールで、値が変わらないようにする
	row.bar.focus_mode = Control.FOCUS_NONE
	row.number = SpinBox.new()
	row.number.custom_minimum_size.x = 130.0
	row.number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.number.suffix = item.unit
	row.number.select_all_on_focus = true
	for field: Range in [row.bar, row.number]:
		field.min_value = item.low
		field.max_value = item.high
		field.step = item.step
		field.value_changed.connect(_want.bind(item))
	row.reset = _button("既定 %s に戻す" % str(item.start).trim_suffix(".0"), func() -> void: _want(item.start, item))
	row.reset.custom_minimum_size.x = 130.0
	row.reset.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_rows.append(row)
	var line: HFlowContainer = HFlowContainer.new()
	line.add_theme_constant_override("h_separation", 12)
	for part: Control in [names, row.number, row.bar, row.reset]:
		line.add_child(part)
	return line


func _want(value: float, item: Tuning.Item) -> void:
	show_message("")
	change_wanted.emit(_values.merged({item.key: value}, true))


static func _text(text: String, font_size: int, rgb: int = 0xeef2f8) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Shapes.color(rgb))
	return label


func _button(text: String, pressed: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	button.pressed.connect(pressed)
	return button

class_name RoomBrowser
extends ColorRect
## 開いている部屋の一覧の画面。1行が1つの部屋で、右のボタンを押すと入る。

signal chosen(code: String)
signal closed

const PANEL_SIZE: Vector2 = Vector2(760.0, 520.0)
const MAP_NAMES: Dictionary[int, String] = {1: "屋上の町", 2: "塩の段丘", 3: "織り路地"}
const QUIET: int = 0x9fb0cc


## 一覧の1行。
class Row extends PanelContainer:
	var code: String
	var title: Label = Label.new()
	var detail: Label = Label.new()
	var count: Label = Label.new()
	var enter: Button = Button.new()

	func _init() -> void:
		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.bg_color = Shapes.color(0x253048)
		style.set_corner_radius_all(6)
		style.set_content_margin_all(10)
		add_theme_stylebox_override("panel", style)
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override("separation", 14)
		add_child(line)
		var texts: VBoxContainer = VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.clip_text = true # 長い名前で、ボタンを外へ押し出さない
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		detail.clip_text = true
		detail.add_theme_font_size_override("font_size", 13)
		detail.add_theme_color_override("font_color", Shapes.color(QUIET))
		texts.add_child(title)
		texts.add_child(detail)
		enter.focus_mode = Control.FOCUS_NONE
		enter.custom_minimum_size = Vector2(112.0, 40.0)
		enter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for item: Control in [texts, count, enter]:
			line.add_child(item)

	func show_card(card: RoomCard) -> void:
		code = card.code
		title.text = card.name + " の部屋"
		var left: int = ceili(card.left)
		detail.text = "%s　%s" % [MAP_NAMES.get(card.map, "マップ %d" % card.map),
			"次のラウンドまで %d秒" % left if card.resting else "残り %d:%02d" % [floori(left / 60.0), left % 60]]
		count.text = "%d / %d人" % [card.humans, card.max_humans]
		enter.disabled = not card.can_enter()
		enter.text = "入れません" if not card.same_version else "満員" if card.is_full() else "入る"
		enter.tooltip_text = "" if card.same_version else "ゲームの版が違います。ページを再読み込みしてください。"
		if not card.same_version:
			detail.text = "ゲームの版が違います。再読み込みすると入れることがあります。"


var _panel: PanelContainer = PanelContainer.new()
var _rows_box: VBoxContainer = VBoxContainer.new()
var _message: Label = Label.new()
var _close: Button = Button.new()
var _rows: Dictionary[int, Row] = {}


func _init() -> void:
	color = Color(0.04, 0.055, 0.086, 0.86)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Shapes.color(0x1a2130)
	style.border_color = Shapes.color(0x34415c)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
	var heading: Label = Label.new()
	heading.text = "開いている部屋"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 22)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 8)
	var inside: VBoxContainer = VBoxContainer.new()
	inside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inside.add_child(_rows_box)
	inside.add_child(_message)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(inside)
	var hint: Label = Label.new()
	hint.text = "一覧は自動で新しくなります。"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Shapes.color(QUIET))
	_close.text = "閉じる"
	_close.focus_mode = Control.FOCUS_NONE
	_close.custom_minimum_size.x = 200.0
	_close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_close.pressed.connect(close)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	for item: Control in [heading, scroll, hint, _close]:
		column.add_child(item)
	_panel.add_child(column)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	_panel.size = PANEL_SIZE.min(size * 0.97)
	_panel.position = (size - _panel.size) / 2.0


func open() -> void:
	visible = true


func close() -> void:
	visible = false
	closed.emit()


## 行は使い回す。作り直すと、押している途中のボタンが消える。
func show_list(list: RoomList) -> void:
	for link: int in _rows.keys():
		if not list.cards.has(link):
			_rows[link].queue_free()
			_rows_box.remove_child(_rows[link])
			_rows.erase(link)
	for link: int in list.cards:
		if not _rows.has(link):
			var row: Row = Row.new()
			row.enter.pressed.connect(func() -> void: chosen.emit(row.code))
			_rows[link] = row
			_rows_box.add_child(row)
		_rows[link].show_card(list.cards[link])
	if not list.problem.is_empty():
		_message.text = list.problem
	elif not list.cards.is_empty():
		_message.text = ""
	else:
		_message.text = "部屋を探しています…" if list.searching else "今、開いている部屋はありません。「部屋を作る」で始められます。"
	_message.visible = not _message.text.is_empty()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()

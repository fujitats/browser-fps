class_name RoomBrowser
extends ColorRect
## 開いている部屋の一覧の画面。1行が1つの部屋で、右のボタンを押すと入る。

signal chosen(code: String)
signal closed

const PANEL_SIZE: Vector2 = Vector2(760.0, 520.0)
const ENTER_SIZE: Vector2 = Vector2(112.0, 40.0)


## 一覧の1行。
class Row extends PanelContainer:
	var code: String
	var title: FaceLabel = FaceLabel.new()
	var detail: Label = Label.new()
	## 既定と違うルール。なければ出さない
	var rules: Label = Label.new()
	var count: Label = Label.new()
	var enter: Button = Button.new()

	func _init() -> void:
		theme_type_variation = "Card"
		var line: HBoxContainer = HBoxContainer.new()
		add_child(line)
		var texts: VBoxContainer = VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.clip_text = true # 長い名前で、ボタンを外へ押し出さない
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		detail.clip_text = true
		detail.theme_type_variation = "Small"
		rules.clip_text = true
		rules.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		rules.mouse_filter = Control.MOUSE_FILTER_PASS # 入りきらない分は、カーソルを合わせると出る
		texts.add_child(title)
		texts.add_child(detail)
		texts.add_child(rules)
		enter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for item: Control in [texts, count, enter]:
			line.add_child(item)

	func show_card(card: RoomCard) -> void:
		code = card.code
		title.tell([card.look, card.name + " の部屋"])
		var left: int = ceili(card.left)
		detail.text = "%s　%s" % [Arena.name_of(card.map),
			"次のラウンドまで %d秒" % left if card.resting else "残り %d:%02d" % [floori(left / 60.0), left % 60]]
		rules.text = "ルール: " + "・".join(card.room.differences())
		rules.tooltip_text = "\n".join(card.room.differences())
		rules.visible = not card.room.differences().is_empty()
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
var _scale: float = 0.0


func _init() -> void:
	color = Color(0.0, 0.0, 0.0, 0.5)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_panel.theme_type_variation = "Pane"
	add_child(_panel)
	var heading: Label = Label.new()
	heading.text = "開いている部屋"
	heading.theme_type_variation = "Title"
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var inside: VBoxContainer = VBoxContainer.new()
	inside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inside.add_child(_rows_box)
	inside.add_child(_message)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true # キーボードで選んだ部屋が、いつも見えるようにする
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(inside)
	var hint: Label = Label.new()
	hint.text = "一覧は自動で新しくなります。"
	hint.theme_type_variation = "Small"
	_close.text = "閉じる"
	_close.pressed.connect(close)
	var column: VBoxContainer = VBoxContainer.new()
	for item: Control in [heading, scroll, hint, _close]:
		column.add_child(item)
	_panel.add_child(column)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	var fitted: float = Menu.scale_for(size)
	if fitted != _scale:
		_scale = fitted
		theme = MenuLook.theme(fitted)
		for row: Row in _rows.values():
			row.enter.custom_minimum_size = ENTER_SIZE * fitted
	_panel.size = (PANEL_SIZE * fitted).min(size * 0.97)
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
			row.enter.custom_minimum_size = ENTER_SIZE * _scale
			_rows[link] = row
			_rows_box.add_child(row)
		_rows[link].show_card(list.cards[link])
	if not list.problem.is_empty():
		_message.text = list.problem
	elif list.missed > 0:
		_message.text = "%s、この回線からはつながりません。別の回線で試してください。" % ("部屋はありますが" if list.cards.is_empty() else "ほかにも部屋はありますが")
	elif not list.cards.is_empty():
		_message.text = ""
	else:
		_message.text = "部屋を探しています…" if list.searching else "今、開いている部屋はありません。「部屋を作る」で始められます。"
	_message.visible = not _message.text.is_empty()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
	elif visible and event.is_pressed() and get_viewport().gui_get_focus_owner() == null:
		for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right"]:
			if event.is_action(action): # 何も選んでいなければ、入れる部屋から選び始める
				_first().grab_focus()
				get_viewport().set_input_as_handled()
				return


func _first() -> Button:
	for row: Row in _rows.values():
		if not row.enter.disabled:
			return row.enter
	return _close

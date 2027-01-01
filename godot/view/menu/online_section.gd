class_name OnlineSection
extends VBoxContainer
## タイトルの「オンライン対戦」。部屋を作る・入る・一覧を見る。

signal create_pressed
signal join_pressed
signal browse_pressed

## 知らない人とつながる前に知らせること
const BROWSE_NOTE: String = "見るだけで、相手に IP アドレスが伝わることがあります"
const LISTED_NOTE: String = "一覧に出すと誰でも入れ、IP アドレスも伝わります"

var _create: Button
var _join: Button
var _browse: Button
var _with_bots: CheckBox = CheckBox.new()
var _listed: CheckBox = CheckBox.new()
var _code: LineEdit = LineEdit.new()

var with_bots: bool:
	get:
		return _with_bots.button_pressed

## 作る部屋を、開いている部屋の一覧に出すか
var listed: bool:
	get:
		return _listed.button_pressed

## 相手から受け取った招待コード
var code: String:
	get:
		return _code.text
	set(value):
		_code.text = value
		_show_ready()


func _init() -> void:
	_create = MenuParts.make_button("部屋を作る", create_pressed)
	_join = MenuParts.make_button("部屋に入る", join_pressed)
	_with_bots.text = "ボットも入れる"
	_listed.text = "一覧に出す"
	_listed.tooltip_text = "外すと、招待した人だけが入れます。"
	_listed.button_pressed = true
	_browse = MenuParts.make_button("開いている部屋を見る", browse_pressed)
	var choices: VBoxContainer = MenuParts.make_tight([_with_bots, _listed])
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.placeholder_text = "招待コード"
	_code.max_length = Network.CODE_LENGTH
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.text_changed.connect(_raise_code)
	_code.text_submitted.connect(func(_text: String) -> void:
		if not _join.disabled:
			join_pressed.emit())
	for item: Control in [MenuParts.make_heading("オンライン対戦"), MenuParts.make_tight([_browse, MenuParts.make_note(BROWSE_NOTE)]), MenuParts.make_tight([MenuParts.make_row([_create, choices]), MenuParts.make_note(LISTED_NOTE)]), MenuParts.make_row([_join, _code])]:
		add_child(item)


## 始める準備をしている間は、もう一度押せないようにする。
func set_busy(busy: bool) -> void:
	for button: Button in [_create, _join, _browse]:
		button.disabled = busy


## 招待コードは大文字で見せる。
func _raise_code(text: String) -> void:
	var caret: int = _code.caret_column
	_code.text = text.to_upper()
	_code.caret_column = caret
	_show_ready()


## 招待コードがそろったら、「部屋に入る」を主なボタンと同じ色にする。
func _show_ready() -> void:
	_join.theme_type_variation = "" if Network.normalize_code(_code.text).is_empty() else "Ready"

class_name RulesPage
extends VBoxContainer
## 部屋のルールを選ぶ画面。選べるものは RoomRules から読む。部屋に入った人には、今のルールを見せるだけで、選ばせない。

signal changed(room: RoomRules)

const COLUMNS: int = 3
const OWN_NOTE: String = "部屋と、1人で遊ぶときに使います。試合の途中で変えると、すぐに全員に伝わります。"
const GUEST_NOTE: String = "変えられるのは、部屋を作った人だけです。"


## ルール1つ分の段。
class Line extends HBoxContainer:
	var buttons: Dictionary[Button, Variant] = {}
	var grid: GridContainer = GridContainer.new()
	## 選べない人に見せる、今の値
	var value: Label = MenuParts.make_text("")


var _room: RoomRules = RoomRules.new()
var _lines: Dictionary[String, Line] = {}
var _note: Label = MenuParts.make_note(OWN_NOTE)


func _init() -> void:
	add_child(MenuParts.make_heading("ルール"))
	for key: String in RoomRules.KEYS:
		_lines[key] = _line(key)
		add_child(_lines[key])
	add_child(_note)
	show_rules(_room, true)


func _line(key: String) -> Line:
	var line: Line = Line.new()
	line.tooltip_text = RoomRules.NOTES[key]
	var caption: Label = MenuParts.make_caption(RoomRules.CAPTIONS[key])
	line.add_child(caption)
	line.add_child(line.grid)
	line.add_child(line.value)
	line.grid.columns = mini(COLUMNS, RoomRules.choices(key).size())
	line.grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for choice: Variant in RoomRules.choices(key):
		var button: Button = MenuParts.make_choice(RoomRules.name_of(key, choice), _choose.bind(key, choice))
		button.tooltip_text = RoomRules.NOTES[key]
		line.buttons[button] = choice
		line.grid.add_child(button)
	return line


func _choose(key: String, choice: Variant) -> void:
	var before: RoomRules = _room
	show_rules(_room.with(key, choice), true)
	if not _room.changes_from(before).is_empty():
		changed.emit(_room)


func show_rules(room: RoomRules, editable: bool) -> void:
	_room = room
	_note.text = OWN_NOTE if editable else GUEST_NOTE
	for key: String in _lines:
		var line: Line = _lines[key]
		line.grid.visible = editable
		line.value.visible = not editable
		line.value.text = RoomRules.name_of(key, room.get(key))
		for button: Button in line.buttons:
			button.set_pressed_no_signal(line.buttons[button] == room.get(key))

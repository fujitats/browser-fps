class_name BotLevelRow
extends HBoxContainer
## ボットの強さを選ぶ1段。タイトルと、一時停止の設定の両方に出す。

signal level_changed(value: BotStrength.Level)

const LEVELS: Dictionary[BotStrength.Level, String] = {BotStrength.Level.WEAK: "弱", BotStrength.Level.NORMAL: "中", BotStrength.Level.STRONG: "強"}

var _buttons: Dictionary[Button, BotStrength.Level] = {}


func _init(caption: String) -> void:
	add_child(MenuParts.make_caption(caption))
	for level: BotStrength.Level in LEVELS:
		var button: Button = MenuParts.make_choice(LEVELS[level], func() -> void:
			show_level(level)
			level_changed.emit(level))
		_buttons[button] = level
		add_child(button)


func show_level(level: BotStrength.Level) -> void:
	for button: Button in _buttons:
		button.set_pressed_no_signal(_buttons[button] == level)

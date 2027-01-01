class_name BotSection
extends VBoxContainer
## 設定の「ボット」。一時停止でだけ出す。タイトルでは「1人で遊ぶ」の下にある。

var level: BotLevelRow = BotLevelRow.new("強さ")
## 参加者にだけ出す、ボットの強さの断り
var _rule: Label = MenuParts.make_text("今は、部屋を作った人が選んだ強さです。", "Small")


func _init() -> void:
	_rule.visible = false
	for item: Control in [MenuParts.make_heading("ボット"), level, _rule]:
		add_child(item)


func show_rule(shown: bool) -> void:
	_rule.visible = shown

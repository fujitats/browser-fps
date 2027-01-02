class_name MatchState
extends VBoxContainer
## 一時停止の間も続く試合のようす。柱の下に隠れる表示の代わりに、いつも見える所へ出す。

var _health_bar: ProgressBar = ProgressBar.new()
var _health: Label
var _round: Label = MenuParts.make_text("")
var _left: Label = MenuParts.make_text("")


func _init() -> void:
	_health_bar.show_percentage = false
	_health_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_health_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	MenuParts.keep_size(_health_bar, Vector2(0.0, 8.0))
	_health = MenuParts.make_number()
	_round.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item: Control in [MenuParts.make_row([MenuParts.make_caption("体力"), _health_bar, _health]), MenuParts.make_row([_round, _left])]:
		add_child(item)


## 一時停止の画面に出す、今の体力と残り時間。
func show_match(health: int, clock: RoundClock) -> void:
	_health_bar.max_value = Rules.MAX_HP
	_health_bar.value = health
	_health.text = str(health)
	var left: int = ceili(clock.left)
	_round.text = "ラウンド %d" % clock.number
	if clock.resting:
		_round.text = "投票の締め切りまで" if clock.voting else "次のマップの投票まで" if MapVote.FIXED == 0 else "次のラウンドまで"
	_left.text = "%d秒" % left if clock.resting else "残り " + Hud.time_text(left)
	_left.add_theme_color_override("font_color", Shapes.color(Hud.WARM_COLOR if left <= Hud.HURRY_SECONDS else MenuLook.TEXT))

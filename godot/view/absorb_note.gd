class_name AbsorbNote
extends Control
## 体を吸収した瞬間の知らせ。画面の縁を淡い緑に光らせ、照準の下に、戻ったものを文字で出す。

const SECONDS: float = 1.5
const GLOW_SECONDS: float = 0.5
const GLOW_DEPTH: float = 120.0

var _left: float = 0.0
var _text: Label = Hud.make_text(22, CorpseFigure.COLOR)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.anchor_right = 1.0
	add_child(_text)
	clear()


## healed は、実際に戻った体力。満タンだったら 0 で、弾のことだけを出す。
func strike(healed: int) -> void:
	_left = SECONDS
	_text.text = "吸収　" + ("体力 +%d　" % healed if healed > 0 else "") + "弾 満タン"
	update(0.0)


func clear() -> void:
	_left = 0.0
	update(0.0)


func is_shown() -> bool:
	return _left > 0.0


func update(dt: float) -> void:
	_left = maxf(0.0, _left - dt)
	visible = is_shown()
	_text.modulate.a = minf(1.0, _left / 0.4)
	queue_redraw()


static func font_size(screen_height: float) -> int:
	return clampi(floori(screen_height * 0.035), 10, 22)


## 文字の上端(画面の上からの長さ)と、画面の高さに合う大きさを決める。文字の下端を返す。
func fit(top: float, screen_height: float) -> float:
	_text.add_theme_font_size_override("font_size", font_size(screen_height))
	_text.offset_top = top
	_text.offset_bottom = top + _text.get_minimum_size().y
	return _text.offset_bottom


func _draw() -> void:
	var glow: float = clampf(1.0 - (SECONDS - _left) / GLOW_SECONDS, 0.0, 1.0)
	if glow > 0.0:
		AimOverlay.draw_edge(self, Shapes.color(CorpseFigure.COLOR, 0.55 * glow * glow), GLOW_DEPTH * minf(1.0, size.y / 720.0))

class_name BountyMark
extends Control
## 懸賞金がかかっている人の印。得点の表の、ラウンドのポイントの左の空きに描く銀色の的。表の大きさは変えない。倒した瞬間の点(KillMark)にも、同じ的を描く。

## 的の外側の半径(文字の大きさに対する割合)
const REACH: float = 0.5

var _mine: bool


## mine は、自分の行か。明るい帯の上なので、暗い色で描く。
func _init(mine: bool) -> void:
	_mine = mine
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## 印が収まる所。マスの左上から見た位置。
func area() -> Rect2:
	var side: float = (get_parent() as Label).get_theme_font_size("font_size") * REACH * 2.0
	return Rect2(0.0, (size.y - side) / 2.0, side, side)


func _draw() -> void:
	var place: Rect2 = area()
	if _mine:
		_draw_target(self, place, Shapes.color(MenuLook.DARK_TEXT), 0.0)
	else:
		draw_on(self, place)


## ほかの表示の上に、暗い縁の付いた銀色の的を描く。
static func draw_on(canvas: CanvasItem, place: Rect2, fade: float = 1.0) -> void:
	_draw_target(canvas, place, Color(0.0, 0.0, 0.0, 0.7 * fade), 2.5)
	_draw_target(canvas, place, Shapes.color(MenuLook.LIT, fade), 0.0)


## 輪と、輪をまたぐ4本の線と、真ん中の点。grow だけ線を太くする。
static func _draw_target(canvas: CanvasItem, place: Rect2, color: Color, grow: float) -> void:
	var center: Vector2 = place.get_center()
	var reach: float = place.size.x / 2.0
	var width: float = maxf(1.0, reach * 0.24) + grow
	canvas.draw_arc(center, reach * 0.66, 0.0, TAU, 24, color, width, true)
	for i: int in 4:
		var way: Vector2 = Vector2.from_angle(i * PI / 2.0)
		canvas.draw_line(center + way * reach * 0.45, center + way * reach, color, width, true)
	canvas.draw_circle(center, reach * 0.18 + grow / 2.0, color, true, -1.0, true)

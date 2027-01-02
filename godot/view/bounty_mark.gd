class_name BountyMark
extends Control
## 懸賞金がかかっている人の印。得点の表の、ラウンドのポイントの左の空きに描く銀色の的。表の大きさは変えない。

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
	if not _mine:
		_draw_target(place, Color(0.0, 0.0, 0.0, 0.7), 2.5)
	_draw_target(place, Shapes.color(MenuLook.DARK_TEXT if _mine else MenuLook.LIT), 0.0)


## 輪と、輪をまたぐ4本の線と、真ん中の点。grow だけ線を太くする。
func _draw_target(place: Rect2, color: Color, grow: float) -> void:
	var center: Vector2 = place.get_center()
	var reach: float = place.size.x / 2.0
	var width: float = maxf(1.0, reach * 0.24) + grow
	draw_arc(center, reach * 0.66, 0.0, TAU, 24, color, width, true)
	for i: int in 4:
		var way: Vector2 = Vector2.from_angle(i * PI / 2.0)
		draw_line(center + way * reach * 0.45, center + way * reach, color, width, true)
	draw_circle(center, reach * 0.18 + grow / 2.0, color, true, -1.0, true)

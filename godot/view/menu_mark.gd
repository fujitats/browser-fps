class_name MenuMark
extends Control
## 画面の名前の左に置く印。積んだ鉄色のブロックのうち、1つだけが磨いた銀色で光っている。

## ブロックの場所(右手前, 左手前, 高さ)。後ろから順に描く
const BLOCKS: Array[Vector3] = [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
const MARKED: int = 3


func _draw() -> void:
	var unit: float = minf(size.x, size.y) / 3.7 # 積んだ全体の幅と高さは、どちらもブロック3.5個ぶん
	for i: int in BLOCKS.size():
		_block(BLOCKS[i], unit, i == MARKED)


func _block(at: Vector3, unit: float, marked: bool) -> void:
	var right: Vector2 = Vector2(0.87, 0.5) * unit
	var left: Vector2 = Vector2(-0.87, 0.5) * unit
	var up: Vector2 = Vector2(0.0, -unit)
	var top: Vector2 = Vector2(size.x / 2.0, size.y / 2.0 - unit * 0.65) + right * at.x + left * at.y + up * (at.z + 0.1)
	draw_colored_polygon(PackedVector2Array([top, top + right, top + right + left, top + left]), Shapes.color(MenuLook.LIT if marked else MenuLook.OFF_TEXT))
	draw_colored_polygon(PackedVector2Array([top + left, top + left + right, top + left + right - up, top + left - up]), Shapes.color(MenuLook.SOFT if marked else MenuLook.LINE))
	draw_colored_polygon(PackedVector2Array([top + right, top + right + left, top + right + left - up, top + right - up]), Shapes.color(MenuLook.OFF_TEXT if marked else MenuLook.BLOCK_SIDE))
	if marked:
		draw_polyline(PackedVector2Array([top, top + right, top + right - up, top + right + left - up, top + left - up, top + left, top]), Color.WHITE, maxf(1.5, unit * 0.1), true)

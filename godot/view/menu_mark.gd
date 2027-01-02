class_name MenuMark
extends Control
## 画面の名前の左に置く印。積んだ鉄色のブロックのうち、1つだけが磨いた銀色で、まわりを映して光っている。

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
	var face: int = MenuLook.LIT if marked else MenuLook.OFF_TEXT
	Metal.fill(self, PackedVector2Array([top, top + right, top + right + left, top + left]), Color.WHITE if marked else Shapes.color(face).lightened(0.25), Shapes.color(face))
	_side(top + left, right, -up, MenuLook.LIT if marked else MenuLook.LINE, marked)
	_side(top + right + left, -left, -up, MenuLook.LIT_SIDE if marked else MenuLook.BLOCK_SIDE, marked)
	# 光の当たる稜線
	var ridge: PackedVector2Array = PackedVector2Array([top + left, top + left + right, top + right])
	draw_polyline(ridge, Color(1.0, 1.0, 1.0, 0.9 if marked else 0.35), maxf(1.0, unit * 0.06), true)
	draw_line(top + left + right, top + left + right - up, Color(1.0, 1.0, 1.0, 0.7 if marked else 0.2), maxf(1.0, unit * 0.05), true)
	if marked:
		draw_polyline(PackedVector2Array([top, top + right, top + right - up, top + right + left - up, top + left - up, top + left, top]), Color.WHITE, maxf(1.5, unit * 0.08), true)


## 横の面。磨いた面は、真ん中に地平線が映って急に暗くなる。
func _side(corner: Vector2, along: Vector2, down: Vector2, rgb: int, polished: bool) -> void:
	var color: Color = Shapes.color(rgb)
	var half: Vector2 = down * 0.5
	var tones: Array[Color] = [color, color.darkened(0.3), color.darkened(0.62), color.darkened(0.2)]
	if not polished:
		tones = [color.lightened(0.12), color, color, color.darkened(0.4)]
	for i: int in 2:
		var from: Vector2 = corner + half * i
		draw_polygon(PackedVector2Array([from, from + along, from + along + half, from + half]), PackedColorArray([tones[i * 2], tones[i * 2], tones[i * 2 + 1], tones[i * 2 + 1]]))

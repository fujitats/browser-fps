class_name MapBox
extends RefCounted
## マップを作る直方体1つ。0 が小さい側、1 が大きい側の角。
## 座標は 64 ビットの float で持つ(Vector3 は 32 ビットなので、計算の結果がずれる)。

var x0: float
var y0: float
var z0: float
var x1: float
var y1: float
var z1: float
## 0xRRGGBB
var color: int
## 上に乗らせない柱や壁か。体だけは、上面より高い所でも通さない(弾は通る)。マップの CLOSED から Arena が決める
var closed: bool = false


func _init(p_x0: float, p_x1: float, p_z0: float, p_z1: float, p_y0: float, p_y1: float, p_color: int) -> void:
	x0 = p_x0
	x1 = p_x1
	z0 = p_z0
	z1 = p_z1
	y0 = p_y0
	y1 = p_y1
	color = p_color


## マップの中心のまわりに180度回したもの。
func turned() -> MapBox:
	return MapBox.new(-x1, -x0, -z1, -z0, y0, y1, color)


## 真上から見て、(x, z) に立つ体と重なるか。
func under(x: float, z: float) -> bool:
	return x + Rules.RADIUS > x0 and x - Rules.RADIUS < x1 and z + Rules.RADIUS > z0 and z - Rules.RADIUS < z1


## 足元が (x, y, z)、背の高さが top の体と重なるか。
func overlaps(x: float, y: float, z: float, top: float) -> bool:
	return x + Rules.RADIUS > x0 and x - Rules.RADIUS < x1 and z + Rules.RADIUS > z0 and z - Rules.RADIUS < z1 \
			and y + top > y0 and (y < y1 or closed)

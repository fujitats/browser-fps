class_name AimOverlay
extends Control
## 画面の中央に描くもの。照準(点か、真ん中の空いた十字)・弾の散る範囲の輪・スコープの枠・画面の縁の色(攻撃を受けたときの赤、復活後の無敵の水色)。

const ARM: float = 7.0

var cross: bool = false
var scoped: bool = false
## 弾が散る範囲の半径(画面の長さ)
var spread: float = 0.0
## 攻撃を受けたときの赤さ。0〜1
var hurt: float = 0.0
## 倒されている間は、中央の文字に重ならないよう照準を出さない
var alive: bool = true
## 復活後の無敵か
var guarded: bool = false
## グラップルが届く所を狙っているか
var in_reach: bool = false
## 入れ替わった直後の、縁の光。0〜1
var warped: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var center: Vector2 = size / 2.0
	if guarded:
		draw_edge(self, Shapes.color(Shapes.GUARD_COLOR, 0.69), 70.0)
	if warped > 0.0:
		draw_edge(self, Shapes.color(SkillArt.SWAP, 0.5 * warped), 110.0)
	if hurt > 0.0:
		draw_edge(self, Color(0.87, 0.13, 0.07, hurt * 0.8), 140.0)
	if in_reach and alive and not scoped:
		_draw_reach(center)
	if scoped:
		_draw_scope(center)
	elif not alive:
		return
	elif cross:
		_draw_cross(center)
	else:
		draw_circle(center, 4.0, Color.BLACK)
		draw_circle(center, 3.0, Color.WHITE)
	if spread > 0.0 and (scoped or not cross): # 十字は腕の開きで示す。スコープ中は輪を使う
		var alpha: float = minf(1.0, spread / 6.0)
		draw_arc(center, spread, 0.0, TAU, 64, Color(0.0, 0.0, 0.0, 0.5 * alpha), 3.5, true)
		draw_arc(center, spread, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, alpha), 1.5, true)


func _draw_cross(center: Vector2) -> void:
	var gap: float = maxf(4.0, spread)
	for way: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(center + way * (gap - 1.0), center + way * (gap + ARM + 1.0), Color.BLACK, 4.0)
		draw_line(center + way * gap, center + way * (gap + ARM), Color.WHITE, 2.0)


## 照準を囲む、四隅のかぎ。弾の散る輪とは形で見分ける。
func _draw_reach(center: Vector2) -> void:
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var at: Vector2 = center + corner * 20.0
		var points: PackedVector2Array = PackedVector2Array([at - Vector2(corner.x * 7.0, 0.0), at, at - Vector2(0.0, corner.y * 7.0)])
		draw_polyline(points, Color(0.0, 0.0, 0.0, 0.6), 4.0)
		draw_polyline(points, Shapes.color(SkillArt.WIRE), 2.0)


func _draw_scope(center: Vector2) -> void:
	var radius: float = size.y * 0.42
	var width: float = size.length() # 画面の隅まで覆う太さ
	draw_arc(center, radius + width / 2.0, 0.0, TAU, 128, Shapes.color(0x05070c), width)
	var hair: Color = Color(0.0, 0.0, 0.0, 0.8)
	draw_line(center - Vector2(0.0, radius), center + Vector2(0.0, radius), hair, 1.0)
	draw_line(center - Vector2(radius, 0.0), center + Vector2(radius, 0.0), hair, 1.0)


## on の描く中で、画面の縁から depth の幅で、内側へ薄くなる色を塗る。
static func draw_edge(on: Control, edge: Color, depth: float) -> void:
	var size: Vector2 = on.size
	var clear: Color = Color(edge, 0.0)
	var outer: Array[Vector2] = [Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)]
	var inner: Array[Vector2] = [Vector2(depth, depth), Vector2(size.x - depth, depth), size - Vector2(depth, depth), Vector2(depth, size.y - depth)]
	for i: int in 4:
		var j: int = (i + 1) % 4
		on.draw_polygon(PackedVector2Array([outer[i], outer[j], inner[j], inner[i]]), PackedColorArray([edge, edge, clear, clear]))

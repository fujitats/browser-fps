class_name HurtFrom
extends Control
## 撃たれた向き。照準のまわりの円の上に、撃った人のいた方を指す弧を短い時間だけ出す。文字は使わない。
## 計算は JS 版 js/view/hurtfrom.js、大きさと色は style.css の #hurtFrom と同じ。

## この威力をまとめて受けると、最も濃く・長く・太くなる
const FULL: float = 75.0
## 消えていくのにかける秒
const FADE: float = 0.5
## 目の高さがこれより違う相手から撃たれたら、上は外側・下は内側に細い弧を足す
const STEP: float = 1.5
## 水平の差がこれより小さければ、向きは決まらない。弧の代わりに輪を出し、上下だけを伝える
const HERE: float = 0.5
## そのときに上下を分ける、目の高さの差
const HERE_STEP: float = 0.5
const COLOR: int = 0xff4a30
## 円の半径を 50 としたときの、表示の端までの長さ
const REACH: float = 60.0


class Mark extends RefCounted:
	## 撃った時点の目の位置
	var from: PackedFloat64Array
	var amount: float = 0.0
	var left: float = 0.0
	## 今の視線から見た向き(ラジアン)。0 = 正面、時計回りに増える
	var angle: float = 0.0
	var opacity: float = 0.0
	## 弧の太さ(REACH と同じ単位)
	var width: float = 0.0
	## 真上か真下で、向きが決まらないか
	var here: bool = false
	## 高い所から = 1、低い所から = -1、同じくらい = 0
	var rise: int = 0


## 撃った人の番号ごとの表示
var marks: Dictionary[int, Mark] = {}
## 倒された後は、重なる文字が読めるように薄くする
var faint: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func clear() -> void:
	marks.clear()
	queue_redraw()


## 今の視線から見た from の向き(ラジアン)。右が π/2、真後ろが ±π。
static func direction_to(eye: PackedFloat64Array, yaw: float, from: PackedFloat64Array) -> float:
	var turn: float = yaw - atan2(eye[0] - from[0], eye[2] - from[2])
	return atan2(sin(turn), cos(turn))


## 受けた威力の強さ。0〜1。
static func _strength(amount: float) -> float:
	return minf(1.0, amount / FULL)


## 同じ人に続けて撃たれたら、1つの弧を強くして新しい位置へ移す。
func add(by: int, from: PackedFloat64Array, amount: float) -> void:
	var mark: Mark = marks.get(by)
	if mark == null:
		mark = Mark.new()
		marks[by] = mark
	mark.from = from
	mark.amount = minf(FULL, mark.amount + amount)
	mark.left = 1.0 + _strength(mark.amount)


## 撃たれた場所は動かさず、自分の今の位置と向きから毎コマ向きを出し直す。
func update(eye: PackedFloat64Array, yaw: float, dt: float) -> void:
	for by: int in marks.keys():
		var mark: Mark = marks[by]
		mark.left -= dt
		if mark.left <= 0.0:
			marks.erase(by)
			continue
		var power: float = _strength(mark.amount)
		var height: float = mark.from[1] - eye[1]
		mark.here = sqrt((mark.from[0] - eye[0]) ** 2 + (mark.from[2] - eye[2]) ** 2) < HERE
		var step: float = HERE_STEP if mark.here else STEP
		mark.angle = 0.0 if mark.here else direction_to(eye, yaw, mark.from)
		mark.opacity = (0.5 + 0.5 * power) * minf(1.0, mark.left / FADE)
		mark.width = 4.0 + 4.0 * power
		mark.rise = 1 if height > step else -1 if height < -step else 0
	queue_redraw()


## 表示の端までの長さ(画面の長さ)。照準の外、上の知らせ2行の下に収める。
static func reach(screen_height: float) -> float:
	return maxf(0.0, minf(screen_height * 0.17, screen_height * 0.23 - 2.0 * Hud.alert_row(screen_height) - 2.0))


func _draw() -> void:
	var unit: float = reach(size.y) / REACH
	if unit <= 0.0:
		return
	for mark: Mark in marks.values():
		var alpha: float = mark.opacity * (0.5 if faint else 1.0)
		_draw_band(mark, 50.0 * unit, 0.38, mark.width * unit, alpha)
		if mark.rise > 0:
			_draw_band(mark, 57.0 * unit, 0.2, 2.5 * unit, alpha)
		elif mark.rise < 0:
			_draw_band(mark, 43.0 * unit, 0.2, 2.5 * unit, alpha)


## 弧か輪を1本。薄くしたときに濃さがまだらにならないよう、塗りと黒い縁を重ねずに描く。
func _draw_band(mark: Mark, radius: float, half: float, width: float, alpha: float) -> void:
	var center: Vector2 = size / 2.0
	var edge: Color = Color(0.0, 0.0, 0.0, 0.75 * alpha)
	if mark.here:
		draw_arc(center, radius, 0.0, TAU, 96, Shapes.color(COLOR, alpha), width, true)
		for side: float in [-1.0, 1.0]:
			draw_arc(center, radius + side * (width / 2.0 + 0.75), 0.0, TAU, 96, edge, 1.5, true)
		return
	draw_colored_polygon(band(center, radius, mark.angle, half, width), Shapes.color(COLOR, alpha))
	var outline: PackedVector2Array = band(center, radius, mark.angle, half, width + 1.5)
	outline.append(outline[0])
	draw_polyline(outline, edge, 1.5, true)


## 両端の丸い、太さ width の弧の輪郭。angle は真上から時計回り、half は片側の長さ(ラジアン)。
static func band(center: Vector2, radius: float, angle: float, half: float, width: float) -> PackedVector2Array:
	var points: PackedVector2Array = PackedVector2Array()
	var start: float = angle - half - PI / 2.0
	var end: float = angle + half - PI / 2.0
	for i: int in 17: # 外側
		points.append(center + Vector2.from_angle(lerpf(start, end, i / 16.0)) * (radius + width / 2.0))
	var tip: Vector2 = center + Vector2.from_angle(end) * radius
	for i: int in range(1, 8):
		points.append(tip + Vector2.from_angle(end + PI * i / 8.0) * width / 2.0)
	for i: int in 17: # 内側
		points.append(center + Vector2.from_angle(lerpf(end, start, i / 16.0)) * (radius - width / 2.0))
	tip = center + Vector2.from_angle(start) * radius
	for i: int in range(1, 8):
		points.append(tip + Vector2.from_angle(start + PI + PI * i / 8.0) * width / 2.0)
	return points

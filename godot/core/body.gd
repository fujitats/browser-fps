class_name Body
extends RefCounted
## 人の体の位置と姿勢。x, y, z は足元の真ん中。

var x: float = 0.0
var y: float = 0.0
var z: float = 0.0
var vy: float = 0.0
var on_ground: bool = true
## 0 = 立っている、1 = しゃがみきっている
var crouch: float = 0.0
var sliding: bool = false
## 段差で一度に上下した分のうち、視点を滑らかに動かすためにまだ残しているずれ
var step_offset: float = 0.0
## グラップルのワイヤーの先 [x, y, z]。撃ち込んでいなければ空
var hook: PackedFloat64Array = PackedFloat64Array()
## この命の間に、入れ替え(Swap)で場所が飛んだ回数
var warp: int = 0


## 姿勢に応じた、足元からの高さ。見た目・視点・衝突・当たり判定で共通に使う。
static func top_of(p_crouch: float) -> float:
	return Rules.HEIGHT - Rules.CROUCH_DROP * p_crouch


static func neck_of(p_crouch: float) -> float:
	return Rules.NECK - Rules.CROUCH_DROP * p_crouch


## 目の高さ。画面の視点も弾の出る所もここで決めるので、段の途中でも照準と弾がずれない。頭より上には出ない。
func eye_height() -> float:
	return y + minf(top_of(crouch), Rules.EYE - Rules.CROUCH_EYE_DROP * crouch + step_offset)


## 足が床か箱の上に着いているか。位置だけで決まるので、撃つ人の画面と判定する側で同じ答えになる。
func stands_on_ground() -> bool:
	if y <= 1e-3:
		return true
	for b: MapBox in Arena.near(x, z):
		if absf(y - b.y1) <= 1e-3 and b.under(x, z):
			return true
	return false

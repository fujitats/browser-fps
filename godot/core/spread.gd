class_name Spread
extends RefCounted
## 連射の拡散。広がりの大きさと、同時に出る弾の数、弾の向きの散らし方。
## 乱数を引くのは試合の判定(GameWorld)だけ。撃つ人の画面は、同じ式で広がりの輪を描くだけ。


## 弾が散る範囲の半径(ラジアン)。heat は武器の連射の度合い(0〜1)。
static func angle(heat: float, body: Body) -> float:
	var stance: float = 1.0 - (1.0 - Rules.SPREAD_CROUCH) * body.crouch
	if not body.stands_on_ground():
		stance = Rules.SPREAD_AIR
	elif body.sliding:
		stance = 1.0
	return Rules.SPREAD_MAX * heat * stance


## 通常の射撃1回で同時に出る弾の数。連射で広がった度合い(heat)に比例して、1 から Rules.PELLETS_MAX まで増える。
## しゃがみや空中による散りの違いでは変わらない。
static func pellets(heat: float) -> int:
	return 1 + roundi(heat * (Rules.PELLETS_MAX - 1))


## 狙った向きを中心とする半径 radius(ラジアン)の円の中へ、均等に散らした向き。
static func scatter(yaw: float, pitch: float, radius: float, random: RandomSource) -> PackedFloat64Array:
	var dir: PackedFloat64Array = BodyPhysics.look_dir(yaw, pitch)
	if radius <= 0.0:
		return dir
	var turn: float = random.next() * PI * 2.0
	var r: float = tan(radius) * sqrt(random.next())
	var side: float = r * cos(turn)
	var up: float = r * sin(turn)
	var sy: float = sin(yaw)
	var cy: float = cos(yaw)
	var sp: float = sin(pitch)
	var cp: float = cos(pitch)
	var x: float = dir[0] + cy * side + sy * sp * up
	var y: float = dir[1] + cp * up
	var z: float = dir[2] - sy * side + cy * sp * up
	var length: float = sqrt(x * x + y * y + z * z)
	return PackedFloat64Array([x / length, y / length, z / length])

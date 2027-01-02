class_name Shield
extends RefCounted
## シールドの決まり。前に盾を出し、前から来る弾を止める。横と後ろは守らない。出している間に撃つと、盾は消える。

static var TIME: float = 3.0
static var INTERVAL: float = 14.0
## 守る範囲。正面から左右にこの角度(ラジアン)まで
const HALF_ANGLE: float = PI / 3.0
## 体の中心から盾までの遠さ(m)
const DISTANCE: float = 0.75


## yaw を向いて盾を出している人に、dir の向きに飛ぶ弾が当たるのを防ぐか。弾の上下の角度は見ない。
static func blocks(yaw: float, dir: PackedFloat64Array) -> bool:
	var flat: float = sqrt(dir[0] * dir[0] + dir[2] * dir[2])
	if flat < 1e-6: # 真上か真下から
		return false
	return (sin(yaw) * dir[0] + cos(yaw) * dir[2]) / flat >= cos(HALF_ANGLE) - 1e-9

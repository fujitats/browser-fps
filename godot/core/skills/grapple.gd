class_name Grapple
extends RefCounted
## グラップルの決まりと動き。狙った壁・床・天井にワイヤーを撃ち込み、そこへ引き寄せられる。
## 何も押さなければ、ワイヤーの先へ引かれる。移動キーを押すと、その向き(前後は、見ている上下の角度も含む)へ動ける。
## 先から離れる向きへ押したときだけワイヤーが伸び、横へ押すと振り子のように回り込む。離すと、着地するまで勢いのまま飛ぶ。
## ワイヤーの先は Body.hook が持つ。ほかの人の画面にも、それだけが届く。

## 届く距離(m)。目の位置から測る
static var REACH: float = 28.0
static var INTERVAL: float = 8.0
## 引き寄せられる速さの上限(m/秒)と、そこまでの加速(m/秒²)
static var SPEED: float = 17.0
static var PULL: float = 55.0
## 離さなくても、この秒数で外れる
static var HOLD_TIME: float = 2.5
## これより近い所には撃ち込めない。引き寄せる間がない
const NEAREST: float = 2.5
## ワイヤーの先が、体のこの高さに来るように引く
const GRIP: float = 1.0
## ワイヤーの先がこれより近くなったら外れる
const ARRIVE: float = 1.4
## 床から離れるための、撃ち込んだ時の上向きの勢い
const HOP: float = 3.5
## 跳ぶキーで離したときに足す、上向きの勢い
const LEAP: float = 4.0
## 離した後に残る、上向きの勢いの上限。マップの上へ出すぎないようにする
const RISE_MAX: float = 9.0
## ワイヤーにつながっている間に、移動キーの向きへ押す強さ(m/秒²)
const PUSH: float = 60.0
## 移動キーで真横へ押している間に残る、引く強さの割合。先へ向けて押すほど元の強さに、離れる向きへ押すほど 0 に近づく
const EASE: float = 0.35
## 離れる向きへ押したときに、ワイヤーが伸びる速さ(m/秒)。REACH より長くはならない
const PAY_OUT: float = 9.0
## 伸びすぎた分を戻す速さの上限(m/秒)
const TIGHTEN: float = 3.0
## 先の高さへ近づくほど、上へ進む速さを抑える(1m あたり m/秒)。ワイヤーの先より上へは、移動キーでは上がれない
const LEVEL_OFF: float = 8.0
## 離した後に、移動キーで向きを変えられる強さ(m/秒²)
const STEER: float = 16.0
## これより遅いまま STALL_TIME 秒たったら、何かに引っかかっているので外す。移動キーを押している間は、壁から離れる向きを選べるように長く待つ
const STALL_SPEED: float = 1.0
const STALL_TIME: float = 0.2
const STALL_TIME_PUSHING: float = 0.6

## 引かれているか。false で flying なら、離した後の勢いで飛んでいる
var pulling: bool = false
var flying: bool = false
## 自動で外れるまでの秒
var left: float = 0.0
var vx: float = 0.0
var vz: float = 0.0
var _rope: float = 0.0
var _stalled: float = 0.0
var _pushing: bool = false

## 体の水平の速さを、ここが決めているか
var active: bool:
	get:
		return pulling or flying


## その向きの、撃ち込める所。届く所に何もなければ空。
static func aim(body: Body, yaw: float, pitch: float) -> PackedFloat64Array:
	var from: PackedFloat64Array = PackedFloat64Array([body.x, body.eye_height(), body.z])
	var dir: PackedFloat64Array = BodyPhysics.look_dir(yaw, pitch)
	var dist: float = BodyPhysics.ray_map(from, dir, REACH)
	if dist >= REACH or dist < NEAREST:
		return PackedFloat64Array()
	return PackedFloat64Array([from[0] + dir[0] * dist, maxf(0.0, from[1] + dir[1] * dist), from[2] + dir[2] * dist])


## 撃ち込む。届く所に何もなければ false。
func start(body: PlayerBody, yaw: float, pitch: float) -> bool:
	var hook: PackedFloat64Array = aim(body, yaw, pitch)
	if hook.is_empty():
		return false
	body.hook = hook
	pulling = true
	flying = false
	left = HOLD_TIME
	vx = body.going_x
	vz = body.going_z
	body.vy = maxf(body.vy, HOP)
	body.on_ground = false
	_rope = INF
	_stalled = 0.0
	return true


## ワイヤーを外す。勢いは残る。
func release(body: Body) -> void:
	if not pulling:
		return
	pulling = false
	flying = true
	body.hook = PackedFloat64Array()
	body.vy = minf(body.vy, RISE_MAX)


## 外しながら、上へ跳ぶ。
func leap(body: Body) -> void:
	release(body)
	body.vy = clampf(body.vy + LEAP, LEAP, RISE_MAX)


## この更新での速さを決める。上下の速さは body.vy に入れる。
func drive(body: Body, input: MoveInput, dt: float) -> void:
	var length: float = sqrt(input.forward * input.forward + input.side * input.side)
	_pushing = length > 0.0
	var ahead: float = input.forward / length if _pushing else 0.0
	var aside: float = input.side / length if _pushing else 0.0
	if pulling:
		_pull(body, input, ahead, aside, dt)
	else:
		_glide(-sin(input.yaw) * ahead + cos(input.yaw) * aside, -cos(input.yaw) * ahead - sin(input.yaw) * aside, dt)


## 離した後。向きは変えられても、空中で勢いは増えない。
func _glide(wish_x: float, wish_z: float, dt: float) -> void:
	var limit: float = maxf(sqrt(vx * vx + vz * vz), Rules.SPRINT_SPEED)
	vx += wish_x * STEER * dt
	vz += wish_z * STEER * dt
	var fast: float = sqrt(vx * vx + vz * vz)
	if fast > limit:
		vx *= limit / fast
		vz *= limit / fast


## つながっている間。ahead と aside は移動キーの前後と左右(合わせた長さが 1 か 0)。
func _pull(body: Body, input: MoveInput, ahead: float, aside: float, dt: float) -> void:
	var dx: float = body.hook[0] - body.x
	var dy: float = body.hook[1] - body.y - GRIP
	var dz: float = body.hook[2] - body.z
	var climb: float = maxf(dy * LEVEL_OFF, minf(body.vy, HOP))
	var dist: float = maxf(1e-3, sqrt(dx * dx + dy * dy + dz * dz))
	dx /= dist
	dy /= dist
	dz /= dist
	var look: PackedFloat64Array = BodyPhysics.look_dir(input.yaw, input.pitch)
	var push_x: float = look[0] * ahead + cos(input.yaw) * aside
	var push_y: float = look[1] * ahead
	var push_z: float = look[2] * ahead - sin(input.yaw) * aside
	var along: float = push_x * dx + push_y * dy + push_z * dz # 1 なら先へ、-1 なら反対へ押している
	var pull: float = PULL
	var away: float = 0.0
	if _pushing:
		pull *= lerpf(EASE, 1.0, along) if along > 0.0 else EASE * (1.0 + along)
		away = PAY_OUT * maxf(0.0, -along)
	vx += (dx * pull + push_x * PUSH) * dt
	vz += (dz * pull + push_z * PUSH) * dt
	var vy: float = body.vy + (dy * pull + push_y * PUSH) * dt
	# ワイヤーの長さを超えて離れない。離れる速さは、伸ばしている分まで
	_rope = minf(minf(_rope, dist) + away * dt, REACH)
	var short: float = clampf((dist - _rope) / dt, -away, TIGHTEN) - (vx * dx + vy * dy + vz * dz)
	if short > 0.0:
		vx += dx * short
		vy += dy * short
		vz += dz * short
	var speed: float = sqrt(vx * vx + vy * vy + vz * vz)
	if speed > SPEED:
		vx *= SPEED / speed
		vy *= SPEED / speed
		vz *= SPEED / speed
	body.vy = minf(vy, climb)


## 体を動かした後。壁に止められた向きの勢いを消し、外れる時を見る。moved は実際に動いた距離。
func settle(body: Body, hit: int, moved: float, dt: float) -> void:
	if hit & BodyPhysics.HIT_X:
		vx = 0.0
	if hit & BodyPhysics.HIT_Z:
		vz = 0.0
	if flying:
		flying = not body.on_ground
		return
	left -= dt
	_stalled = _stalled + dt if moved < STALL_SPEED * dt else 0.0
	var dx: float = body.hook[0] - body.x
	var dy: float = body.hook[1] - body.y - GRIP
	var dz: float = body.hook[2] - body.z
	if left <= 1e-6 or _stalled >= (STALL_TIME_PUSHING if _pushing else STALL_TIME) or dx * dx + dy * dy + dz * dz < ARRIVE * ARRIVE or _is_cut(body):
		release(body)


## 体とワイヤーの先の間に、壁が入ったか。
func _is_cut(body: Body) -> bool:
	var from: PackedFloat64Array = PackedFloat64Array([body.x, body.eye_height(), body.z])
	var dir: PackedFloat64Array = PackedFloat64Array([body.hook[0] - from[0], body.hook[1] - from[1], body.hook[2] - from[2]])
	var dist: float = sqrt(dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2])
	if dist < 1.0:
		return false
	for i: int in 3:
		dir[i] /= dist
	return BodyPhysics.ray_map(from, dir, dist) < dist - 0.5

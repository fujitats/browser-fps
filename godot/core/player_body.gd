class_name PlayerBody
extends Body
## 人が操る体。歩く・ダッシュ・しゃがみ・スライディング・ブリンクを決めて、体を動かす。
## ダッシュしていないときのしゃがむキーはしゃがみ、ダッシュ中はスライディングになる。

## 壁に30度で当たったときの、壁へ向かう成分。ちょうど30度が丸め誤差で漏れないよう、わずかに緩める
static var _crash: float = sin(PI / 6.0) - 1e-6

var sprinting: bool = false
var slide_x: float = 0.0
var slide_z: float = 0.0
var slide_speed: float = 0.0
var slide_wait: float = 0.0
var crouch_held: bool = false
var slide_queued: bool = false
var jump_held: bool = false
var blink_x: float = 0.0
var blink_y: float = 0.0
var blink_z: float = 0.0
var blink_left: float = 0.0
var blink_wait: float = 0.0
var grapple: Grapple = Grapple.new()
## スピードの効果の残り秒
var boost_left: float = 0.0
## 直前の更新での、水平の速さ(m/秒)。グラップルが、撃ち込む前の勢いを引き継ぐ
var going_x: float = 0.0
var going_z: float = 0.0


static func at(p_x: float, p_y: float, p_z: float) -> PlayerBody:
	var body: PlayerBody = PlayerBody.new()
	body.x = p_x
	body.y = p_y
	body.z = p_z
	return body


## ブリンクとスライディングを、すぐ使えるようにする。
func reset_waits() -> void:
	blink_wait = 0.0
	slide_wait = 0.0


## 入れ替えで、別の場所へ飛ぶ。動きの勢いは残らない。
func swap_to(at: PackedFloat64Array) -> void:
	blink_left = 0.0
	sprinting = false
	grapple.pulling = false
	grapple.flying = false
	Swap.put(self, at)


## 決まりの数値が変わったとき、残っている待ち時間を新しい長さに収める。
func fit_rules() -> void:
	blink_wait = minf(blink_wait, Rules.BLINK_INTERVAL)
	slide_wait = minf(slide_wait, Rules.SLIDE_INTERVAL)
	boost_left = minf(boost_left, Boost.TIME)
	grapple.left = minf(grapple.left, Grapple.HOLD_TIME)


func step(input: MoveInput, dt: float) -> void:
	var forward: float = input.forward
	var side: float = input.side
	var length: float = sqrt(forward * forward + side * side)
	if length == 0.0:
		length = 1.0
	var s: float = sin(input.yaw)
	var c: float = cos(input.yaw)
	var wish_x: float = (-s * forward + c * side) / length
	var wish_z: float = (-c * forward - s * side) / length

	# 頭の上がふさがっている間は、キーを離していても低い姿勢のまま。空いたら自分で立つ
	var blocked: bool = crouch > 0.0 and not BodyPhysics.fits(x, y, z, 0.0)
	if grapple.pulling:
		on_ground = false # 床をかすめても、歩きには戻らない
		if input.jump and not jump_held: # このキーではブリンクしない
			jump_held = true
			grapple.leap(self)
	_update_slide_start(input, wish_x, wish_z, dt)
	_update_blink_start(input, wish_x, wish_z, s, c, dt)

	var jump: bool = input.jump and on_ground and not blocked and blink_left == 0.0
	if sliding and (jump or (not input.crouch and not blocked)):
		sliding = false

	var low: bool = input.crouch or blocked
	if sliding:
		sprinting = false
	elif on_ground:
		sprinting = input.sprint and forward > 0.0 and (not low or jump)
	else: # 勢いは踏み切ったときに決まり、前進を押していれば着地まで続く
		sprinting = sprinting and forward > 0.0

	var vx: float
	var vz: float
	if sliding:
		vx = slide_x * slide_speed
		vz = slide_z * slide_speed
	else:
		var speed: float = Rules.WALK_SPEED
		if sprinting:
			speed = Rules.SPRINT_SPEED
		elif low and on_ground and not jump:
			speed = Rules.CROUCH_SPEED
		if boost_left > 0.0:
			speed *= Boost.SPEED
		vx = wish_x * speed
		vz = wish_z * speed
	boost_left = maxf(0.0, boost_left - dt)
	if grapple.active:
		sliding = false
		sprinting = false
		grapple.drive(self, wish_x if input.forward != 0.0 or input.side != 0.0 else 0.0, wish_z if input.forward != 0.0 or input.side != 0.0 else 0.0, dt)
		vx = grapple.vx
		vz = grapple.vz

	var rising: bool = blink_left > 0.0 and not on_ground # ブリンクで上下にも動いている間。途中で着地したら床に沿って進む
	# 終わった後に残る上下の速さ。終わりがこの更新の途中なら、残りの時間には重力がかかる
	var carry: float = clampf(blink_y * Rules.BLINK_SPEED, -Rules.BLINK_CARRY, Rules.BLINK_CARRY) \
			- Rules.GRAVITY * maxf(0.0, dt - blink_left)
	if blink_left > 0.0: # 加速は残り時間の分だけ。更新の間隔が変わっても、進む距離は同じになる
		var share: float = minf(1.0, blink_left / dt)
		vx += (blink_x * Rules.BLINK_SPEED - vx) * share
		vz += (blink_z * Rules.BLINK_SPEED - vz) * share
		if rising: # step_body が引く重力を打ち消す
			vy = carry + (blink_y * Rules.BLINK_SPEED - carry) * share + Rules.GRAVITY * dt
		blink_left = blink_left - dt if blink_left - dt > 1e-6 else 0.0 # 丸め誤差のかすかな残りは消す

	var change: float = dt / Rules.CROUCH_TIME
	crouch = clampf(crouch + (change if low or sliding else -change), 0.0, 1.0)

	going_x = vx
	going_z = vz
	var from: Vector3 = Vector3(x, y, z)
	var hit: int = BodyPhysics.step_body(self, vx, vz, jump, dt)
	if grapple.active:
		grapple.settle(self, hit, from.distance_to(Vector3(x, y, z)), dt)
	if rising:
		if vy == 0.0:
			blink_y = 0.0 # 天井か床に当たった。残りは水平にだけ進む
		elif blink_left == 0.0:
			vy = carry

	if sliding:
		slide_speed -= Rules.SLIDE_FRICTION * dt
		# 壁に30度以上の角度で当たったら終わる。もっと浅い角度でこすったときは、壁に沿って滑り続ける
		var crashed: bool = (hit & BodyPhysics.HIT_X != 0 and absf(slide_x) >= _crash) \
				or (hit & BodyPhysics.HIT_Z != 0 and absf(slide_z) >= _crash)
		if slide_speed <= Rules.CROUCH_SPEED or crashed:
			sliding = false


## 空中でしゃがむキーを押したときは覚えておき、着地したときに滑り出す。しゃがむキーか前進を離すと取り消す。
func _update_slide_start(input: MoveInput, wish_x: float, wish_z: float, dt: float) -> void:
	var pressed: bool = input.crouch and not crouch_held
	crouch_held = input.crouch
	slide_wait = maxf(0.0, slide_wait - dt)
	if pressed and sprinting:
		slide_queued = true
	if not input.crouch or not sprinting or input.forward <= 0.0:
		slide_queued = false
	if slide_queued and on_ground:
		slide_queued = false
		if slide_wait == 0.0:
			sliding = true
			slide_x = wish_x
			slide_z = wish_z
			slide_speed = Rules.SLIDE_SPEED
			slide_wait = Rules.SLIDE_INTERVAL


## 空中で跳ぶキーを押し直すとブリンク。移動キーの向き(なければ正面)へ、見ている上下の角度で一瞬だけ加速する。
func _update_blink_start(input: MoveInput, wish_x: float, wish_z: float, s: float, c: float, dt: float) -> void:
	var again: bool = input.jump and not jump_held
	jump_held = input.jump
	blink_wait = maxf(0.0, blink_wait - dt)
	if again and not on_ground and blink_wait == 0.0:
		var moving: bool = input.forward != 0.0 or input.side != 0.0
		var flat: float = cos(input.pitch)
		blink_x = (wish_x if moving else -s) * flat
		blink_y = sin(input.pitch)
		blink_z = (wish_z if moving else -c) * flat
		blink_left = Rules.BLINK_TIME
		blink_wait = Rules.BLINK_INTERVAL
		grapple.flying = false
		sliding = false

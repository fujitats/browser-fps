class_name BotMoves
extends RefCounted
## ボットのダッシュ・スライディング・ブリンク。人と同じ体(PlayerBody)に、人と同じ操作を渡して動かすので、速さと待ち時間の決まりも人と同じになる。
## いつ使うかは BotBrain が決める。使っていない間は、ボットのふだんの動きのまま。

## 跳んでから、空中でもう一度跳ぶ(ブリンクする)までの秒
const BLINK_DELAY: float = 0.12
## 滑り出す前に走る秒。ダッシュ中でないと滑れない
const RUN_UP: float = 0.15
## 滑っている間に、立って通れるかを確かめる先(m)
const LOOK_AHEAD: Array[float] = [1.0, 2.0]

var _body: PlayerBody = PlayerBody.new()
var _dash_left: float = 0.0
## 走る向き。両方 0 なら、行こうとしている向きに合わせる
var _dir_x: float = 0.0
var _dir_z: float = 0.0
## 滑り出すまでの秒。0 未満なら滑らない
var _slide_in: float = -1.0
var _crouch: bool = false
## 使おうとしているブリンクの操作。使い終わったら null
var _blink: MoveInput = null
var _blink_in: float = 0.0
var _hopped: bool = false
## 立てない所から出るとき、来たほうへ戻るか。壁で進めなければ、行こうとしている向きと交互に試す
var _retreat: bool = true

## ダッシュしている間。人と同じで、撃てない
var dashing: bool:
	get:
		return _dash_left > 0.0 and not _body.sliding

var sliding: bool:
	get:
		return _body.sliding

## どれかを使っている間。姿勢が戻るまでを含む
var busy: bool:
	get:
		return _dash_left > 0.0 or _blink != null or _body.blink_left > 0.0 or _body.sliding or _body.crouch > 0.0

var can_blink: bool:
	get:
		return _body.blink_wait == 0.0

var can_slide: bool:
	get:
		return _body.slide_wait == 0.0


func reset_waits() -> void:
	_body.reset_waits()


func fit_rules() -> void:
	_body.fit_rules()


## 向きを渡さなければ、行こうとしている向きへ走る。
func dash(seconds: float, x: float = 0.0, z: float = 0.0) -> void:
	_dash_left = seconds
	_dir_x = x
	_dir_z = z
	_slide_in = -1.0
	_crouch = false


## (x, z) の向きへ滑る。走っていなければ、少し走ってから滑り出す。
func slide(x: float, z: float) -> void:
	var run_up: float = 0.0 if _body.sprinting else RUN_UP
	dash(RUN_UP * 2.0, x, z)
	_slide_in = run_up


## 滑るのをやめて立つ。
func stand() -> void:
	_crouch = false
	_dash_left = 0.0


func stop_dash() -> void:
	if _slide_in < 0.0:
		_dash_left = 0.0


## 跳んで、空中でブリンクする。forward と side は、見ている向き(yaw, pitch)に対する移動キー。
func blink(yaw: float, pitch: float, forward: float, side: float) -> void:
	_dash_left = 0.0
	_blink = MoveInput.new()
	_blink.yaw = yaw
	_blink.pitch = pitch
	_blink.forward = forward
	_blink.side = side
	_blink_in = BLINK_DELAY
	_hopped = false


## 滑っている向きと (x, z) の向きの近さ。同じ向きなら 1。
func along_slide(x: float, z: float) -> float:
	var length: float = sqrt(x * x + z * z)
	return (_body.slide_x * x + _body.slide_z * z) / length if length > 0.0 else 0.0


## bot を1回ぶん動かす。vx, vz, jump は、ふだんの動きで行こうとしている速さと、跳ぶか。壁に止められたら true。
func step(bot: Fighter, vx: float, vz: float, jump: bool, dt: float) -> bool:
	if not busy:
		_rest(dt)
		return BodyPhysics.step_body(bot, vx, vz, jump, dt) != BodyPhysics.HIT_NONE
	_copy(bot, _body)
	if _body.sliding and not _room_ahead(): # 低い通路に滑り込むと、立てなくなって道に戻れない
		stand()
	var input: MoveInput = _blink_input(dt) if _blink != null else _run_input(vx, vz, jump, dt)
	var wants: bool = dashing and input.forward > 0.0 and _body.sprinting
	var cramped: bool = _is_cramped()
	_body.step(input, dt)
	var moved: float = sqrt((_body.x - bot.x) ** 2 + (_body.z - bot.z) ** 2)
	if cramped and moved < Rules.CROUCH_SPEED * dt * 0.1:
		_retreat = not _retreat
	var stopped: bool = wants and moved < Rules.SPRINT_SPEED * dt * 0.5
	if stopped:
		_dash_left = 0.0
	if _crouch and not _body.sliding: # 滑り終わったら立つ
		_crouch = false
		_dash_left = 0.0
	_copy(_body, bot)
	return stopped


func _room_ahead() -> bool:
	for far: float in LOOK_AHEAD:
		if not BodyPhysics.fits(_body.x + _body.slide_x * far, _body.y, _body.z + _body.slide_z * far, 0.0):
			return false
	return true


## 滑り込んで止まり、天井が低くて立てないか。低い通路に出た分身は、滑って入ったのではないので含めない。
func _is_cramped() -> bool:
	return (_body.slide_x != 0.0 or _body.slide_z != 0.0) and _body.crouch > 0.0 and not _body.sliding \
			and not BodyPhysics.fits(_body.x, _body.y, _body.z, 0.0)


func _run_input(vx: float, vz: float, jump: bool, dt: float) -> MoveInput:
	var input: MoveInput = MoveInput.new()
	var fixed: bool = _dash_left > 0.0 and (_dir_x != 0.0 or _dir_z != 0.0)
	var x: float = _dir_x if fixed else vx
	var z: float = _dir_z if fixed else vz
	if _retreat and _is_cramped(): # 来たほうへ戻る
		x = -_body.slide_x
		z = -_body.slide_z
	if x != 0.0 or z != 0.0:
		input.yaw = atan2(-x, -z)
		input.forward = 1.0
	input.sprint = _dash_left > 0.0
	input.jump = jump and not _body.sliding and not fixed
	if _slide_in >= 0.0 and _body.sprinting:
		_slide_in -= dt
		if _slide_in < 0.0:
			_crouch = true
	if not _body.sliding:
		_dash_left = maxf(0.0, _dash_left - dt)
	input.crouch = _crouch
	return input


func _blink_input(dt: float) -> MoveInput:
	var input: MoveInput = _blink
	input.jump = false
	if not _hopped:
		_hopped = true
		input.jump = true
	elif _body.on_ground: # 天井が低くて、すぐに着地した
		_blink = null
	else:
		_blink_in -= dt
		if _blink_in <= 0.0:
			input.jump = true
			_blink = null
	return input


## 使っていない間も、待ち時間は進む。
func _rest(dt: float) -> void:
	_body.blink_wait = maxf(0.0, _body.blink_wait - dt)
	_body.slide_wait = maxf(0.0, _body.slide_wait - dt)
	_body.sprinting = false
	_body.jump_held = false
	_body.crouch_held = false
	_slide_in = -1.0
	_crouch = false
	_retreat = true


static func _copy(from: Body, to: Body) -> void:
	to.x = from.x
	to.y = from.y
	to.z = from.z
	to.vy = from.vy
	to.on_ground = from.on_ground
	to.crouch = from.crouch
	to.sliding = from.sliding
	to.step_offset = from.step_offset

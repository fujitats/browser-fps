extends GutTest
## グラップルを外した後と着地した後の動きが、いつも走る決まりと合うこと。

const DT: float = 1.0 / 60.0


func before_each() -> void:
	Arena.use(Arena.FIRST)


func _step(body: PlayerBody, input: MoveInput, frames: int = 1) -> void:
	for i: int in frames:
		body.step(input, DT)


func _speed(body: PlayerBody) -> float:
	return Vector2(body.going_x, body.going_z).length()


## 北の広い所で、北の壁へ撃ち込んで引かれ、外した体。
func _released(pulled: int) -> PlayerBody:
	var body: PlayerBody = PlayerBody.at(9.0, 0.0, -14.0)
	assert_true(body.grapple.start(body, 0.0, 0.35))
	_step(body, MoveInput.new(), pulled)
	body.grapple.release(body)
	assert_true(body.grapple.flying)
	return body


func _back() -> MoveInput:
	var input: MoveInput = MoveInput.new()
	input.yaw = PI
	input.forward = 1.0
	return input


func test_遅いまま外しても_空中で走る速さまでは出せ_それより速くはならない() -> void:
	var body: PlayerBody = _released(1)
	assert_lt(_speed(body), 3.0)
	body.y = 10.0 # 着地するまでの間を長くする
	var fastest: float = 0.0
	for i: int in 45:
		_step(body, _back())
		assert_true(body.grapple.flying)
		fastest = maxf(fastest, _speed(body))
	assert_almost_eq(fastest, Rules.SPRINT_SPEED, 0.01)


func test_速いまま外すと_移動キーを押しても勢いは増えない() -> void:
	var body: PlayerBody = _released(20)
	var start: float = _speed(body)
	assert_gt(start, Rules.SPRINT_SPEED)
	var input: MoveInput = MoveInput.new()
	input.forward = 1.0
	for i: int in 10:
		_step(body, input)
		assert_lt(_speed(body), start + 1e-3)


func test_着地すると_押していれば走り_しゃがむキーで滑れ_離していれば止まる() -> void:
	for pressing: bool in [true, false]:
		var body: PlayerBody = _released(10)
		var input: MoveInput = _back() if pressing else MoveInput.new()
		for i: int in 180:
			_step(body, input)
			if not body.grapple.flying:
				break
		assert_true(body.on_ground and not body.grapple.active, "着地したら、ふつうの動きに戻る")
		_step(body, input)
		assert_almost_eq(_speed(body), Rules.SPRINT_SPEED if pressing else 0.0, 1e-6)
		if pressing:
			input.crouch = true
			_step(body, input)
			assert_true(body.sliding)

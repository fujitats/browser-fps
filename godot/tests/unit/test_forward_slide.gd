extends GutTest
## 前に進むキーを押している間にしゃがむキーを押すと、そのときの速さに関わらず滑ることを、体の動きで確かめる。

const DT: float = 1.0 / 60.0


## 壁に当たらない、広い所に止まって立つ。
func _standing() -> PlayerBody:
	var body: PlayerBody = PlayerBody.at(-18.0, 0.0, 18.0)
	body.on_ground = true
	return body


func _keys(forward: float, side: float, crouch: bool) -> MoveInput:
	var input: MoveInput = MoveInput.new()
	input.forward = forward
	input.side = side
	input.crouch = crouch
	return input


func _step(body: PlayerBody, input: MoveInput, frames: int = 1) -> void:
	for i: int in frames:
		body.step(input, DT)


func test_止まっていても_前進と一緒に押すと_いつもの速さで滑り出す() -> void:
	var still: PlayerBody = _standing()
	_step(still, _keys(1.0, 0.0, true))
	var ran: PlayerBody = _standing()
	_step(ran, _keys(1.0, 0.0, false), 30)
	_step(ran, _keys(1.0, 0.0, true))
	for body: PlayerBody in [still, ran]:
		assert_true(body.sliding)
		assert_almost_eq(Vector2(body.going_x, body.going_z).length(), Rules.SLIDE_SPEED, 1e-6)


func test_前進を押していなければ_しゃがむ() -> void:
	for way: Array in [[0.0, 0.0], [0.0, 1.0], [-1.0, 0.0]]:
		var body: PlayerBody = _standing()
		for i: int in 20:
			_step(body, _keys(way[0], way[1], true))
			assert_false(body.sliding, str(way))
		assert_eq(body.crouch, 1.0, str(way))


## 低い姿勢から押し直したときも、走り直さずに滑れる。
func test_しゃがみ歩きから押し直すと滑る() -> void:
	var body: PlayerBody = _standing()
	_step(body, _keys(0.0, 0.0, true), 10)
	_step(body, _keys(1.0, 0.0, true), 10)
	assert_false(body.sliding, "押し直すまで滑らない")
	_step(body, _keys(0.0, 0.0, false))
	_step(body, _keys(1.0, 0.0, true))
	assert_true(body.sliding)


func test_グラップルの勢いで飛んでいる間に押すと_着地で滑り出す() -> void:
	var body: PlayerBody = _standing()
	body.y = 2.0
	body.on_ground = false
	body.grapple.flying = true
	_step(body, _keys(1.0, 0.0, false), 3)
	for i: int in 120:
		if body.on_ground:
			break
		_step(body, _keys(1.0, 0.0, true))
		assert_false(body.sliding, "空中では低くなるだけ")
	_step(body, _keys(1.0, 0.0, true))
	assert_true(body.sliding)


## 押し直し続けても、待ち時間より短い間隔では滑り出さず、走るより速く進まない。
func test_押し直し続けても_間隔は縮まらず_走るより速くならない() -> void:
	var body: PlayerBody = PlayerBody.at(-18.0, 0.0, 18.0)
	body.on_ground = true
	var starts: Array[float] = []
	var gone: float = 0.0
	var frames: int = roundi(Rules.SLIDE_INTERVAL * 3.0 / DT)
	for i: int in frames:
		var before: bool = body.sliding
		body.x = -18.0 # 壁に着かないよう、毎回もとの所から進める
		body.z = 18.0
		_step(body, _keys(1.0, 0.0, i % 30 != 0))
		gone += Vector2(body.going_x, body.going_z).length() * DT
		if body.sliding and not before:
			starts.append(i * DT)
	assert_gt(starts.size(), 1)
	for i: int in range(1, starts.size()):
		assert_gt(starts[i] - starts[i - 1], Rules.SLIDE_INTERVAL - DT * 1.5)
	assert_lt(gone, Rules.SPRINT_SPEED * frames * DT)

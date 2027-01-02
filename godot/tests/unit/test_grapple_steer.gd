extends GutTest
## グラップルのワイヤーにつながっている間に、移動キーと視点で好きな向きへ動けること。

const DT: float = 1.0 / 60.0


func before_each() -> void:
	Arena.use(Arena.FIRST)


func after_all() -> void:
	Arena.use(Arena.FIRST)


## 北の広い所から、14m ほど先の北の壁へ撃ち込み、0.25秒引かれた体。
func _flying() -> PlayerBody:
	var body: PlayerBody = PlayerBody.at(9.0, 0.0, -14.0)
	assert_true(body.grapple.start(body, 0.0, 0.35))
	_hold(body, 0.0, 0.0, 0.35, 15)
	assert_true(body.grapple.pulling)
	return body


## キーを frames 回の更新の間、押し続ける。
func _hold(body: PlayerBody, forward: float, side: float, pitch: float, frames: int, yaw: float = 0.0) -> void:
	var input: MoveInput = MoveInput.new()
	input.yaw = yaw
	input.forward = forward
	input.side = side
	input.pitch = pitch
	for i: int in frames:
		body.step(input, DT)


func _hook_far(body: PlayerBody) -> float:
	return sqrt((body.hook[0] - body.x) ** 2 + (body.hook[1] - body.y - Grapple.GRIP) ** 2 + (body.hook[2] - body.z) ** 2)


func test_左右のキーで_引かれる向きから外れて横へ動く() -> void:
	for side: float in [-1.0, 1.0]:
		var body: PlayerBody = _flying()
		var x: float = body.x
		_hold(body, 0.0, side, 0.35, 24)
		gut.p("0.4秒で横へ %.1fm" % absf(body.x - x))
		assert_gt((body.x - x) * side, 3.0)
		assert_gt(body.going_x * side, 10.0, "横の勢いがつく")


func test_見ている上下の向きへ動く() -> void:
	var still: PlayerBody = _flying()
	_hold(still, 0.0, 0.0, 0.35, 12)
	var up: PlayerBody = _flying()
	_hold(up, 1.0, 0.0, 1.3, 12)
	var down: PlayerBody = _flying()
	_hold(down, 1.0, 0.0, -1.3, 12)
	gut.p("0.2秒後の高さ 下 %.2f・そのまま %.2f・上 %.2f" % [down.y, still.y, up.y])
	assert_gt(up.y, still.y + 0.5)
	assert_lt(down.y, still.y - 0.5)


func test_後ろのキーで_ワイヤーを伸ばして離れ_届く距離より先へは行かない() -> void:
	var body: PlayerBody = _flying()
	_hold(body, -1.0, 0.0, 0.35, 20)
	assert_true(body.grapple.pulling)
	var far: float = _hook_far(body)
	_hold(body, -1.0, 0.0, 0.35, 40)
	assert_true(body.grapple.pulling)
	assert_gt(_hook_far(body), far + 2.0)
	# 東の壁まで 22m の所から、ワイヤーが外れるまで後ろへ
	body = PlayerBody.at(9.0, 0.0, -14.0)
	assert_true(body.grapple.start(body, -PI / 2.0, 0.12))
	var farthest: float = 0.0
	while body.grapple.pulling:
		farthest = maxf(farthest, _hook_far(body))
		_hold(body, -1.0, 0.0, 0.12, 1, -PI / 2.0)
	assert_between(farthest, Grapple.REACH - 2.0, Grapple.REACH + 0.5)


func test_ワイヤーの先より上へは_上を見て進んでも上がり続けない() -> void:
	var body: PlayerBody = _flying()
	var top: float = body.hook[1]
	var highest: float = 0.0
	while body.grapple.pulling:
		_hold(body, 1.0, 0.0, 1.5, 1)
		highest = maxf(highest, body.y)
	assert_lt(highest, top + 0.5)


func test_横へ回り込んでから外すと_その勢いのまま飛ぶ() -> void:
	var body: PlayerBody = _flying()
	_hold(body, 0.0, -1.0, 0.35, 10)
	var going: Vector2 = Vector2(body.going_x, body.going_z)
	assert_gt(going.length(), Rules.SPRINT_SPEED)
	assert_lt(body.going_x, -5.0)
	body.grapple.release(body)
	_hold(body, 0.0, 0.0, 0.35, 3)
	assert_almost_eq(Vector2(body.going_x, body.going_z), going, Vector2.ONE * 1e-3)


func test_壁に当たっても_キーの向きへ沿って動き続ける() -> void:
	var body: PlayerBody = _flying()
	var along: float = 0.0
	while body.grapple.pulling: # 北の壁へ押しつけながら、西へ
		var x: float = body.x
		_hold(body, 1.0, -1.0, 0.35, 1)
		assert_true(BodyPhysics.fits(body.x, body.y, body.z, body.crouch))
		if body.z < -Arena.HALF + Rules.RADIUS + 0.1:
			along += x - body.x
	assert_gt(along, 1.0, "壁に触れても止まらない")


## どのマップでも、でたらめに動き回っても、めり込まず、登れない所に立たず、相手に届く知らせが捨てられない。
func test_でたらめに動いても_登れない所に立たず_知らせも届く() -> void:
	var random: SeededRandom = SeededRandom.new(7)
	var highest: float = 0.0
	var tried: int = 0
	for number: int in Arena.numbers():
		Arena.use(number)
		for spot: Vector2i in Arena.spawns:
			for i: int in 8:
				var body: PlayerBody = PlayerBody.at(spot.x, 0.0, spot.y)
				if not body.grapple.start(body, TAU / 8.0 * i, 0.15 + 0.2 * (i % 4)):
					continue
				tried += 1
				var bad: String = ""
				var input: MoveInput = MoveInput.new()
				for frame: int in 300:
					if frame % 12 == 0:
						input.forward = floorf(random.next() * 3.0) - 1.0
						input.side = floorf(random.next() * 3.0) - 1.0
						input.yaw = random.next() * TAU
						input.pitch = random.next() * 3.0 - 1.5
					input.jump = frame > 60 and random.next() < 0.05
					body.step(input, DT)
					highest = maxf(highest, body.y)
					if not BodyPhysics.fits(body.x, body.y, body.z, body.crouch):
						bad = "めり込んだ"
					elif body.on_ground and body.y >= Arena.closed_of(number) - 1e-3:
						bad = "登れない所に立った"
					elif Wire.parse_guest(Wire.with_pose("state", Pose.of(body, input.yaw, input.pitch, 1))) == null:
						bad = "知らせが捨てられた"
					if bad != "":
						break
				assert_eq(bad, "", "マップ%d %s 向き%d" % [number, spot, i])
	gut.p("%d 通り、いちばん高い所 %.1fm" % [tried, highest])
	assert_gt(tried, 200)

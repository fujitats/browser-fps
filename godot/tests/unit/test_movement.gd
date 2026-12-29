extends GoldenTest
## 移動・ダッシュ・しゃがみ・スライディング・ジャンプ・ブリンクが JS 版と同じ動きになるか。


func test_同じ操作で同じ所へ動く() -> void:
	for scene: Dictionary in golden("movement"):
		assert_true(_replay(scene), scene.name)


func _replay(scene: Dictionary) -> bool:
	var body: PlayerBody = PlayerBody.at(scene.start[0], scene.start[1], scene.start[2])
	var every: int = int(scene.every)
	var frame: int = 0
	for s: Dictionary in scene.segments:
		var input: MoveInput = MoveInput.new()
		input.forward = s.forward
		input.side = s.side
		input.yaw = s.yaw
		input.pitch = s.pitch
		input.jump = s.jump
		input.sprint = s.sprint
		input.crouch = s.crouch
		for i: int in int(s.frames):
			body.step(input, 1.0 / float(scene.rate))
			frame += 1
			if frame % every != 0:
				continue
			var got: Array = [body.x, body.y, body.z, body.vy, body.crouch, body.step_offset, body.slide_speed, body.blink_wait,
				int(body.on_ground), int(body.sprinting), int(body.sliding)]
			if not same(got, scene.samples[frame / every - 1], "%s の %d フレーム目" % [scene.name, frame]):
				return false
	return true

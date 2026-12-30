extends GutTest
## 左右の向きには上限がなく、何回転でも回せる。角度が一周する所でも飛ばない。

const DT: float = 1.0 / 60.0
## 1回に回す角度(ラジアン)
const STEP: float = 0.1
## 3回転と少し
const STEPS: int = 200


## 2つの向きの差。何回転していても、近い方の角度で返す。
func _between(from: float, to: float) -> float:
	return angle_difference(from, to)


func test_自分の視点は_左右に何回転しても回り_画面も同じだけ回る() -> void:
	var arena: ArenaView = ArenaView.new()
	add_child_autofree(arena)
	var play: Play = Play.new(SoloSession.new("テスト", 0, SeededRandom.new(1)))
	play.tick(DT, DT)
	for way: float in [-1.0, 1.0]:
		var start: float = play.yaw
		var wrong: int = 0
		for i: int in STEPS:
			var before: float = arena._camera.rotation.y
			play.look(way * STEP, 0.0)
			play.tick(DT, DT * (i + 2))
			arena.show_play(play, DT)
			if i > 0 and absf(_between(before, arena._camera.rotation.y) - way * STEP) > 0.001:
				wrong += 1
		assert_almost_eq(play.yaw - start, way * STEP * STEPS, 0.001)
		assert_eq(wrong, 0, "画面の向きが、回した分と違った回数")


func test_復活の後も_左右に回る() -> void:
	var play: Play = Play.new(SoloSession.new("テスト", 0, SeededRandom.new(1)))
	play.tick(DT, DT)
	for again: int in 2:
		var life: int = play.life
		var world: GameWorld = play.session._world
		world._spawn(world.players[play.session.my_id])
		for i: int in 10:
			play.tick(DT, DT * (i + 2 + again * 10))
		assert_eq(play.life, life + 1)
		for way: float in [-1.0, 1.0]:
			var start: float = play.yaw
			for i: int in STEPS:
				play.look(way * STEP, 0.0)
			assert_almost_eq(play.yaw - start, way * STEP * STEPS, 0.001)


## 相手の向きは、届いた2つの向きの間を近い方へ回って映す。
func test_相手の向きは_一周する所でも飛ばない() -> void:
	for way: float in [-1.0, 1.0]:
		var buffer: SnapshotBuffer = SnapshotBuffer.new()
		for i: int in 3:
			var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
			p.id = 1
			p.life = 1
			p.yaw = wrapf(way * (PI - 0.1 + 0.2 * i), -PI, PI) # 2つ目で π をまたぐ
			var snapshot: Snapshot = Snapshot.new()
			snapshot.time = i * 0.1
			snapshot.players = [p]
			buffer.push(snapshot, snapshot.time)
		for k: int in 5:
			var shown: float = buffer.sample(0.1 + k * 0.025)[0].yaw
			assert_almost_eq(_between(way * (PI - 0.1 + 0.05 * k), shown), 0.0, 0.001)


func test_ボットも_左右に何回転でも回り_近い方へ回る() -> void:
	for way: float in [-1.0, 1.0]:
		var brain: BotBrain = BotBrain.new()
		brain._bot = Fighter.new()
		var total: float = 0.0
		var backward: int = 0
		for i: int in STEPS:
			var before: float = brain._bot.yaw
			brain._turn_to(wrapf(way * STEP * i, -PI, PI), DT)
			var turned: float = _between(before, brain._bot.yaw)
			total += turned
			if turned * way < 0.0:
				backward += 1
		assert_gt(total * way, TAU * 2.0)
		assert_eq(backward, 0, "逆へ回った回数")

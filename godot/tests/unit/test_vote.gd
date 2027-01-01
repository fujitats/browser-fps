extends GutTest
## 次のマップの投票。締め切り・決め方・選び直し・画面・操作が決まりどおりで、オンラインでも全員同じか。

const DT: float = 1.0 / 60.0
## 1秒戦って、8秒の結果を見せ終わるまで
const TO_VOTE: int = 60 + 480
const VOTE_FRAMES: int = 600

var _rooms: Dictionary = {}
var _time: float = 0.0


## いつも同じ値を返す乱数。
class FixedRandom extends RandomSource:
	var value: float

	func _init(p_value: float) -> void:
		value = p_value

	func next() -> float:
		return value


func before_each() -> void:
	_time = 0.0


func after_each() -> void:
	Arena.use(Arena.FIRST)
	for network: FakeNetwork in _rooms.values():
		network._links.clear()
	_rooms.clear()


func _updates(world: GameWorld, count: int) -> void:
	for i: int in count:
		world.update(DT)


func _voting_world(people: int, random: RandomSource = null) -> GameWorld:
	var world: GameWorld = GameWorld.new(random if random != null else SeededRandom.new(1))
	for i: int in people:
		world.add("人%d" % (i + 1))
	world.clock.set_length(1.0)
	_updates(world, TO_VOTE)
	assert_true(world.clock.voting)
	return world


# ---- 決め方 ----

func test_票がいちばん多いマップになる() -> void:
	assert_eq(MapVote.leaders([2, 3, 2, 0] as Array[int]), [2] as Array[int])
	assert_eq(MapVote.count([2, 3, 2, 0] as Array[int])[2], 2)
	for value: float in [0.0, 0.5, 0.999]:
		assert_eq(MapVote.pick([2, 3, 2, 0] as Array[int], FixedRandom.new(value)), 2, "乱数によらない")


func test_同数なら_その中からランダムに選ぶ() -> void:
	var votes: Array[int] = [3, 1, 3, 1, 2]
	assert_eq(MapVote.leaders(votes), [1, 3] as Array[int])
	assert_eq(MapVote.pick(votes, FixedRandom.new(0.0)), 1)
	assert_eq(MapVote.pick(votes, FixedRandom.new(0.999)), 3)


func test_誰も投票しなければ_全部のマップからランダムに選ぶ() -> void:
	for votes: Array in [[], [0, 0]]:
		var none: Array[int] = []
		none.assign(votes)
		var seen: Dictionary = {}
		for i: int in Arena.COUNT:
			seen[MapVote.pick(none, FixedRandom.new((i + 0.5) / Arena.COUNT))] = true
		assert_eq(seen.keys(), Arena.numbers(), "今と同じマップも含む")


func test_登録されているすべてのマップに_名前がある() -> void:
	for number: int in Arena.numbers():
		assert_true(Arena.NAMES.has(number), "マップ %d の名前を、arena.gd の NAMES に足してください。投票の画面に出ます" % number)


# ---- 試合の中 ----

func test_10秒で締め切り_決まったマップで始まる() -> void:
	var world: GameWorld = _voting_world(2)
	world.vote(1, 3)
	_updates(world, VOTE_FRAMES - 1)
	assert_eq([world.clock.voting, world.map], [true, 1], "締め切りの1回手前")
	world.vote(2, 3)
	_updates(world, 1)
	assert_eq([world.clock.voting, world.clock.number, world.map], [false, 2, 3])
	world.vote(1, 2) # 締め切った後の票は数えない
	assert_eq(world.players[1].vote, 3)


func test_締め切りまで何度でも変えられ_同じマップも選べる() -> void:
	var world: GameWorld = _voting_world(1)
	for number: int in [2, 3, 2, 1]:
		world.vote(1, number)
		assert_eq(MapVote.count(world.snapshot().votes())[number], 1)
		assert_eq(world.snapshot().votes(), [number] as Array[int], "前の票は残らない")
	_updates(world, VOTE_FRAMES)
	assert_eq([world.clock.number, world.map], [2, 1], "同じマップが続く")


func test_投票できるのは_投票の間の人だけで_ないマップは選べない() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("自分")
	var bot: Fighter = world.add("ボット", true)
	world.clock.set_length(1.0)
	world.vote(me.id, 2)
	_updates(world, TO_VOTE - 1)
	world.vote(me.id, 2)
	assert_eq(me.vote, 0, "戦っている間と、結果の間")
	_updates(world, 1)
	for number: int in [0, -1, Arena.COUNT + 1]:
		world.vote(me.id, number)
	world.vote(bot.id, 2)
	world.vote(99, 2)
	assert_eq([me.vote, bot.vote], [0, 0])


func test_前のラウンドの票は_次の投票に残らない() -> void:
	var world: GameWorld = _voting_world(1)
	world.vote(1, 2)
	_updates(world, VOTE_FRAMES)
	assert_eq(world.snapshot().votes(), [0] as Array[int])
	_updates(world, TO_VOTE)
	assert_true(world.clock.voting)
	assert_eq(world.players[1].vote, 0)


func test_抜けた人の票は数えない() -> void:
	var world: GameWorld = _voting_world(3)
	world.vote(1, 2)
	world.vote(2, 3)
	world.vote(3, 3)
	world.remove(2)
	world.remove(3)
	_updates(world, VOTE_FRAMES)
	assert_eq([world.map, world.won_votes, world.tied_maps], [2, 1, 1])


# ---- オンライン ----

func _join(session: Session) -> Play:
	session.open()
	session.wait(DT)
	return Play.new(session)


func _guest(name: String) -> Play:
	return _join(GuestSession.new(name, FakeNetwork.CODE, FakeNetwork.new(_rooms)))


func _step(plays: Array[Play], frames: int) -> void:
	for i: int in frames:
		_time += DT
		for play: Play in plays:
			if play.session.my_id == 0:
				play.session.wait(DT)
			else:
				play.tick(DT, _time)


func test_オンラインで_全員に同じ票と残り時間と結果が見え_途中で入った人も投票できる() -> void:
	var host: HostSession = HostSession.new("親", 2, FakeNetwork.new(_rooms), SeededRandom.new(5))
	var plays: Array[Play] = [_join(host)]
	host.set_round_seconds(1.0)
	plays.append(_guest("参加者"))
	_step(plays, TO_VOTE + 10)
	plays[0].vote(1)
	plays[1].vote(2)
	_step(plays, 10)
	plays.append(_guest("途中から"))
	_step(plays, 10)
	_same(plays, [1, 2, 0], 1)
	assert_true(plays[2].voting, "投票の間に入った人にも、投票の画面が出る")
	plays[2].vote(3)
	_step(plays, 10)
	_same(plays, [1, 2, 3], 1)
	plays[2].vote(2)
	_step(plays, 10)
	_same(plays, [1, 2, 2], 1)
	_step(plays, VOTE_FRAMES - 40)
	_same(plays, [0, 0, 0], 2)
	for play: Play in plays:
		assert_eq([play.voting, play.resting, play.alive], [false, false, true])
		assert_eq(RoundVote.reason(play.buffer.latest()), "投票で決まりました（2票）")


func test_締め切りの後に投票した人が抜けても_全員と途中で入った人に_決まったときの結果が出る() -> void:
	var host: HostSession = HostSession.new("親", 2, FakeNetwork.new(_rooms), SeededRandom.new(5))
	var plays: Array[Play] = [_join(host)]
	host.set_round_seconds(1.0)
	plays.append(_guest("投票した人"))
	plays.append(_guest("残る人"))
	_step(plays, TO_VOTE + 10)
	assert_true(plays[1].voting)
	plays[1].vote(2)
	_step(plays, VOTE_FRAMES)
	_same(plays, [0, 0, 0], 2)
	plays[1].session.leave()
	plays.remove_at(1)
	_step(plays, 10)
	plays.append(_guest("後から"))
	_step(plays, 10)
	_same(plays, [0, 0, 0], 2)
	for play: Play in plays:
		var latest: Snapshot = play.buffer.latest()
		assert_false(latest.players.any(func(p: Snapshot.PlayerView) -> bool: return p.name == "投票した人"))
		assert_gt(latest.clock.news_left, 0.0, "まだ知らせている間")
		assert_eq(RoundVote.reason(latest), "投票で決まりました（1票）")


func _same(plays: Array[Play], votes: Array, map: int) -> void:
	for play: Play in plays:
		var latest: Snapshot = play.buffer.latest()
		var seen: Array = latest.players.filter(func(p: Snapshot.PlayerView) -> bool: return not p.bot).map(func(p: Snapshot.PlayerView) -> int: return p.vote)
		assert_eq(seen, votes)
		assert_eq(play.map, map)
		assert_almost_eq(latest.clock.left, plays[0].buffer.latest().clock.left, 0.05)


func test_通信の形() -> void:
	assert_eq(Wire.parse_guest(Wire.vote(2)).map, 2)
	for bad: Variant in [0, Arena.COUNT + 1, 1.5, "2", null, NAN]:
		assert_null(Wire.parse_guest({"type": "vote", "map": bad}), str(bad))
	var snapshot: Snapshot = _voting_world(2).snapshot()
	snapshot.players[1].vote = 3
	snapshot.clock.news_left = 1.5
	snapshot.won_votes = 4
	snapshot.tied_maps = 2
	var raw: Dictionary = Wire.from_snapshot(snapshot)
	var read: Snapshot = Wire.to_snapshot(raw)
	assert_eq([read.clock.voting, read.clock.news_left, read.votes()], [true, 1.5, [0, 3] as Array[int]])
	assert_eq([read.won_votes, read.tied_maps], [4, 2])
	for bad: Array in [["wonVotes", -1], ["wonVotes", 0.5], ["tiedMaps", 0], ["tiedMaps", "1"]]:
		var broken: Dictionary = raw.duplicate(true)
		broken.round[bad[0]] = bad[1]
		assert_null(Wire.to_snapshot(broken), str(bad))
	raw.players[1].vote = Arena.COUNT + 1
	assert_null(Wire.to_snapshot(raw), "ないマップの票は読まない")


func test_部屋の一覧に出す残りは_結果の間も投票の時間を含む() -> void:
	var clock: RoundClock = RoundClock.new()
	clock.set_length(1.0)
	var seen: Array = []
	for seconds: float in [0.0, 1.0, 8.0]: # 戦う、結果、投票
		clock.advance(seconds)
		var card: RoomCard = Wire.to_card(Wire.card("ABC234", "親", 1, 1, clock))
		seen.append([card.resting, card.left])
	assert_eq(seen, [[false, 1.0], [true, 18.0], [true, 10.0]])


# ---- 画面 ----

func _solo_hud(window: Vector2) -> Array:
	var screen: Control = Control.new()
	add_child_autofree(screen)
	screen.size = window
	var hud: Hud = Hud.new()
	screen.add_child(hud)
	var play: Play = Play.new(SoloSession.new("自分", 3, SeededRandom.new(1)))
	play.session.set_round_seconds(1.0)
	_step([play], TO_VOTE + 5)
	hud.show_play(play, 0.0, DT)
	return [screen, hud, play]


func test_1人で遊ぶときも投票の画面が出て_すべてのマップが窓に収まる() -> void:
	var made: Array = _solo_hud(Vector2(1280, 720))
	var hud: Hud = made[1]
	assert_eq([hud.ballot.visible, hud._result.visible, hud._playing.visible], [true, false, false])
	assert_eq(hud.ballot._cards.map(func(c: RoundVote.Card) -> int: return c.number), Arena.numbers())
	var few: Array[RoundVote.Card] = hud.ballot._cards.duplicate()
	for count: int in [1, few.size(), 6, 9, 12]:
		hud.ballot._cards.clear()
		for i: int in count: # マップが増えても収まる
			var card: RoundVote.Card = RoundVote.Card.new()
			card.number = few[i % few.size()].number
			card.picture = few[i % few.size()].picture
			hud.ballot._cards.append(card)
		for window: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(3440, 1440), Vector2(650, 400), Vector2(800, 240), Vector2(480, 900)]:
			(made[0] as Control).size = window
			hud.ballot._fit()
			var k: float = hud.ballot._scale
			for i: int in count:
				var rect: Rect2 = hud.ballot._cards[i].rect
				var with_text: Rect2 = rect.grow_individual(0.0, RoundVote.HEAD * k if i == 0 else 0.0, 0.0, RoundVote.FOOT * k if i == count - 1 else 0.0)
				assert_true(Rect2(Vector2.ZERO, window).grow(0.5).encloses(with_text), "%d個 %s %s" % [count, window, with_text])
				for j: int in i:
					assert_false(rect.intersects(hud.ballot._cards[j].rect))


func test_次のラウンドの初めに_決まったマップとわけを知らせる() -> void:
	var made: Array = _solo_hud(Vector2(1280, 720))
	var hud: Hud = made[1]
	var play: Play = made[2]
	play.vote(3)
	_step([play], VOTE_FRAMES)
	hud.show_play(play, 0.0, DT)
	assert_eq([hud.ballot.visible, hud._news.visible], [false, true])
	assert_eq([hud._news_name.text, hud._news_reason.text], ["マップ: 織り路地", "投票で決まりました（1票）"])
	var latest: Snapshot = play.buffer.latest()
	latest.won_votes = 0
	assert_eq(RoundVote.reason(latest), "投票がなかったので、ランダムに決まりました")
	latest.won_votes = 1
	latest.tied_maps = 2
	assert_eq(RoundVote.reason(latest), "1票ずつで並んだので、ランダムに決まりました")
	latest.clock.news_left = 0.0
	hud.show_play(play, 0.0, DT)
	assert_false(hud._news.visible)


# ---- 操作 ----

func test_数字キーとクリックで投票し_試合の操作にはしない() -> void:
	var held: Array[bool] = [true]
	var main: Main = Main.new()
	main.holds_mouse = func() -> bool: return held[0]
	add_child_autofree(main)
	var play: Play = Play.new(SoloSession.new("自分", 0, SeededRandom.new(1)))
	play.session.set_round_seconds(1.0)
	main.play = play
	main.menu.visible = false
	_press_key(main, KEY_2)
	_step([play], TO_VOTE + 5)
	assert_eq(play.buffer.latest().votes(), [0] as Array[int], "投票の前に押した数字は使わない")
	main.hud.visible = true
	main.hud.show_play(play, 0.0, DT)
	_press_key(main, KEY_2)
	_step([play], 3)
	assert_eq(play.buffer.latest().votes(), [2] as Array[int])
	_press_key(main, KEY_KP_3)
	_step([play], 3)
	assert_eq(play.buffer.latest().votes(), [3] as Array[int])
	_click(main, Vector2.ZERO)
	_step([play], 3)
	assert_eq(play.buffer.latest().votes(), [3] as Array[int], "カードの外のクリックでは変わらない")
	var yaw: float = play.yaw
	var ballot: RoundVote = main.hud.ballot
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.relative = ballot._cards[0].rect.get_center() - ballot._pointer
	main._input(motion)
	_click(main, Vector2.ZERO)
	_step([play], 3)
	assert_eq(play.buffer.latest().votes(), [1] as Array[int], "固定したまま、矢印を動かして選ぶ")
	assert_eq([play.yaw, play.controls.firing], [yaw, false], "視点は動かず、撃たない")
	held[0] = false
	_click(main, ballot._cards[1].rect.get_center())
	_step([play], 3)
	assert_eq(play.buffer.latest().votes(), [2] as Array[int], "固定されていなければ、本物の矢印の場所で選ぶ")
	main.play = null


func _press_key(main: Main, key: Key) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.physical_keycode = key
		event.pressed = pressed
		main._input(event)


func _click(main: Main, at: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.pressed = pressed
		main._input(event)

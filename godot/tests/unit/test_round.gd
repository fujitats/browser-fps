extends GutTest
## ラウンドの切り替え・2つの記録と順位・画面の表示が、1人用でもオンラインでも決まりどおりか。

const DT: float = 1.0 / 60.0
const RESULT_FRAMES: int = 480
## 結果(8秒)と投票(10秒)を合わせた、ラウンドの合間
const REST_FRAMES: int = 1080
const LONG_NAME: String = "ながいなまえのプレイヤー"

var _rooms: Dictionary = {}
var _time: float = 0.0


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


func _kill(world: GameWorld, by: Fighter, target: Fighter) -> void:
	target.guard_until = 0.0
	world._damage(by, target, false, Rules.MAX_HP)


# ---- 切り替わり ----

func test_5分でラウンドが終わり_8秒の結果と10秒の投票の後に次が始まる() -> void:
	assert_eq(RoundClock.PLAY_SECONDS, 300.0)
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	world.add("a")
	for number: int in [1, 2, 3]:
		_updates(world, 17999)
		assert_eq([world.clock.number, world.clock.resting], [number, false], "5分の1回手前")
		_updates(world, 1)
		assert_eq([world.clock.number, world.clock.resting, world.clock.left], [number, true, 8.0], "ちょうど5分")
		_updates(world, RESULT_FRAMES - 1)
		assert_eq([world.clock.resting, world.clock.voting], [true, false])
		_updates(world, 1)
		assert_eq([world.clock.number, world.clock.resting, world.clock.voting, world.clock.left], [number, true, true, 10.0], "続けて投票")
		_updates(world, 599)
		assert_true(world.clock.voting, "締め切りの1回手前")
		_updates(world, 1)
		assert_eq([world.clock.number, world.clock.resting, world.clock.voting, world.clock.left], [number + 1, false, false, 300.0])


func test_次のラウンドでは_全員を出し直し_分身を消し_ラウンドの記録だけを0に戻す() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(2))
	var a: Fighter = world.add("a")
	var b: Fighter = world.add("b")
	var c: Fighter = world.add("c", true)
	world.clock.set_length(2.0)
	_kill(world, a, b)
	_updates(world, 1)
	assert_gt(world.clones_of(b.id).size(), 0)
	_kill(world, a, c)
	var clone: Fighter = world.clones_of(b.id)[0]
	_kill(world, clone, a) # 分身が倒した分は、持ち主の得点
	_kill(world, a, clone) # 分身を倒しても得点にならない
	a.weapon.ammo = 1
	var before: Array = [[a.total_kills, a.total_deaths], [b.total_kills, b.total_deaths], [c.total_kills, c.total_deaths]]
	assert_eq(before, [[2, 1], [1, 1], [0, 1]])
	while not world.clock.resting:
		world.update(DT)
	before = [[a.total_kills, a.total_deaths], [b.total_kills, b.total_deaths], [c.total_kills, c.total_deaths]]
	var lives: Array = [a.life, b.life, c.life]
	assert_gt(a.kills, 1, "結果を見せている間は、ラウンドの記録を残す")
	_updates(world, REST_FRAMES)
	assert_eq(world.clock.number, 2)
	assert_eq(world.players.values(), [a, b, c], "分身はいない")
	var spots: Dictionary = {}
	for p: Fighter in [a, b, c]:
		assert_eq([p.kills, p.deaths, p.alive, p.hp, p.weapon.ammo], [0, 0, true, Rules.MAX_HP, Rules.MAGAZINE], p.name)
		spots[Vector2(p.x, p.z)] = true
	assert_eq(spots.size(), 3, "別々の場所に出る")
	assert_eq([a.life, b.life, c.life], [lives[0] + 1, lives[1] + 1, lives[2] + 1])
	assert_eq([[a.total_kills, a.total_deaths], [b.total_kills, b.total_deaths], [c.total_kills, c.total_deaths]], before, "全体の記録は残る")
	_kill(world, a, b)
	assert_eq([a.kills, a.total_kills, b.deaths, b.total_deaths], [1, before[0][0] + 1, 1, before[1][1] + 1], "次のラウンドの分も、全体に足す")


func test_結果を見せている間は_全員が止まり_何も決まらない() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(3))
	var a: Fighter = world.add("a")
	var b: Fighter = world.add("b")
	var bot: Fighter = world.add("c", true)
	world.clock.set_length(1.0)
	_updates(world, 58)
	_kill(world, a, b) # 終わる直前に倒れた人は、結果の間は復活せず、分身も次のラウンドに残らない
	_updates(world, 2)
	assert_true(world.clock.resting)
	world.take_events()
	var at: Array = [bot.x, bot.y, bot.z, bot.yaw]
	var pose: Pose = Pose.of(a, 0.0, 0.0, a.life)
	pose.x += 1.0
	var stood: float = a.x
	_updates(world, REST_FRAMES - 1)
	assert_false(world.shoot_from(a.id, pose, world.time, false))
	assert_null(world.scan_from(a.id, pose))
	world.move(a.id, pose)
	world.respawn(b.id, b.life)
	assert_eq([a.x, b.alive], [stood, false])
	assert_eq([bot.x, bot.y, bot.z, bot.yaw], at)
	assert_eq(world.take_events(), [])
	_updates(world, 1)
	assert_true(b.alive)
	_updates(world, 1)
	assert_eq(world.clones_of(b.id), [])
	assert_true(world.shoot_from(a.id, Pose.of(a, 0.0, 0.0, a.life), world.time, false), "次のラウンドでは撃てる")


func test_ボット戦が_ラウンドをまたいで続く() -> void:
	var play: Play = Play.new(SoloSession.new("自分", Rules.SOLO_BOTS, SeededRandom.new(4)))
	play.session.set_round_seconds(10.0)
	play.controls.firing = true
	for i: int in 602: # 画面には 1/30 秒ごとに届く
		_time += DT
		play.tick(DT, _time)
	assert_true(play.resting)
	var body: PlayerBody = play.body
	var at: Vector3 = Vector3(body.x, body.y, body.z)
	play.controls.forward = true
	for i: int in 100:
		play.controls.firing = true
		_time += DT
		play.tick(DT, _time)
	assert_eq(Vector3(body.x, body.y, body.z), at, "結果の間は動けない")
	assert_false(play.controls.firing, "押したままでも、次のラウンドの初めに撃たない")
	for i: int in 1300:
		_time += DT
		play.tick(DT, _time)
	assert_false(play.resting)
	assert_eq(play.buffer.latest().clock.number, 2)
	assert_ne(play.body, body, "出し直される")


## 誰も倒れないので、life は出し直した回数だけ増える。
func test_ラウンドが変わるたびに_投票で決まったマップで_1回だけ出し直す() -> void:
	var host: HostSession = HostSession.new("親", 0, FakeNetwork.new(_rooms), SeededRandom.new(6))
	host.set_round_seconds(1.0)
	var online: Array[Play] = [_join(host)]
	online.append(_join(GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(_rooms))))
	_check_rounds(online)
	Arena.use(Arena.FIRST)
	var solo: SoloSession = SoloSession.new("自分", 0, SeededRandom.new(6))
	solo.set_round_seconds(1.0)
	_check_rounds([Play.new(solo)])


func _check_rounds(plays: Array[Play]) -> void:
	_step(plays, 20)
	for want: Array in [[1, 1], [2, 2], [3, 3], [4, 4], [5, 5], [6, 6], [7, 1]]:
		for play: Play in plays:
			assert_eq([play.buffer.latest().clock.number, play.map, play.life], [want[0], want[1], want[0]], "ラウンド・マップ・life")
			assert_has(Arena.spawns, Vector2i(roundi(play.body.x), roundi(play.body.z)), "いまのマップの出現地点に出る")
		_step(plays, 60 + RESULT_FRAMES)
		plays[-1].vote(Arena.after(want[1]))
		_step(plays, 600)


# ---- 順位 ----

func _view(id: int, round_score: Array, total: Array, owner: int = 0) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.name = "人%d" % id
	p.kills = round_score[0]
	p.deaths = round_score[1]
	p.total_kills = total[0]
	p.total_deaths = total[1]
	p.owner = owner
	p.alive = true
	return p


func test_ラウンドと全体の順位を_それぞれの記録で決め_同点は被撃破_先に入った順() -> void:
	var players: Array[Snapshot.PlayerView] = [
		_view(5, [2, 1], [4, 9]), _view(4, [2, 0], [9, 9]), _view(3, [2, 1], [9, 3]), _view(2, [0, 0], [20, 5]), _view(1, [0, 0], [4, 9]), _view(9, [50, 0], [50, 0], 2)]
	var ids: Callable = func(p: Snapshot.PlayerView) -> int: return p.id
	assert_eq(Ranking.by_round(players).map(ids), [4, 3, 5, 1, 2])
	assert_eq(Ranking.by_total(players).map(ids), [2, 3, 4, 1, 5])


# ---- オンライン ----

func _join(session: Session) -> Play:
	session.open()
	session.wait(DT)
	return Play.new(session)


func _step(plays: Array[Play], frames: int) -> void:
	for i: int in frames:
		_time += DT
		for play: Play in plays:
			if play.session.my_id == 0:
				play.session.wait(DT)
			else:
				play.tick(DT, _time)


func _same_match(plays: Array[Play], label: String) -> void:
	var seen: Array = plays.map(func(play: Play) -> Array:
		var latest: Snapshot = play.buffer.latest()
		return [latest.clock.number, latest.clock.resting, Ranking.by_round(latest.players).map(_row), Ranking.by_total(latest.players).map(_row)])
	for i: int in plays.size():
		assert_eq(seen[i], seen[0], label)
		assert_eq(plays[i].resting, plays[0].resting, label)
		assert_almost_eq(plays[i].buffer.latest().clock.left, plays[0].buffer.latest().clock.left, 0.05, label + ": 残り時間")


func _row(p: Snapshot.PlayerView) -> Array:
	return [p.id, p.kills, p.deaths, p.total_kills, p.total_deaths]


func test_オンラインでも_全員の画面で残り時間と順位と切り替わりが同じで_途中から入っても同じ() -> void:
	var host: HostSession = HostSession.new("親", 0, FakeNetwork.new(_rooms), SeededRandom.new(5))
	var plays: Array[Play] = [_join(host)]
	host.set_round_seconds(5.0)
	plays.append(_join(GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(_rooms))))
	_step(plays, 30)
	var world: GameWorld = host._world
	_kill(world, world.players[2], world.players[1])
	_step(plays, 30)
	_same_match(plays, "1回目のラウンド")
	assert_eq(plays[1].buffer.latest().find(2).kills, 1)
	plays.append(_join(GuestSession.new("途中から", FakeNetwork.CODE, FakeNetwork.new(_rooms))))
	_step(plays, 10)
	_same_match(plays, "戦っている途中で入る")
	assert_almost_eq(plays[2].buffer.latest().clock.left, 5.0 - 70 * DT, 0.1)
	_step(plays, 250)
	assert_true(plays[0].resting)
	plays.append(_join(GuestSession.new("結果の間に", FakeNetwork.CODE, FakeNetwork.new(_rooms))))
	_step(plays, 10)
	_same_match(plays, "結果の間に入る")
	assert_eq(plays[3].buffer.latest().find(2).kills, 1, "そのラウンドの結果が見える")
	_step(plays, REST_FRAMES)
	_same_match(plays, "2回目のラウンド")
	for play: Play in plays:
		assert_eq(play.buffer.latest().clock.number, 2)
		assert_false(play.resting)
		var winner: Snapshot.PlayerView = play.buffer.latest().find(2)
		assert_eq([winner.kills, winner.total_kills], [0, 1])
		assert_eq(play.life, world.players[play.session.my_id].life, "全員が新しい命で始める")
		assert_true(play.alive)


# ---- 画面 ----

func _hud(window: Vector2, people: int) -> Array:
	var screen: Control = Control.new()
	add_child_autofree(screen)
	screen.size = window
	var hud: Hud = Hud.new()
	screen.add_child(hud)
	var play: Play = Play.new(SoloSession.new("自分", people - 1, SeededRandom.new(1)))
	play.tick(DT, 0.0)
	return [screen, hud, play]


func _texts(table: GridContainer) -> Array:
	return table.get_children().map(func(cell: Label) -> String: return (cell as FaceLabel).words() if cell is FaceLabel else cell.text)


func test_右上はラウンドの順位で並べ_ラウンドと合計のポイントと撃破と被撃破を出す() -> void:
	var made: Array = _hud(Vector2(1280, 720), 2)
	var hud: Hud = made[1]
	var latest: Snapshot = (made[2] as Play).buffer.latest()
	latest.players.assign([_view(1, [1, 2], [30, 4]), _view(2, [3, 0], [5, 16])])
	for row: Array in [[300.0, "ラウンド 1　残り 5:00"], [299.0, "ラウンド 1　残り 4:59"], [9.2, "ラウンド 1　残り 0:10"], [0.01, "ラウンド 1　残り 0:01"]]:
		latest.clock.left = row[0]
		hud.show_play(made[2], 0.0, DT)
		assert_eq(hud._clock.text, row[1])
	assert_eq(_texts(hud._scores), ["", "ラウンド", "", "合計", "", "", "ポイント", "撃破 / 被撃破", "ポイント", "撃破 / 被撃破",
		"人2", "3.0", "3 / 0", "-3.0", "5 / 16", "人1", "0.0", "1 / 2", "28.0", "30 / 4"])
	assert_false(hud._result.visible)
	latest.clock.resting = true
	latest.clock.left = 7.5
	hud.show_play(made[2], 0.0, DT)
	assert_true(hud._result.visible)
	assert_false(hud._scores.is_visible_in_tree(), "結果と重なるので隠す")
	assert_eq(hud._result._title.text, "ラウンド 1 の結果")
	assert_eq(hud._result._next.text, "次のマップの投票まで 8秒")
	assert_eq(_texts(hud._result._round_table), ["順位", "名前", "ポイント", "撃破", "被撃破", "1", "人2", "3.0", "3", "0", "2", "人1", "0.0", "1", "2"])
	assert_eq(_texts(hud._result._total_table), ["順位", "名前", "ポイント", "撃破", "被撃破", "1", "人1", "28.0", "30", "4", "2", "人2", "-3.0", "5", "16"])


## 満員・長い名前・3桁の合計でも、結果は窓に収まり、右上の表は左上の記録と残り時間に重ならない。
func test_小さい窓でも_表示が収まり重ならない() -> void:
	var made: Array = _hud(Vector2(1280, 720), Rules.MAX_HUMANS + Rules.ROOM_BOTS)
	var hud: Hud = made[1]
	var play: Play = made[2]
	var latest: Snapshot = play.buffer.latest()
	for p: Snapshot.PlayerView in latest.players:
		p.name = LONG_NAME
		p.kills = 28
		p.deaths = 28
		p.total_kills = 128
		p.total_deaths = 128
	for i: int in KillLog.MOST_LINES:
		play.kill_log.add(LONG_NAME + "の分身", LONG_NAME + "の分身", SkinLook.new(3, 1), SkinLook.new(3, 1))
	hud.show_room("ABC234")
	latest.clock.number = 3
	latest.clock.left = 299.0
	# 窓の大きさと、合計の撃破・被撃破。桁が増えると表が広がる。最後は、大きい窓から戻したとき
	for want: Array in [[Vector2(800, 240), 128], [Vector2(650, 400), 12], [Vector2(650, 400), 128], [Vector2(720, 450), 128], [Vector2(800, 450), 128],
			[Vector2(1280, 360), 128], [Vector2(1280, 720), 128], [Vector2(1920, 1080), 128], [Vector2(650, 400), 12]]:
		var window: Vector2 = want[0]
		(made[0] as Control).size = window
		for p: Snapshot.PlayerView in latest.players:
			p.total_kills = want[1]
			p.total_deaths = want[1]
		for resting: bool in [false, true]:
			latest.clock.resting = resting
			hud.show_play(play, 0.0, 0.0)
			await wait_process_frames(2)
			if resting:
				assert_true(Rect2(Vector2.ZERO, window).encloses(hud._result._box.get_global_rect()), "%s の結果 %s" % [window, hud._result._box.get_global_rect()])
				continue
			var scores: Rect2 = hud._scores.get_global_rect()
			assert_false(scores.intersects(hud._feed.get_global_rect()), "%s の記録 %s と表 %s" % [window, hud._feed.get_global_rect(), scores])
			var clock: Rect2 = hud._clock.get_global_rect()
			var width: float = hud._clock.get_minimum_size().x
			var ink: Rect2 = Rect2(clock.get_center().x - width / 2.0, clock.position.y, width, clock.size.y)
			for other: Control in [hud._scores, hud._feed, hud._room, hud._seen]:
				assert_false(ink.intersects(other.get_global_rect()), "%s の残り時間 %s と %s" % [window, ink, other.get_global_rect()])
			if window.x >= 800.0 and window.y >= 450.0:
				assert_gte((hud._scores.get_child(0) as Label).get_theme_font_size("font_size"), 12, "%s で読める大きさ" % window)
			if window.y >= 400.0:
				assert_gte(hud._clock.get_theme_font_size("font_size"), 12, "%s で残り時間が読める大きさ" % window)


func test_ラウンドごとに_投票で決まったマップになり_参加者も同じ() -> void:
	var host: HostSession = HostSession.new("親", 2, FakeNetwork.new(_rooms), SeededRandom.new(5))
	var plays: Array[Play] = [_join(host)]
	host.set_round_seconds(1.0)
	plays.append(_join(GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(_rooms))))
	for want: Array in [[1, 1], [2, 2], [3, 3], [4, 4], [5, 5], [6, 6], [7, 1], [8, 2]]:
		_step(plays, 20)
		for play: Play in plays:
			assert_eq([play.buffer.latest().clock.number, play.map, play.alive, play.resting], [want[0], want[1], true, false])
		if want[0] == 2:
			plays.append(_join(GuestSession.new("途中", FakeNetwork.CODE, FakeNetwork.new(_rooms))))
		_step(plays, 6)
		_same_match(plays, "ラウンド %d" % want[0])
		_step(plays, 60 + RESULT_FRAMES - 26 + 20)
		plays[1].vote(Arena.after(want[1]))
		_step(plays, 600 - 20)

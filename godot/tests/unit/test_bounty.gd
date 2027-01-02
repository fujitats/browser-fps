extends GutTest
## 1位の懸賞金。かかる条件、入る点、得点の表の印、部屋の全員に同じものが見えること。

const DT: float = 1.0 / 60.0

var _world: GameWorld
var _me: Fighter
var _foe: Fighter
var _bot: Fighter
var _time: float = 0.0


func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(1))
	_me = _world.add("自分")
	_foe = _world.add("相手")
	_bot = _world.add("ボット", true)


func _kill(by: Fighter, target: Fighter) -> void:
	target.guard_until = 0.0
	_world._damage(by, target, false, Rules.MAX_HP)


func _holder() -> int:
	return Bounty.among(_world.players.values())


func test_2位を1点以上離した1位だけにかかる() -> void:
	assert_eq(_holder(), 0, "開始直後の、入った順だけの1位にはかからない")
	_foe.clone_kills = 9
	assert_eq(_holder(), 0, "0.9 点の差")
	_foe.clone_kills = 10
	assert_eq(_holder(), _foe.id, "ちょうど 1 点の差")
	_bot.clone_kills = 1
	assert_eq(_holder(), 0, "2位が追い上げて 0.9 点の差")
	_foe.clone_kills = 30
	_bot.clone_kills = 30
	assert_eq(_holder(), 0, "同点の1位")
	for p: Fighter in [_me, _foe, _bot]:
		p.clone_kills = 0
		p.deaths = 2
	_bot.deaths = 0
	assert_eq(_holder(), _bot.id, "全員が 0 点以下でも、差だけで決まる")


func test_ほかにだれもいなければ_かからない() -> void:
	assert_eq(Bounty.holder({}), 0)
	assert_eq(Bounty.holder({3: 50}), 0)


func test_懸賞金がかかった本人を倒すと15点_倒した後の差では決めない() -> void:
	_foe.kills = 1
	_kill(_me, _foe)
	assert_eq([_me.round_points(), _me.kills, _me.bounties, _me.total_bounties], [15, 1, 1, 1])
	assert_eq(_foe.round_points(), 5, "倒された人が失う点は、いつもと同じ")


func test_懸賞金がかかっていなければ1点() -> void:
	_kill(_me, _foe)
	assert_eq([_me.round_points(), _me.bounties], [10, 0], "倒して1位になっても、その撃破には付かない")
	_kill(_me, _bot)
	assert_eq([_me.round_points(), _me.bounties], [20, 0], "1位が2位より下を倒しても付かない")


func test_1位の分身を倒しても付かず_分身が1位を倒した分は持ち主に付く() -> void:
	_kill(_foe, _me)
	_world.update(DT)
	var mine: Fighter = _world.clones_of(_me.id)[0]
	_kill(_bot, _foe)
	assert_eq(_bot.bounties, 1)
	_foe.kills = 9
	_world.update(DT)
	assert_eq(_holder(), _foe.id)
	_kill(_me, _world.clones_of(_foe.id)[0])
	assert_eq([_me.clone_kills, _me.bounties], [1, 0])
	_foe.alive = true
	_kill(mine, _foe)
	assert_eq([_me.kills, _me.bounties], [1, 1])


## ショットガンの一射で、懸賞金のかかった1位と、もう1人を同時に倒す。どちらに先に当たったことになるかは、散り方で変わる。
func test_一射で何人倒しても_倒した順で点が変わらない() -> void:
	var firsts: Dictionary[int, int] = {}
	for seed: int in 24:
		_world = GameWorld.new(SeededRandom.new(seed + 1))
		_me = _world.add("自分")
		_foe = _world.add("相手")
		var other: Fighter = _world.add("もう1人")
		_foe.kills = 1
		_foe.total_kills = 1
		other.deaths = 1
		other.total_deaths = 1
		assert_eq(_holder(), _foe.id)
		for row: Array in [[_me, 0.0, 0.0], [_foe, -0.45, -2.0], [other, 0.45, -2.0]]:
			var p: Fighter = row[0]
			p.x = row[1]
			p.y = 30.0 # 壁や箱のない高さ
			p.z = row[2]
			p.guard_until = 0.0
			p.hp = 1 if p != _me else Rules.MAX_HP
		_world.take_events()
		assert_true(_world.fire(_me, 0.0, -0.2, _world.time, false, true))
		var fallen: Array = _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.KILL).map(func(e: GameEvent) -> int: return e.target)
		if fallen.size() < 2: # 片方にしか当たらない散り方
			continue
		firsts[fallen[0]] = firsts.get(fallen[0], 0) + 1
		var view: Snapshot.PlayerView = _world.snapshot().find(_me.id)
		assert_eq([view.round_points(), view.total_points(), view.bounties, view.total_bounties], [25, 25, 1, 1], "先に倒れたのは %d" % fallen[0])
	assert_eq(firsts.size(), 2, "どちらが先に倒れる場合も通る %s" % firsts)


func test_次のラウンドでは_ラウンドの分だけが0に戻る() -> void:
	_foe.kills = 1
	_kill(_me, _foe)
	_world._start_round()
	var view: Snapshot.PlayerView = _world.snapshot().find(_me.id)
	assert_eq([view.bounties, view.round_points(), view.total_points()], [0, 0, 15])
	assert_eq(_holder(), 0)


func _marks(hud: Hud) -> Array:
	return hud.find_children("*", "", true, false).filter(func(node: Node) -> bool: return node is BountyMark)


func test_得点の表の印は_かかっている人だけに付き_文字と重ならない() -> void:
	var window: SubViewport = add_child_autofree(SubViewport.new())
	window.size = Vector2i(1280, 720)
	var hud: Hud = Hud.new()
	window.add_child(hud)
	hud._show_scores(_world.snapshot().players, _me.id)
	assert_eq(_marks(hud).size(), 0, "ラウンドの初め")
	_foe.kills = 99 # 2桁の点でも重ならない
	_foe.deaths = 1
	hud._show_scores(_world.snapshot().players, _me.id)
	await wait_process_frames(2)
	assert_eq(_marks(hud).size(), 1)
	var mark: BountyMark = _marks(hud)[0]
	var cell: Label = mark.get_parent()
	assert_eq(cell.get_index(), 2 * Hud.SCORE_COLUMNS + 1, "1位の、ラウンドのポイント")
	var wide: float = cell.get_theme_font("font").get_string_size(cell.text, HORIZONTAL_ALIGNMENT_LEFT, -1, cell.get_theme_font_size("font_size")).x
	assert_lt(mark.area().end.x, cell.size.x - wide, cell.text)
	_me.kills = 99
	hud._show_scores(_world.snapshot().players, _me.id)
	assert_eq(_marks(hud).size(), 0, "差が縮んだら消える")


func test_回数の欄が_欠けるか壊れた知らせは受け取らない() -> void:
	_me.total_bounties = 2
	var sent: Dictionary = Wire.from_snapshot(_world.snapshot())
	assert_eq([Wire.to_snapshot(sent).find(_me.id).bounties, Wire.to_snapshot(sent).find(_me.id).total_bounties], [0, 2])
	assert_false(sent.players[1].has("bounties"), "倒していない人には付けない")
	for broken: Variant in [-1, 0.5, "1", null]:
		for key: String in ["bounties", "totalBounties"]:
			var bad: Dictionary = sent.duplicate(true)
			bad.players[0][key] = broken
			assert_null(Wire.to_snapshot(bad), "%s が %s" % [key, broken])
	sent.players[0].erase("bounties")
	assert_null(Wire.to_snapshot(sent))


func test_オンラインでも_全員に同じ点と_同じ懸賞金の相手が見える() -> void:
	var rooms: Dictionary = {}
	var host: HostSession = HostSession.new("親", 0, FakeNetwork.new(rooms), SeededRandom.new(5))
	_world = host._world
	var plays: Array[Play] = [_join(host)]
	plays.append(_join(GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(rooms))))
	_step(plays)
	_kill(_world.players[1], _world.players[2])
	_step(plays)
	for play: Play in plays:
		assert_eq(Bounty.shown(play.buffer.latest().players), 1)
	_world.respawn(2, _world.players[2].life)
	_kill(_world.players[2], _world.players[1])
	plays.append(_join(GuestSession.new("途中から", FakeNetwork.CODE, FakeNetwork.new(rooms))))
	_step(plays)
	for play: Play in plays:
		var latest: Snapshot = play.buffer.latest()
		assert_eq([1, 2].map(func(id: int) -> Array: return [latest.find(id).round_points(), latest.find(id).total_points()]), [[5, 5], [10, 10]], "1 - 0.5 と 1.5 - 0.5")
		assert_eq(Bounty.shown(latest.players), 0, "差が 0.5 点に縮んだ")
	for network: FakeNetwork in rooms.values():
		network._links.clear()


func _join(session: Session) -> Play:
	session.open()
	session.wait(DT)
	return Play.new(session)


func _step(plays: Array[Play]) -> void:
	for i: int in 20:
		_time += DT
		for play: Play in plays:
			if play.session.my_id == 0:
				play.session.wait(DT)
			else:
				play.tick(DT, _time)

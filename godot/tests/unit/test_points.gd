extends GutTest
## ポイントの数え方と、ポイントで決まる順位・分身の数。画面の表は test_round.gd で確かめる。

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


func _clone_of(owner: Fighter) -> Fighter:
	_world.update(DT)
	return _world.clones_of(owner.id)[0]


## 全員の [ラウンド, 全体] のポイント。
func _points() -> Array:
	var shown: Snapshot = _world.snapshot()
	return [_me, _foe, _bot].map(func(p: Fighter) -> Array:
		var view: Snapshot.PlayerView = shown.find(p.id)
		return [Points.text(view.round_points()), Points.text(view.total_points())])


func test_本人を倒すと1点増え_倒されると半点減る_ボットも同じ() -> void:
	_kill(_me, _foe)
	assert_eq(_points(), [["1.0", "1.0"], ["-0.5", "-0.5"], ["0.0", "0.0"]])
	_kill(_bot, _foe)
	assert_eq(_points(), [["1.0", "1.0"], ["-1.0", "-1.0"], ["1.0", "1.0"]])


func test_敵の分身を倒すと_ボットも01点増え_持ち主は減らない() -> void:
	_kill(_me, _foe)
	_kill(_me, _clone_of(_foe))
	_kill(_bot, _world.clones_of(_foe.id)[1])
	assert_eq(_points(), [["1.1", "1.1"], ["-0.5", "-0.5"], ["0.1", "0.1"]])
	assert_eq([_me.kills, _bot.kills], [1, 0], "撃破には数えない")


func test_分身が本人を倒した分は_持ち主のポイントになる() -> void:
	_kill(_foe, _me)
	var mine: Fighter = _clone_of(_me)
	_kill(mine, _bot)
	assert_eq(_points()[0], ["0.5", "0.5"])
	_kill(mine, _clone_of(_bot))
	assert_eq(_points()[0], ["0.6", "0.6"], "分身が敵の分身を倒した分も、持ち主に付く")
	_kill(_me, mine)
	assert_eq(_points()[0], ["0.6", "0.6"], "自分の分身を倒しても増えない")


func test_何度足し引きしても_小数の誤差が出ない() -> void:
	assert_eq(Points.of(1, 2, 0, 0), 0, "1 - 0.5 - 0.5 は、ちょうど 0")
	for i: int in 1000:
		assert_eq(Points.of(i, 2 * i + 1, 0, 0), Points.of(0, 1, 0, 0))
		assert_eq(Points.of(0, i, 5 * i, 0), 0, "0.1 を5回足すと、ちょうど 0.5")
	# [撃破, 倒された数, 分身を倒した数]
	assert_eq([[0, 0, 0], [1, 2, 0], [0, 1, 0], [3, 1, 0], [100, 203, 0], [2, 0, 3], [0, 1, 1], [0, 1, 6], [1, 3, 5], [0, 0, 10]].map(func(n: Array) -> String: return Points.text(Points.of(n[0], n[1], n[2], 0))),
		["0.0", "0.0", "-0.5", "2.5", "-1.5", "2.3", "-0.4", "0.1", "0.0", "1.0"])


func test_次のラウンドでは_ラウンドのポイントだけが0に戻る() -> void:
	_world.clock.set_length(1.0)
	_kill(_me, _foe)
	_kill(_me, _clone_of(_foe))
	while not _world.clock.resting: # ボットが動いて増える分は、終わったときの値と比べる
		_world.update(DT)
	var total: Array = _points().map(func(p: Array) -> String: return p[1])
	while _world.clock.number == 1:
		_world.update(DT)
	assert_eq(_points(), total.map(func(text: String) -> Array: return ["0.0", text]))


func _view(id: int, round_score: Array, total: Array) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.kills = round_score[0]
	p.deaths = round_score[1]
	p.total_kills = total[0]
	p.total_deaths = total[1]
	return p


func test_順位はポイントで決まり_同点は撃破の多い順_入った順() -> void:
	# [撃破, 倒された数]
	var players: Array[Snapshot.PlayerView] = [
		_view(1, [5, 10], [0, 1]), # 0 点と -0.5 点。撃破は多くても、倒された分で下がる
		_view(2, [1, 1], [0, 0]), # 0.5 点と 0 点
		_view(3, [2, 3], [1, 1]), # 0.5 点と 0.5 点
		_view(4, [1, 0], [3, 6]), # 1 点と 0 点
		_view(5, [0, 0], [0, 0])] # どちらも 0 点
	var ids: Callable = func(p: Snapshot.PlayerView) -> int: return p.id
	assert_eq(Ranking.by_round(players).map(ids), [4, 3, 2, 1, 5])
	assert_eq(Ranking.by_total(players).map(ids), [3, 4, 2, 5, 1])


func test_01点の差でも順位が変わり_表の順と分身の数の順位が同じになる() -> void:
	_foe.deaths = 1
	_foe.clone_kills = 6 # 0.1 点
	_bot.deaths = 1
	_bot.clone_kills = 7 # 0.2 点
	_me.total_clone_kills = 1
	var ids: Callable = func(p: Snapshot.PlayerView) -> int: return p.id
	var shown: Array[Snapshot.PlayerView] = _world.snapshot().players
	assert_eq(Ranking.by_round(shown).map(ids), [_bot.id, _foe.id, _me.id])
	assert_eq(Ranking.by_total(shown).map(ids), [_me.id, _foe.id, _bot.id])
	assert_eq([_bot, _foe, _me].map(func(p: Fighter) -> int: return Ranking.place_of(p, _world.players.values())), [1, 2, 3])


func test_右上の表と結果に_01点の単位で出る() -> void:
	_me.kills = 2
	_me.clone_kills = 3 # 2.3 点
	_me.total_kills = 12
	_me.total_deaths = 3
	_me.total_clone_kills = 4 # 10.9 点
	_foe.deaths = 1
	_foe.clone_kills = 1 # -0.4 点
	_foe.total_deaths = 1
	_foe.total_clone_kills = 1
	var hud: Hud = add_child_autofree(Hud.new())
	var shown: Snapshot = _world.snapshot()
	hud._show_scores(shown.players, _me.id)
	hud._result.show_result(shown, _me.id)
	var texts: Callable = func(table: GridContainer) -> Array: return table.get_children().map(func(cell: Label) -> String: return (cell as FaceLabel).words() if cell is FaceLabel else cell.text)
	assert_eq(texts.call(hud._scores).slice(10), ["自分", "2.3", "2 / 0", "10.9", "12 / 3", "ボット", "0.0", "0 / 0", "0.0", "0 / 0", "相手", "-0.4", "0 / 1", "-0.4", "0 / 1"])
	assert_eq(texts.call(hud._result._round_table).slice(5), ["1", "自分", "2.3", "2", "0", "2", "ボット", "0.0", "0", "0", "3", "相手", "-0.4", "0", "1"])
	assert_eq(texts.call(hud._result._total_table).slice(5), ["1", "自分", "10.9", "12", "3", "2", "ボット", "0.0", "0", "0", "3", "相手", "-0.4", "0", "1"])


func test_分身を倒した数の欄が_欠けるか壊れた知らせは受け取らない() -> void:
	_me.total_clone_kills = 2
	var sent: Dictionary = Wire.from_snapshot(_world.snapshot())
	assert_eq([Wire.to_snapshot(sent).find(_me.id).clone_kills, Wire.to_snapshot(sent).find(_me.id).total_clone_kills], [0, 2])
	assert_false(sent.players[1].has("cloneKills"), "倒していない人には付けない")
	for broken: Variant in [-1, 0.5, "1", null]:
		for key: String in ["cloneKills", "totalCloneKills"]:
			var bad: Dictionary = sent.duplicate(true)
			bad.players[0][key] = broken
			assert_null(Wire.to_snapshot(bad), "%s が %s" % [key, broken])
	sent.players[0].erase("cloneKills")
	assert_null(Wire.to_snapshot(sent))


## 撃破の多い順とは逆になる3人で、倒された人の分身が、ラウンドのポイントの順位と同じ数だけ出る。全体のポイントは見ない。
func test_分身の数は_ラウンドのポイントの順位と同じ() -> void:
	for row: Array in [[0, 3], [1, 2], [2, 1]]: # [倒される人, 出る数]
		before_each()
		var people: Array[Fighter] = [_me, _foe, _bot]
		_me.kills = 3
		_me.deaths = 7 # -0.5 点
		_foe.kills = 1
		_foe.deaths = 1 # 0.5 点
		_bot.kills = 1 # 1 点
		_me.total_kills = 50
		var fallen: Fighter = people[row[0]]
		assert_eq(Ranking.place_of(fallen, _world.players.values()), row[1])
		_kill(people[(row[0] + 1) % 3], fallen)
		_world.update(DT)
		assert_eq(_world.clones_of(fallen.id).size(), row[1], fallen.name)


func test_オンラインでも_全員に同じポイントと順位が見える() -> void:
	var rooms: Dictionary = {}
	var host: HostSession = HostSession.new("親", 0, FakeNetwork.new(rooms), SeededRandom.new(5))
	_world = host._world
	var plays: Array[Play] = [_join(host)]
	plays.append(_join(GuestSession.new("参加者", FakeNetwork.CODE, FakeNetwork.new(rooms))))
	_step(plays)
	_kill(_world.players[2], _world.players[1])
	var clone: Fighter = _clone_of(_world.players[1])
	_kill(_world.players[2], clone)
	plays.append(_join(GuestSession.new("途中から", FakeNetwork.CODE, FakeNetwork.new(rooms))))
	_step(plays)
	var late: int = plays[2].session.my_id
	for play: Play in plays:
		var latest: Snapshot = play.buffer.latest()
		for order: Array[Snapshot.PlayerView] in [Ranking.by_round(latest.players), Ranking.by_total(latest.players)]:
			assert_eq(order.map(func(p: Snapshot.PlayerView) -> Array: return [p.id, Points.text(p.round_points()), Points.text(p.total_points())]),
				[[2, "1.1", "1.1"], [late, "0.0", "0.0"], [1, "-0.5", "-0.5"]])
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

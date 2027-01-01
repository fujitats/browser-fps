extends GutTest
## 倒された人の分身のボット。オンラインでの見え方は test_online.gd、正解の記録との突き合わせは test_golden.gd にある。

const DT: float = 1.0 / 60.0

var _world: GameWorld
var _me: Fighter
var _foe: Fighter


## 人が2人だけの試合。10m 離れて向かい合う。
func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(5))
	_me = _world.add("自分")
	_foe = _world.add("相手")
	_put(_me, -5.0)
	_put(_foe, 5.0)
	_run(1)


func after_each() -> void:
	Arena.use(Arena.FIRST)


func _put(p: Fighter, x: float, z: float = -18.0) -> void:
	p.x = x
	p.y = 0.0
	p.z = z
	p.yaw = -PI / 2.0 if x < 0.0 else PI / 2.0


func _run(frames: int) -> void:
	for i: int in frames:
		_world.update(DT)


func _kill(by: Fighter, target: Fighter) -> void:
	_world._damage(by, target, false, Rules.MAX_HP)


## 倒されて、分身が出たところまで。出た直後の無敵は残っている。何体か出たときは、1体目を返す。
func _new_clone_of(owner: Fighter, by: Fighter) -> Fighter:
	_kill(by, owner)
	_run(1)
	return _world.clones_of(owner.id)[0]


func _apart(a: Body, b: Body) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## 立っている人や分身どうしの体が重なっているか。
func _overlap(a: Body, b: Body) -> bool:
	return maxf(absf(a.x - b.x), absf(a.z - b.z)) < Rules.RADIUS * 2.0 and absf(a.y - b.y) < Rules.HEIGHT


## 倒されて分身が出て、その無敵が終わったところまで。
func _clone_of(owner: Fighter, by: Fighter) -> Fighter:
	var clone: Fighter = _new_clone_of(owner, by)
	_world.drop_guard(clone.id, clone.life)
	return clone


func _shots(by: Fighter) -> int:
	return _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.SHOT and e.by == by.id).size()


func test_1位の人が倒されると_離れた所に_持ち主と同じ色の分身が1体出る() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	assert_eq(_world.players.size(), 3)
	assert_true(Vector2i(roundi(clone.x), roundi(clone.z)) in Arena.spawns, "出現地点に出る")
	assert_gt(_apart(clone, _me), CloneSpots.AWAY - 0.2)
	assert_eq([clone.name, clone.color, clone.bot, clone.hp, clone.alive], ["自分の分身", _me.color, true, Rules.MAX_HP, true])
	assert_eq(_me.deaths, 1)
	assert_false(_me.alive)
	_run(181)
	assert_true(_me.alive, "本人は今までどおり3秒で復活する")


## 復活した人と並べて、無敵の残りと、弾が当たっても減らないことが同じか。
func test_分身は出た直後_復活した人と同じ無敵() -> void:
	var clone: Fighter = _new_clone_of(_me, _foe)
	_world.respawn(_me.id, _me.life)
	assert_eq(_world.guard_left(clone), Rules.GUARD_TIME)
	assert_eq(_world.guard_left(clone), _world.guard_left(_me))
	for target: Fighter in [clone, _me]:
		_put(clone, 15.0)
		_put(_me, 15.0)
		_put(target, -5.0)
		_world._history.clear() # 置き直す前の位置の記録を使わせない
		_world.take_events()
		_foe.weapon.refill()
		assert_true(_world.fire(_foe, PI / 2.0, 0.0, _world.time, false))
		var events: Array[GameEvent] = _world.take_events()
		assert_almost_eq(events[0].to[0], -5.0, 1.0, "弾は体に届いている")
		assert_eq(events.size(), 1, "当たった知らせは出ない")
		assert_eq(target.hp, Rules.MAX_HP)
	for v: Snapshot.PlayerView in _world.snapshot().players:
		assert_eq(v.guard, 0.0 if v.id == _foe.id else Rules.GUARD_TIME, "画面に渡す残り秒")


func test_分身の無敵は_5秒で終わる() -> void:
	var clone: Fighter = _new_clone_of(_me, _foe)
	_world.remove(_foe.id) # 撃つ相手がいないので、撃って終わることはない
	_run(299)
	_world._damage(_me, clone, false, 25)
	assert_eq(clone.hp, Rules.MAX_HP)
	_run(1)
	_world._damage(_me, clone, false, 25)
	assert_eq(clone.hp, Rules.MAX_HP - 25)


## 無敵の間も相手を狙い、撃つか、まとめ撃ちを構えた時に無敵が終わる。復活したボットと同じ。
func test_分身の無敵は_復活したボットと同じく_攻撃を始めると終わる() -> void:
	for skills: bool in [false, true]:
		for is_clone: bool in [true, false]:
			before_each()
			_world.bots_use_skills = skills
			var bot: Fighter
			if is_clone:
				bot = _new_clone_of(_me, _foe)
			else:
				bot = _world.add("ボット1", true, BotStrength.medium())
				_world.remove(_me.id)
				_kill(_foe, bot)
				_world.respawn(bot.id, bot.life)
			var label: String = "%s、スキル %s" % [bot.name, skills]
			_world.take_events()
			var frames: int = 0
			while bot.guard_until > 0.0 and frames < 299:
				assert_eq(_shots(bot), 0, "無敵のままは撃たない: " + label)
				_put(bot, -5.0) # 動いて物陰に入ると撃てないので、毎回同じ所に置き直す
				_run(1)
				frames += 1
			assert_lt(frames, 299, "5秒より前に終わる: " + label)
			assert_true(_shots(bot) > 0 or bot.brain._aim_left > 0.0, label)
			_kill(_foe, bot)
			assert_false(bot.alive, label)


## ボットの強さの設定は「弱」にしておき、分身だけが「中」になることも見る。
func test_ボットが倒されても_人と同じ分身が出る() -> void:
	_world.bot_level = BotStrength.Level.WEAK
	var bot: Fighter = _world.add("ボット1", true)
	_put(bot, 2.0)
	var clone: Fighter = _new_clone_of(bot, _me)
	assert_eq(_world.clones_of(bot.id).size(), 3, "3位なので3体")
	assert_eq(_world.guard_left(clone), Rules.GUARD_TIME, "出た直後は、人の分身と同じ無敵")
	_world._damage(_me, clone, false, 25)
	assert_gt(_apart(clone, bot), CloneSpots.AWAY - 0.2)
	assert_eq([clone.name, clone.color, clone.bot, clone.hp, clone.alive], ["ボット1の分身", bot.color, true, Rules.MAX_HP, true])
	assert_eq(_world.strength_of(clone), BotStrength.medium())
	assert_eq(_world.strength_of(bot), BotStrength.of(BotStrength.Level.WEAK))
	_run(181)
	assert_true(bot.alive, "本人は今までどおり3秒で復活する")


func test_ボットの分身が倒した分は持ち主のボットの得点で_分身を倒しても得点にならない() -> void:
	var bot: Fighter = _world.add("ボット1", true)
	var clone: Fighter = _clone_of(bot, _me)
	assert_eq(_me.kills, 1)
	_kill(clone, _foe)
	assert_eq([bot.kills, clone.kills, _foe.deaths], [1, 0, 1], "持ち主が倒れている間でも付く")
	_world.drop_guard(clone.id, clone.life)
	_world.take_events()
	var recorder: SoundRecorder = autofree(SoundRecorder.new())
	var ears: Soundscape = Soundscape.new(recorder)
	_kill(_me, clone)
	var events: Array[GameEvent] = _world.take_events()
	for e: GameEvent in events:
		ears.event(e, _me.id)
	assert_eq(recorder.names, "hit cloneKill", "分身を倒した音")
	assert_eq([events[-1].target_name, events[-1].target_clone], ["ボット1の分身", true])
	assert_eq([_me.kills, bot.deaths], [1, 1])


func test_ボットの分身が倒されても_分身の分身は出ない() -> void:
	var bot: Fighter = _world.add("ボット1", true)
	_clone_of(bot, _me)
	for clone: Fighter in _world.clones_of(bot.id):
		_world.drop_guard(clone.id, clone.life)
		_kill(_me, clone)
	_run(1)
	assert_eq(_world.players.values(), [_me, _foe, bot])


## ボットだけで長く戦わせても、1人の分身は、最後に倒されたときの順位の数まで。分身は持ち主や仲間と撃ち合わない。
func test_ボットどうしが戦い続けても_分身はそれぞれ順位の数まで() -> void:
	_world = GameWorld.new(SeededRandom.new(5))
	for i: int in 4:
		_world.add("ボット%d" % i, true)
	var allowed: Dictionary[int, int] = {}
	var most: int = 0
	var clone_kills: int = 0
	for i: int in 60 * 40:
		var before: Dictionary[int, int] = {}
		for p: Fighter in _world.players.values():
			before[p.id] = p.deaths
		_run(1)
		most = maxi(most, _world.players.size())
		for p: Fighter in _world.players.values():
			if p.owner != 0:
				if _world.players[p.owner].owner != 0:
					fail_test("分身の分身がいます")
					return
				continue
			var count: int = _world.clones_of(p.id).size()
			if p.deaths != before[p.id]: # 出た数そのものは、順位ごとのテストで確かめる
				assert_between(count, 1, 4)
				allowed[p.id] = count
			elif count > allowed.get(p.id, 0):
				fail_test("%s の分身が増えています" % p.name)
				return
		for e: GameEvent in _world.take_events():
			if e.kind == GameEvent.Kind.KILL:
				clone_kills += int(e.target_clone)
				if e.by_name.ends_with("の分身"):
					assert_ne(e.by_name.trim_suffix("の分身"), e.target_name.trim_suffix("の分身"), "持ち主も仲間も倒さない")
	assert_between(most, 6, 20)
	assert_gt(clone_kills, 0, "分身が倒されて入れ替わるところも通る")


func test_分身は倒されると消え_復活しない() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	_kill(_foe, clone)
	_run(1)
	assert_eq(_world.players.size(), 2)
	_run(400)
	assert_eq(_world.players.size(), 2)


func test_分身が倒した分は持ち主の得点で_分身を倒しても得点にならない() -> void:
	var mine: Fighter = _clone_of(_me, _foe)
	assert_eq([_me.kills, _foe.kills], [0, 1])
	_kill(mine, _foe)
	assert_eq([_me.kills, _foe.kills, _foe.deaths, mine.kills], [1, 1, 1, 0], "本人が倒れている間でも付く")
	_run(1)
	var theirs: Fighter = _world.clones_of(_foe.id)[0]
	_kill(mine, theirs)
	assert_eq([_me.kills, _foe.deaths], [1, 1], "分身どうし")
	_kill(_foe, mine)
	assert_eq([_foe.kills, _me.deaths], [1, 1], "人が分身を倒しても、どちらの数も変わらない")


func test_分身は_持ち主を狙わず_弾も当てない() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	_world.remove(_foe.id)
	_world.respawn(_me.id, _me.life)
	_world.take_events()
	for i: int in 600:
		_put(clone, -5.0)
		_put(_me, 5.0)
		_run(1)
	assert_eq(_shots(clone), 0, "目の前に10秒いても撃たない")
	_foe = _world.add("相手2")
	_put(_foe, 8.0)
	_put(_me, 0.0) # 間に立つ
	clone.weapon.refill()
	assert_true(_world.fire(clone, -PI / 2.0, 0.0, _world.time, false))
	assert_eq(_me.hp, Rules.MAX_HP)
	assert_lt(_foe.hp, Rules.MAX_HP, "持ち主をすり抜けて、奥の相手に当たる")


func test_分身は_ほかの人とその分身を撃つ() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	_put(clone, -5.0)
	_world.take_events()
	_run(600)
	assert_gt(_shots(clone), 0)


## 満員の7人の試合で、得点の表(ラウンドの順位)のとおりの数が出る。試合全体の合計は、順位が逆になるようにしておく。4位から下は、何位でも4体。撃破の数、倒された数、入った順の順に比べる。
func test_倒されたときの順位と同じ数の分身が_4体まで出る() -> void:
	# [撃破, 倒された数]。入った順に並べる。3位と4位は倒された数で、5位と6位は入った順で決まる
	var scores: Array[Vector2i] = [Vector2i(2, 3), Vector2i(9, 0), Vector2i(4, 1), Vector2i(2, 3), Vector2i(4, 0), Vector2i(7, 5), Vector2i(0, 0)]
	var places: Array[int] = [5, 1, 4, 6, 3, 2, 7]
	var counts: Array[int] = [4, 1, 4, 4, 3, 2, 4]
	for i: int in scores.size():
		_world = GameWorld.new(SeededRandom.new(i))
		for n: int in scores.size():
			var p: Fighter = _world.add("人%d" % n, n % 2 == 1) # 人とボットを混ぜる
			p.kills = scores[n].x
			p.deaths = scores[n].y
			p.total_kills = 100 - p.kills
			p.total_deaths = 100 - p.deaths
		var fallen: Fighter = _world.players.values()[i]
		var shown: Hud = add_child_autofree(Hud.new())
		shown._show_scores(_world.snapshot().players, fallen.id)
		assert_eq((shown._scores.get_child(places[i] * 3) as Label).text, fallen.name, "画面の表でも %d 番目" % places[i])
		_kill(_world.players.values()[(i + 1) % scores.size()], fallen)
		_run(1)
		assert_eq(_world.clones_of(fallen.id).size(), counts[i], "%s は %d 位" % [fallen.name, places[i]])
		assert_eq(_world.players.size(), scores.size() + counts[i], "ほかの人の分身は出ない")


## 倒した人がこの1点で追い越しても、追い越される前の順位で数える。倒された数が増えて下がる分も入れない。
func test_この倒された分が入る前の順位で数える() -> void:
	_kill(_foe, _me)
	_run(1)
	assert_eq([_foe.kills, _me.deaths], [1, 1], "倒された後の表では2位")
	assert_eq(_world.clones_of(_me.id).size(), 1, "倒されたときは1位")


## 前のラウンドで何人倒していても、次のラウンドの順位は0から数え直す。
func test_ラウンドが替わると_新しいラウンドの順位で数える() -> void:
	var third: Fighter = _world.add("3人目")
	for row: Array in [[_foe, 2], [third, 1]]: # [前のラウンドで倒した人, 倒した数]
		for i: int in row[1]:
			_me.guard_until = 0.0
			_kill(row[0], _me)
			_world.respawn(_me.id, _me.life)
	_world.clock.set_length(DT)
	while _world.clock.number == 1:
		_run(1)
	assert_eq([_me.kills, _foe.kills, third.kills, _foe.total_kills, third.total_kills], [0, 0, 0, 2, 1])
	_world.clock.set_length(300.0)
	for p: Fighter in [_me, _foe, third]:
		p.guard_until = 0.0
	_kill(_me, third) # 自分が1位。相手は全体では1位でも、このラウンドでは2位
	_kill(_me, _foe)
	_run(1)
	assert_eq([_world.clones_of(third.id).size(), _world.clones_of(_foe.id).size()], [3, 2])


## 前の分身が残っているときに倒されると、前の分身は消え、新しい分身だけがそのときの順位の数になる。
func test_前の分身が残っていれば_新しい分身と入れ替わる() -> void:
	for row: Array in [[0, 2], [0, 2], [9, 1], [1, 2]]: # [倒される前の撃破の数, 出る数]。増えるときも減るときも
		_me.kills = 5
		_foe.kills = row[0]
		_world.respawn(_foe.id, _foe.life)
		_foe.guard_until = 0.0
		var old: Array[Fighter] = _world.clones_of(_foe.id)
		var others: Array[Fighter] = _world.clones_of(_me.id)
		var kills: int = _me.kills
		_kill(_me, _foe)
		_run(1)
		assert_eq(_world.clones_of(_foe.id).size(), row[1])
		for clone: Fighter in old:
			assert_false(_world.players.has(clone.id), "前の分身は残らない")
		assert_eq(_world.clones_of(_me.id), others, "ほかの人の分身は消さない")
		assert_eq(_me.kills, kills + 1, "入れ替わりで消えた分身は、だれの得点にもならない")


## 満員の部屋で、全員が最下位で続けて倒されても、分身は1人4体、全部で28体まで。前の4体が残っていても増えない。
func test_満員で全員が最下位で倒されても_分身は1人4体まで() -> void:
	_world = GameWorld.new(SeededRandom.new(4))
	var people: Array[Fighter] = []
	for i: int in Rules.MAX_HUMANS + Rules.ROOM_BOTS:
		people.append(_world.add("人%d" % i, i >= Rules.MAX_HUMANS))
	for turn: int in 2:
		for fallen: Fighter in people:
			for p: Fighter in people:
				p.kills = 0 if p == fallen else 5
			var old: Array[Fighter] = _world.clones_of(fallen.id)
			assert_eq(old.size(), 4 * turn)
			assert_eq(Ranking.place_of(fallen, _world.players.values()), 7)
			_world.respawn(fallen.id, fallen.life)
			fallen.guard_until = 0.0
			_kill(people[1] if fallen == people[0] else people[0], fallen)
			_world._settle_clones()
			assert_eq(_world.clones_of(fallen.id).size(), 4)
			assert_false(old.any(func(p: Fighter) -> bool: return _world.players.has(p.id)), "前の分身は残らない")
	assert_eq(_world.players.size(), 7 + 28)


## どのマップでも、1人に出る数までは、1体ずつ別の出現地点に出る。それより多い数でも、倒された所から離れ、壁にも、互いにも、立っている人にも重ならない。
## 倒す場所は、マップの端から端までを等間隔に試す。
func test_分身は_どのマップでも_倒された所から離れた別々の所に_重ならずに出る() -> void:
	var random: SeededRandom = SeededRandom.new(8)
	for number: int in range(Arena.FIRST, Arena.FIRST + Arena.COUNT):
		assert_true(_world.change_map(number))
		var closest: float = INF
		for row: Array in [[Clone.LIMIT, 3], [Arena.spawns.size() * 2, 10]]: # [分身の数, 倒す場所の間隔]
			for x: float in range(-30, 31, row[1]):
				for z: float in range(-30, 31, row[1]):
					var gap: float = _gap_of_spots(x, z, row[0], random)
					if gap < 0.0:
						return
					if row[0] <= Clone.LIMIT:
						closest = minf(closest, gap)
		assert_gt(closest, 8.0, "いちばん近い2体でも離れている")
		gut.p("マップ%d: いちばん近い2体の間は %.1f m" % [number, closest])


## (x, z) で倒された人の分身を count 体出し、いちばん近い2体の間を返す。決まりに合わなければ失敗にして負の数を返す。
func _gap_of_spots(x: float, z: float, count: int, random: SeededRandom) -> float:
	var label: String = "マップ%d の (%s, %s) で倒されたとき、" % [Arena.number, x, z]
	var fallen: Pose = Pose.new()
	fallen.x = x
	fallen.z = z
	var spots: Array[Body] = CloneSpots.find(fallen, count, [_me, _foe], random)
	if spots.size() != count:
		fail_test(label + "%d 体のはずが %d 体" % [count, spots.size()])
		return -1.0
	var closest: float = INF
	var used: Dictionary[Vector2i, bool] = {}
	for i: int in count:
		var spot: Body = spots[i]
		used[_nearest_spawn(spot)] = true
		var bad: bool = Vector2(spot.x - x, spot.z - z).length() < CloneSpots.AWAY or not BodyPhysics.fits(spot.x, spot.y, spot.z, 0.0) \
				or not spot.stands_on_ground() or _overlap(spot, _me) or _overlap(spot, _foe)
		for other: Body in spots.slice(0, i):
			bad = bad or _overlap(spot, other)
			closest = minf(closest, _apart(spot, other))
		if bad:
			fail_test(label + "%d 体目 (%s, %s, %s)" % [i + 1, spot.x, spot.y, spot.z])
			return -1.0
	if count <= Clone.LIMIT and used.size() != count:
		fail_test(label + "%d 体が %d か所に出ました" % [count, used.size()])
		return -1.0
	return closest


## 満員の部屋でマップを替えながら、全員を最下位で倒す。替えた後の分身は、替えた先のマップの出現地点に出る。
func test_マップを替えても_替えた先の出現地点に_離れて出る() -> void:
	_world = GameWorld.new(SeededRandom.new(4))
	var people: Array[Fighter] = []
	for i: int in Rules.MAX_HUMANS + Rules.ROOM_BOTS:
		people.append(_world.add("人%d" % i, i >= Rules.MAX_HUMANS))
	for number: int in [2, 3, 4, 5, 6, 1]:
		_kill(people[0], people[1]) # 分身が出る前に替えたら、その分は出ない
		assert_true(_world.change_map(number))
		_world._settle_clones()
		assert_eq(_world.players.size(), people.size(), "前のマップの分身は残らない")
		for fallen: Fighter in people:
			for p: Fighter in people:
				p.kills = 0 if p == fallen else 5
			fallen.guard_until = 0.0
			_kill(people[1] if fallen == people[0] else people[0], fallen)
			_world._settle_clones()
			var used: Dictionary[Vector2i, bool] = {}
			for clone: Fighter in _world.clones_of(fallen.id):
				var spawn: Vector2i = _nearest_spawn(clone)
				used[spawn] = true
				assert_gt(_apart(clone, fallen), CloneSpots.AWAY - 0.01)
				assert_lt(Vector2(clone.x - spawn.x, clone.z - spawn.y).length(), 4.0, "マップ%d の出現地点に出る" % number)
			assert_eq(used.size(), Clone.LIMIT, "マップ%d で、別々の地点に4体" % number)


## 満員の部屋で、分身が残ったまま続けて倒されても、出てきた分身は、生きている人にも、ほかの分身にも重ならない。
## マップ3には、周りへ少ししか歩けない出現地点がある。そこが埋まっていたら、別の地点に出す。
func test_混み合っていても_生きている人にもほかの分身にも重ならずに出る() -> void:
	for number: int in range(Arena.FIRST, Arena.FIRST + Arena.COUNT):
		for i: int in 12:
			for together: bool in [false, true]:
				_fill_room(number, i, together)


## 全員を最下位で2回ずつ倒す。together なら、全員の分身が同じ更新で出る。
func _fill_room(number: int, chance: int, together: bool) -> void:
	_world = GameWorld.new(SeededRandom.new(chance))
	_world.change_map(number)
	var people: Array[Fighter] = []
	for i: int in Rules.MAX_HUMANS + Rules.ROOM_BOTS:
		people.append(_world.add("人%d" % i, i >= Rules.MAX_HUMANS))
	for turn: int in 2:
		for fallen: Fighter in people:
			for p: Fighter in people:
				p.kills = 0 if p == fallen else 5
			fallen.guard_until = 0.0
			_kill(people[1] if fallen == people[0] else people[0], fallen)
			if not together:
				_settle_apart([fallen], number)
				if turn == 0: # 1回目は倒れたままにせず、立っている人も混ぜる
					_world.respawn(fallen.id, fallen.life)
		if together:
			_settle_apart(people, number)
			for p: Fighter in people:
				_world.respawn(p.id, p.life)


## 分身を出し、出てきた分身が、4体ずつ、倒された所から離れ、だれとも重なっていないことを確かめる。
func _settle_apart(owners: Array[Fighter], number: int) -> void:
	_world._settle_clones()
	for owner: Fighter in owners:
		var clones: Array[Fighter] = _world.clones_of(owner.id)
		assert_eq(clones.size(), Clone.LIMIT)
		for clone: Fighter in clones:
			assert_gte(_apart(clone, owner), CloneSpots.AWAY)
			for p: Fighter in _world.players.values():
				if p != clone and p.alive and _overlap(clone, p):
					fail_test("マップ%d で、%s が %s に重なりました (%s, %s)" % [number, clone.name, p.name, clone.x, clone.z])


func _nearest_spawn(spot: Body) -> Vector2i:
	var best: Vector2i = Arena.spawns[0]
	for at: Vector2i in Arena.spawns:
		if Vector2(at.x - spot.x, at.y - spot.z).length() < Vector2(best.x - spot.x, best.y - spot.z).length():
			best = at
	return best


## 倒した人からも離れる。本人の復活と同じく、ほかの人から遠い地点を選ぶため。
func test_分身は_本人の復活と同じくらい離れた所に出る() -> void:
	var nearest: Array[float] = [INF, INF]
	for i: int in 100:
		_world.random = SeededRandom.new(i)
		_world.respawn(_me.id, _me.life)
		_me.guard_until = 0.0
		_put(_me, -5.0)
		_put(_foe, 5.0)
		_foe.guard_until = INF
		_kill(_foe, _me)
		_world._settle_clones()
		var fallen: Body = Body.new()
		fallen.x = _me.x
		fallen.z = _me.z
		nearest[0] = minf(nearest[0], minf(_apart(_world.clones_of(_me.id)[0], fallen), _apart(_world.clones_of(_me.id)[0], _foe)))
		_world.remove(_world.clones_of(_me.id)[0].id)
		_world.respawn(_me.id, _me.life)
		nearest[1] = minf(nearest[1], minf(_apart(_me, fallen), _apart(_me, _foe)))
	assert_gt(nearest[0], CloneSpots.AWAY)
	assert_gte(nearest[0], nearest[1], "本人の復活より近くには出ない")


## 並んで出た分身どうしは味方なので、狙わず、弾もすり抜ける。
func test_同じ持ち主の分身どうしは_撃ち合わない() -> void:
	_clone_of(_foe, _me)
	var pair: Array[Fighter] = _world.clones_of(_foe.id)
	assert_eq(pair.size(), 2)
	_world.remove(_me.id)
	_world.take_events()
	for i: int in 300:
		_foe.respawn_at = INF
		_put(pair[0], -5.0)
		_put(pair[1], 5.0)
		_run(1)
	assert_eq(_shots(pair[0]), 0, "目の前にいても撃たない")
	var enemy: Fighter = _world.add("敵")
	_put(enemy, 8.0)
	_world.drop_guard(pair[1].id, pair[1].life)
	assert_true(_world.fire(pair[0], -PI / 2.0, 0.0, _world.time, false))
	assert_eq(pair[1].hp, Rules.MAX_HP)
	assert_lt(enemy.hp, Rules.MAX_HP, "間の分身をすり抜けて、奥の敵に当たる")


func test_持ち主が抜けると分身も消え_倒された直後に抜けても出ない() -> void:
	_clone_of(_me, _foe)
	_world.remove(_me.id)
	assert_eq(_world.players.keys(), [_foe.id])
	_me = _world.add("自分")
	_kill(_foe, _me)
	_world.remove(_me.id)
	_run(2)
	assert_eq(_world.players.keys(), [_foe.id])


## 立てない高さの通路や空中で倒されても、分身は床に立って出る。低い通路に入っても、抜けて立つ。
func test_低い通路と空中で倒されても_床に立って出る() -> void:
	var low: Vector2 = _low_spot()
	_put(_me, low.x, low.y)
	_me.crouch = 1.0
	var clone: Fighter = _clone_of(_me, _foe)
	assert_eq([clone.crouch, clone.y, clone.on_ground], [0.0, 0.0, true])
	_put(clone, low.x, low.y)
	clone.crouch = 1.0
	for i: int in 900:
		_foe.guard_until = INF # 相手が倒れて試合が変わらないようにする
		_run(1)
		if clone.crouch == 0.0:
			break
		assert_eq(clone.y, 0.0)
	assert_eq(clone.crouch, 0.0, "15秒以内に通路を抜けて立つ")
	before_each()
	_me.y = 3.0
	clone = _clone_of(_me, _foe)
	assert_eq([clone.y, clone.on_ground], [0.0, true])


## 低い通路に入った分身がダッシュしても、その場で止まり続けない。滑っている間は、立てる所でも低い姿勢のまま。
func test_低い通路でダッシュしても抜けて立ち_スライディングは途中で止まらない() -> void:
	var low: Vector2 = _low_spot()
	var clone: Fighter = _clone_of(_me, _foe)
	_put(clone, low.x, low.y)
	clone.crouch = 1.0
	clone.strength = BotStrength.new(0.07, 0.5, 0.0, 0.0, 0.0, 1000.0, 0.0, 0.0) # いつでもダッシュしようとする
	clone.brain._moves.dash(1.0)
	for i: int in 900:
		_foe.guard_until = INF
		_run(1)
		if clone.crouch == 0.0:
			break
	assert_eq(clone.crouch, 0.0, "15秒以内に通路を抜けて立つ")
	before_each()
	clone = _clone_of(_me, _foe)
	_put(clone, -5.0)
	_world.remove(_foe.id)
	_world.bots_use_skills = false # ここで始めたスライディングだけを見る
	clone.brain._moves.slide(1.0, 0.0)
	var longest: int = 0
	var low_frames: int = 0
	for i: int in 60:
		_run(1)
		low_frames = low_frames + 1 if clone.crouch > 0.5 else 0
		longest = maxi(longest, low_frames)
	assert_gt(longest, 15, "滑っている間は低い姿勢のまま")


func _low_spot() -> Vector2:
	for i: int in range(-42, 43):
		for j: int in range(-42, 43):
			var at: Vector2 = Vector2(i, j) / 2.0
			if BodyPhysics.fits(at.x, 0.0, at.y, 1.0) and not BodyPhysics.fits(at.x, 0.0, at.y, 0.0):
				return at
	fail_test("低い通路が見つかりません")
	return Vector2.ZERO


func test_サーチは自分の分身を見せない() -> void:
	var mine: Fighter = _clone_of(_me, _foe)
	_world.respawn(_me.id, _me.life)
	for pair: Array in [[_me, [_foe.id]], [_foe, [_me.id, mine.id]]]:
		_world.take_events()
		_world.scan_from(pair[0].id, Pose.of(pair[0], 0.0, 0.0, pair[0].life))
		assert_eq(_world.take_events()[0].marks.map(func(m: GameEvent.Mark) -> int: return m.id), pair[1])


func test_分身の強さは中で_ふつうのボットの強さに左右されない() -> void:
	var tracks: Array[PackedFloat64Array] = []
	var used: Dictionary[String, bool] = {}
	for level: BotStrength.Level in [BotStrength.Level.WEAK, BotStrength.Level.NORMAL, BotStrength.Level.STRONG]:
		before_each()
		_world.bot_level = level
		assert_eq(_world.strength_of(_world.add("ボット1", true)), BotStrength.of(level), "ふつうのボットは設定に従う")
		_world.remove(3)
		var clone: Fighter = _clone_of(_me, _foe)
		assert_eq(_world.strength_of(clone), BotStrength.medium())
		var track: PackedFloat64Array = []
		for i: int in 1800:
			_foe.hp = Rules.MAX_HP
			_run(1)
			track.append_array([clone.x, clone.y, clone.z, clone.yaw, clone.weapon.ammo])
			for skill: String in ["dashing", "sliding"]:
				if clone.brain._moves.get(skill):
					used[skill] = true
			if clone.brain._moves._body.blink_wait > 0.0:
				used["blink"] = true
		tracks.append(track)
	assert_eq(tracks[0], tracks[1], "弱にしても、撃ち方もスキルの使い方も変わらない")
	assert_eq(tracks[2], tracks[1], "強にしても、撃ち方もスキルの使い方も変わらない")
	assert_gt(used.size(), 0, "スキルを使っている")


## ほかの人の画面で、分身の体は本人と同じ。違うのは輪郭の線の色だけ(test_outline.gd)。人の分身も、ボットの分身も。
func test_分身の体の見た目は_持ち主と同じ() -> void:
	for original: Fighter in [_me, _world.add("ボット1", true)]:
		var id: int = _clone_of(original, _foe).id
		var arena: ArenaView = ArenaView.new()
		add_child_autofree(arena)
		var players: Array[Snapshot.PlayerView] = _world.snapshot().players
		for p: Snapshot.PlayerView in players:
			p.alive = true # 倒れた本人も並べて見る
		arena.show_players(players, _foe.id)
		var owner: Avatar = arena._avatars[original.id]
		var clone: Avatar = arena._avatars[id]
		assert_true(clone.visible)
		assert_eq(clone.find_children("*", "", true, false).map(_shape), owner.find_children("*", "", true, false).map(_shape), "形と、付いている物")
		for i: int in owner._materials.size():
			var a: StandardMaterial3D = owner._materials[i]
			var b: StandardMaterial3D = clone._materials[i]
			assert_eq([b.albedo_color, b.transparency, b.emission_enabled], [a.albedo_color, a.transparency, a.emission_enabled])


func _shape(part: Node) -> Array:
	if not part is MeshInstance3D:
		return [part.get_class()]
	var drawn: MeshInstance3D = part as MeshInstance3D
	return [part.get_class(), drawn.transform, drawn.get_aabb(), drawn.visible, drawn.material_override is ShaderMaterial]


## 戦っている間は輪郭の線の色でしか分からないので、倒したときと倒されたときの表示で分かるようにする。本人のときは「の分身」を付けない。
func test_倒したときと倒されたときの表示で_分身だと分かる() -> void:
	var main: Main = _open_main()
	_foe.bot = false
	var clone: Fighter = _clone_of(_foe, _me)
	for row: Array in [[_foe, "相手"], [clone, "相手の分身"]]:
		main.hud.reset()
		_kill(_me, row[0])
		main.play.tick(DT, Main._now())
		assert_eq((main.hud._kills.get_child(-1) as Label).text, "%s を撃破" % row[1])
		_world.respawn(_foe.id, _foe.life)
		_foe.guard_until = 0.0
	clone = _clone_of(_foe, _me)
	for row: Array in [[_foe, "相手"], [clone, "相手の分身"]]:
		_world.respawn(_foe.id, _foe.life)
		_kill(row[0], _me)
		for i: int in 5:
			main.play.tick(DT, Main._now())
		main._process(DT)
		assert_true(main.hud._dead.visible)
		assert_string_starts_with(main.hud._dead.text, "%s に倒されました\n" % row[1])
		assert_eq(main.play.kill_log.texts()[-1], "%s が 自分 を倒しました" % row[1])
		_world.respawn(_me.id, _me.life)
		_me.guard_until = 0.0
		for i: int in 5:
			main.play.tick(DT, Main._now())
		main._process(DT)
	main.leave()


func test_倒れている間だけ_視点に重なる自分の分身を描かない() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	var arena: ArenaView = ArenaView.new()
	add_child_autofree(arena)
	arena._camera.position = Vector3(_me.x, 0.4, _me.z)
	for row: Array in [[_me.id, 0.0, 0.0, false], [_me.id, 1.4, 0.0, false], [_me.id, 1.6, 0.0, true], [_foe.id, 0.0, 0.0, true], [_me.id, 0.0, 3.3, true], [_me.id, 0.0, -3.3, true]]:
		clone.x = _me.x + row[1]
		clone.z = _me.z
		clone.y = row[2] # 上の階と下の階なら見える
		arena.show_players(_world.snapshot().players, row[0], true)
		if row[0] == _me.id:
			assert_eq(arena._own_clones[clone.id].visible, row[3], "緑の影も一緒に隠す")
		assert_eq(arena._avatars[clone.id].visible, row[3], "%s の画面で横 %s m、高さ %s m" % [row[0], row[1], row[2]])
		arena.show_players(_world.snapshot().players, row[0], false)
		assert_true(arena._avatars[clone.id].visible, "生きている間は隠さない")
	arena.clear()


func test_緑の影は_自分の分身だけに付き_動きと姿勢に付いていく() -> void:
	var mine: Fighter = _clone_of(_me, _foe)
	var theirs: Fighter = _clone_of(_foe, _me)
	var bot: Fighter = _world.add("ボット1", true)
	var bots: Fighter = _clone_of(bot, _me)
	var arena: ArenaView = ArenaView.new()
	add_child_autofree(arena)
	mine.x = 3.0
	mine.crouch = 1.0
	for row: Array in [[_me.id, mine], [_foe.id, theirs]]:
		arena.show_players(_world.snapshot().players, row[0])
		assert_eq(arena._own_clones.keys(), [row[1].id], "%s の画面" % row[0])
		assert_true(arena._avatars[bots.id].visible, "ボットの分身は、体だけが普通に見える")
		var ghost: Ghost = arena._own_clones[row[1].id]
		assert_true(ghost.visible, "サーチを使わなくても出る")
		assert_eq(ghost.position, arena._avatars[row[1].id].position)
		assert_almost_eq(ghost._head.position.y + ghost._head.scale.y / 2.0, Body.top_of(row[1].crouch) + 0.1, 0.001, "しゃがむと下がる")
		arena.clear()
		assert_eq(arena._own_clones.size(), 0, "試合を抜けると消える")
	arena.show_players(_world.snapshot().players, _me.id)
	_kill(_foe, mine)
	arena.show_players(_world.snapshot().players, _me.id)
	assert_false(arena._own_clones[mine.id].visible, "倒された瞬間に消える")
	_run(1)
	arena.show_players(_world.snapshot().players, _me.id)
	assert_eq(arena._own_clones.size(), 0)
	arena.clear()


func test_緑の影は_サーチの赤い影と同じ作りで_重なれば上に出る() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	var arena: ArenaView = ArenaView.new()
	add_child_autofree(arena)
	var mark: GameEvent.Mark = GameEvent.Mark.new()
	mark.id = _foe.id
	mark.x = clone.x
	mark.y = clone.y
	mark.z = clone.z
	arena.show_players(_world.snapshot().players, _me.id)
	arena.show_marks([mark] as Array[GameEvent.Mark], 1.0)
	var red: Array[Node] = arena._ghosts.get_child(0).find_children("*", "MeshInstance3D", true, false)
	var green: Array[Node] = arena._own_clones[clone.id].find_children("*", "MeshInstance3D", true, false)
	assert_eq([red.size(), green.size()], [4, 4], "体と頭の、塗りと輪郭")
	for i: int in red.size():
		assert_eq(green[i].global_transform, red[i].global_transform, "同じ大きさ")
		var under: StandardMaterial3D = red[i].material_override
		var over: StandardMaterial3D = green[i].material_override
		assert_eq([over.no_depth_test, over.disable_fog, over.albedo_color.a], [true, true, under.albedo_color.a])
		assert_eq([under.no_depth_test, under.disable_fog], [true, true])
		assert_eq(over.albedo_color.to_html(false), "2eff5b")
		assert_eq(under.albedo_color.to_html(false), "ff4d2e")
		assert_gt(over.render_priority, under.render_priority)
	arena.clear()


## 人が2人の試合を、本物の画面で始める。時間はテストが進める。
func _open_main() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false)
	main._joining = SoloSession.new("自分", 0, SeededRandom.new(1))
	main._joining.entered.connect(main._on_entered)
	main._joining.open()
	main.hud.hide() # 画面の大きさがない環境では描けない
	_world = main.play.session._world
	_me = _world.players[1]
	_foe = _world.add("相手")
	return main


## 復活した持ち主の正面に自分の分身、その奥に相手。弾が当たるものは、画面に映っている。
func test_復活後に近くにいる自分の分身は_見えていて_弾も当たる() -> void:
	var main: Main = _open_main()
	var step: Callable = func(dt: float) -> void: # 分身は考えて動くので、毎回同じ所に置き直す
		_put(_foe, 5.0)
		for clone: Fighter in _world.clones_of(_me.id):
			_put(clone, -4.0)
		main.play.tick(dt, Main._now())
	step.call(DT)
	_kill(_foe, _me)
	step.call(DT)
	var clone: Fighter = _world.clones_of(_me.id)[0]
	_world.drop_guard(clone.id, clone.life)
	main.play.respawn()
	for i: int in 30: # 復活は状態が届いたときに決まる。その後で立つ場所を決める
		if not main.play.alive:
			step.call(DT)
	main.play.body = PlayerBody.at(-5.0, 0.0, -18.0)
	main.play.yaw = -PI / 2.0
	main.play.pitch = 0.0
	var last: float = Main._now()
	var until: float = last + 0.6
	var frames: int = 0
	while last < until or frames < 30: # 画面の時計は本物なので、試合も同じ速さで進める。重い PC で1コマが長くても、今の所にいる記録がたまるまで待つ
		frames += 1
		await wait_process_frames(1)
		var now: float = Main._now()
		step.call(now - last)
		main._process(now - last)
		last = now
	main._process(DT)
	main._process(DT) # 視点の位置が決まった後の表示
	assert_true(main.play.alive)
	var shown: Avatar = main.arena._avatars[clone.id]
	assert_true(shown.visible)
	assert_almost_eq(shown.position.x, -4.0, 0.2, "1m 先に映っている")
	clone.hp = Rules.MAX_HP
	_foe.hp = Rules.MAX_HP # ここまでに分身が撃った分を戻す
	main.play.controls.scoping = true
	main.play.controls.firing = true
	step.call(DT)
	assert_false(clone.alive, "見えている分身に当たる")
	assert_eq(_foe.hp, Rules.MAX_HP)
	main.leave()


func test_持ち主の目が分身の体の中にあれば_弾は奥に届く() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	_world.respawn(_me.id, _me.life)
	_put(_foe, 5.0)
	for row: Array in [[_me, -5.0, true], [_me, -4.0, false], [_foe, -5.0, false]]: # 他人の分身とは重なっていても当たる
		var shooter: Fighter = row[0]
		var behind: Fighter = _world.add("奥")
		_put(behind, 0.0)
		_put(shooter, -5.0)
		_put(clone, row[1])
		if shooter == _foe:
			_put(_me, 15.0)
		else:
			_put(_foe, 15.0)
		clone.hp = Rules.MAX_HP
		_world.time += 1.0 # 前の位置の記録を使わせない
		_world._history.clear()
		shooter.weapon.refill()
		assert_true(_world.fire(shooter, -PI / 2.0, 0.0, _world.time, false))
		assert_eq([clone.hp == Rules.MAX_HP, behind.hp < Rules.MAX_HP], [row[2], row[2]], "%s から %s" % [shooter.name, row[1]])
		_world.remove(behind.id)


## 射線の外で倒れた人の分身が、射線の上に出る。画面の時刻が分身の出る前なら奥の人に、後なら分身に当たる。
## 画面が、位置を戻せる長さ(MAX_REWIND)より遅れている人でも同じ。
func test_分身が出る前の画面を見て撃った弾は_分身に当たらない() -> void:
	for row: Array in [[false, 0.0], [true, 0.0], [false, 0.6], [true, 0.6]]:
		var after: bool = row[0]
		before_each()
		var third: Fighter = _world.add("第三者")
		_put(third, 0.0, -12.0)
		_run(10)
		var before: float = _world.time
		_kill(_foe, third)
		_run(1)
		var clone: Fighter = _world.clones_of(third.id)[0]
		for other: Fighter in _world.clones_of(third.id).slice(1):
			_world.players.erase(other.id)
		_put(clone, 0.0)
		_world._history.clear() # 置き直す前の位置の記録を使わせない
		assert_eq(clone.born_at, _world.time)
		_world.drop_guard(clone.id, clone.life)
		var seen: float = clone.born_at if after else before
		_run(5)
		_world.time += row[1]
		assert_true(_world.fire(_me, -PI / 2.0, 0.0, seen, false))
		assert_eq([clone.hp < Rules.MAX_HP, _foe.hp < Rules.MAX_HP], [after, not after], "遅れ %s 秒" % row[1])


## 画面に映り始める時刻と、弾が当たり始める時刻がそろう。
func test_分身は_出た時刻になってから画面に映る() -> void:
	var buffer: SnapshotBuffer = SnapshotBuffer.new()
	buffer.push(_world.snapshot(), _world.time)
	_run(3)
	var clone: Fighter = _clone_of(_me, _foe)
	buffer.push(_world.snapshot(), _world.time)
	for row: Array in [[-0.01, 2], [0.0001, 3]]:
		var shown: Array[Snapshot.PlayerView] = buffer.sample(clone.born_at + SnapshotBuffer.INTERP_DELAY + row[0])
		assert_eq(shown.size(), row[1], "出た時刻から %s 秒" % row[0])


func test_分身を倒した音は_ほかの音と違う() -> void:
	var recorder: SoundRecorder = autofree(SoundRecorder.new())
	var ears: Soundscape = Soundscape.new(recorder)
	var mine: Fighter = _clone_of(_me, _foe)
	_world.take_events()
	_kill(_foe, mine)
	for e: GameEvent in _world.take_events():
		ears.event(e, _foe.id)
	assert_eq(recorder.names, "hit cloneKill")
	var made: Dictionary[String, bool] = {}
	for sound: SoundCue.Name in SoundCue.Name.values():
		var spec: SoundSpec = SoundRecipes.make(SoundCue.new(sound))
		made["%s %s" % [spec.contents(), spec.volume]] = true # 足音は、同じ録音を強さだけ変えて使う
	assert_eq(made.size(), SoundCue.Name.size(), "中身が同じ音はない")

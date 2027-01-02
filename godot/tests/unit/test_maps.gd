extends GutTest
## どのマップも遊べる形か、ボットが動けるか、試合中に切り替えられるか。部屋の全員がそろうかは test_online.gd で確かめる。

const DT: float = 1.0 / 60.0


func after_each() -> void:
	Arena.use(Arena.FIRST)


func _numbers() -> Array:
	return range(Arena.FIRST, Arena.FIRST + Arena.COUNT)


func test_マップは番号で選べて_順に回る() -> void:
	var sizes: Dictionary[int, bool] = {}
	for number: int in _numbers():
		Arena.use(number)
		assert_eq(Arena.number, number)
		sizes[Arena.boxes.size()] = true
	assert_eq(sizes.size(), Arena.COUNT, "どれも違う形")
	assert_eq(_numbers().map(Arena.after), _numbers().slice(1) + [Arena.FIRST], "最後の次は最初に戻る")
	assert_false(Arena.has(0) or Arena.has(Arena.COUNT + 1))


## 満員でも同じ場所に重ならず、どこからでもほかの場所へ歩いて行ける。
func test_出現地点は_マップの中で_壁に重ならず_互いに行き来できる() -> void:
	for number: int in _numbers():
		Arena.use(number)
		assert_eq(Arena.spawns.size(), 16)
		var first: Vector2i = Arena.spawns[0]
		for s: Vector2i in Arena.spawns:
			var label: String = "マップ%d の %s" % [number, s]
			assert_lt(maxf(absf(s.x), absf(s.y)), Arena.HALF - Rules.RADIUS, label + " はマップの中")
			assert_true(BodyPhysics.fits(s.x, 0.0, s.y, 0.0), label + " で立てる")
			assert_has(Arena.spawns, -s, label + " の向かい側にもある")
			for other: Vector2i in Arena.spawns:
				assert_true(other == s or Vector2(s).distance_to(Vector2(other)) >= 8.0, "%s と %s は離れている" % [label, other])
			for way: Array in [[first, s], [s, first]]:
				_reaches(Vector3(way[0].x, 0.0, way[0].y), Vector3(way[1].x, 0.0, way[1].y), label)


func test_ボットが巡回する地点は_すべてたどり着けて_戻れなくなる所もない() -> void:
	for number: int in _numbers():
		Arena.use(number)
		for i: int in range(0, Arena.waypoints.size(), 3):
			_reaches(Vector3(Arena.spawns[0].x, 0.0, Arena.spawns[0].y), Vector3(Arena.waypoints[i], Arena.waypoints[i + 1], Arena.waypoints[i + 2]), "マップ%d" % number)
			if number >= 4: # 塩の段丘には、坂道の段に少しかかる地点がある
				assert_true(BodyPhysics.fits(Arena.waypoints[i], Arena.waypoints[i + 1], Arena.waypoints[i + 2], 0.0), "マップ%d の巡回地点 %s は、壁や柱の中ではない" % [number, Arena.waypoints.slice(i, i + 3)])
		Nav.prepare()
		for spot: Nav.Spot in Nav._roads.spots:
			if Nav._roads.within_reach[spot.index] and not Nav._roads.mutual[spot.index]:
				fail_test("マップ%d の (%s, %s, %s) に入ると戻れない" % [number, spot.x, spot.y, spot.z])


func _reaches(from: Vector3, to: Vector3, label: String) -> void:
	var end: Nav.PathPoint = Nav.find_path(from.x, from.y, from.z, to.x, to.y, to.z)[-1]
	assert_lt(Vector3(end.x, end.y, end.z).distance_to(to), 1.5, "%s: %s から %s へ行ける" % [label, from, to])


## どちらの側に出ても有利不利がない。
func test_どのマップも_180度回すと同じ形() -> void:
	for number: int in _numbers():
		Arena.use(number)
		var known: Dictionary[String, bool] = {}
		for b: MapBox in Arena.boxes:
			known[_key(b)] = true
		assert_true(Arena.boxes.all(func(b: MapBox) -> bool: return known.has(_key(b.turned()))), "マップ%d" % number)


func _key(b: MapBox) -> String:
	return str([b.x0, b.x1, b.z0, b.z1, b.y0, b.y1].map(func(v: float) -> int: return roundi(v * 1000.0)))


## 遊び方の違い。段丘は遠くまで見通せて、織り路地はすぐ近くで遮られる。屋上の町はその間。
func test_見通しの長さが_マップごとに大きく違う() -> void:
	var far: Array[float] = []
	for number: int in _numbers():
		Arena.use(number)
		Nav.prepare()
		var total: float = 0.0
		var count: int = 0
		for spot: Nav.Spot in Nav._roads.spots:
			if spot.index % 7 != 0 or not Nav._roads.mutual[spot.index]:
				continue
			for i: int in 8:
				total += BodyPhysics.ray_map(PackedFloat64Array([spot.x, spot.y + Rules.EYE, spot.z]), BodyPhysics.look_dir(i * PI / 4.0 + 0.2, 0.0))
				count += 1
		far.append(total / count)
	gut.p("見通しの平均(m): %s" % [far])
	assert_gt(far[1], far[0] * 1.2, "段丘は、屋上の町より遠くまで見える")
	assert_lt(far[2], far[0] * 0.8, "織り路地は、屋上の町より近くで遮られる")
	assert_gt(far[3], far[0] * 1.2, "渦巻きの塔は、高い階と吹き抜けから遠くまで見える")


## 渦巻きの塔は、どのマップより高い所まで歩いて上がれる。千本柱の庭は、ほとんどが平らな地面。割れ谷の渡しは、谷底と台地が半分ずつ。
func test_歩いて行ける高さが_マップごとに大きく違う() -> void:
	var highest: Array[float] = []
	var flat: Array[float] = []
	for number: int in _numbers():
		Arena.use(number)
		Nav.prepare()
		var tops: Array = Nav._roads.spots.filter(func(s: Nav.Spot) -> bool: return Nav._roads.mutual[s.index]).map(func(s: Nav.Spot) -> float: return s.y)
		highest.append(tops.max())
		flat.append(float(tops.count(0.0)) / tops.size())
		if number == 6:
			assert_gt(float(tops.count(RavineMap.PLATEAU)) / tops.size(), 0.4, "台地の上の広さ")
			assert_between(flat[-1], 0.4, 0.5, "谷底の広さ")
	gut.p("最も高い所(m): %s、地面の割合: %s" % [highest, flat])
	assert_eq(highest.max(), highest[3])
	assert_gte(highest[3], SpiralMap.LEVEL3)
	assert_eq(flat.max(), flat[4])
	assert_gt(flat[4], 0.8)


## 割れ谷の渡しでは、台地の上は遠くまで見え、谷底はすぐに遮られる。
func test_割れ谷は_台地の上だけ見通しがよい() -> void:
	Arena.use(6)
	Nav.prepare()
	var far: Dictionary[float, PackedFloat64Array] = {0.0: PackedFloat64Array(), RavineMap.PLATEAU: PackedFloat64Array()}
	for spot: Nav.Spot in Nav._roads.spots:
		if spot.index % 7 == 0 and far.has(spot.y):
			for i: int in 8:
				far[spot.y].append(BodyPhysics.ray_map(PackedFloat64Array([spot.x, spot.y + Rules.EYE, spot.z]), BodyPhysics.look_dir(i * PI / 4.0 + 0.2, 0.0)))
	var mean: Callable = func(all: PackedFloat64Array) -> float: return Array(all).reduce(func(a: float, b: float) -> float: return a + b) / all.size()
	gut.p("見通しの平均(m): 谷底 %.1f、台地 %.1f" % [mean.call(far[0.0]), mean.call(far[RavineMap.PLATEAU])])
	assert_gt(mean.call(far[RavineMap.PLATEAU]), mean.call(far[0.0]) * 2.0)


## 千本柱の庭では、どの柱の間も通れる。上に乗れないことは、下の test_柱や壁の上には… で確かめる。
func test_千本柱は_間を通れる() -> void:
	Arena.use(5)
	var pillars: Array = Arena.boxes.slice(4).filter(func(b: MapBox) -> bool: return b.y1 == PillarsMap.PILLAR_TOP and b.y0 == 0.0)
	assert_gt(pillars.size(), 60)
	for b: MapBox in pillars:
		for other: MapBox in Arena.boxes:
			if other != b and other.y0 < Rules.HEIGHT:
				var gap: float = maxf(maxf(other.x0 - b.x1, b.x0 - other.x1), maxf(other.z0 - b.z1, b.z0 - other.z1))
				assert_gt(gap, Rules.RADIUS * 2.0 + 0.2, "(%.1f, %.1f) の柱の隣" % [b.x0, b.z0])


## 上に乗らせない柱や壁があるマップ。CLOSED より低い箱・手すり・床は、すべて足場になるとみなす。
func _closed_maps() -> Array[int]:
	return Arena.numbers().filter(func(number: int) -> bool: return Arena.closed_of(number) < INF)


## 箱や手すりの上からでも、跳んで、いろいろな時点で上へブリンクして、柱や壁の上に立てない。
func test_柱や壁の上には_どの足場から跳んでブリンクしても立てない() -> void:
	var rise: float = Nav.jump_height() + Rules.BLINK_SPEED * Rules.BLINK_TIME + Rules.BLINK_CARRY * Rules.BLINK_CARRY / (2.0 * Rules.GRAVITY)
	assert_gt(MapParts.OUT_OF_REACH, rise + 0.2, "跳んでブリンクして上がれる高さより、余裕をもって高い")
	for number: int in _closed_maps():
		var tried: Climb = _try_climbing(number, Arena.closed_of(number))
		gut.p("マップ%d: %d 通り試し、最も高く上がった分 %.2f m" % [number, tried.count, tried.rise])
		assert_gt(tried.count, 30, "マップ%d で試した数" % number)
		assert_gt(tried.rise, 4.7, "マップ%d で、跳んでブリンクできている" % number)
		assert_eq(tried.reached, "", "マップ%d の柱や壁の上に立てる" % number)
	# 試し方が正しいことの確かめ。割れ谷の台地の岩(2.6m)には、この跳び方で乗れる
	assert_ne(_try_climbing(6, RavineMap.PLATEAU + 2.5).reached, "", "乗れる高さなら、乗れたと分かる")


class Climb extends RefCounted:
	var count: int = 0
	var rise: float = 0.0
	var reached: String = ""


## 上面が closed 以上の箱それぞれへ、近くの低い足場の、いちばん近い所から跳ぶ。180度回すと同じ形なので、北側の箱だけを試す。
func _try_climbing(number: int, closed: float) -> Climb:
	Arena.use(number)
	var made: Climb = Climb.new()
	var inside: Array[MapBox] = Arena.boxes.slice(4) # はじめの4つは、上に乗れない外周の壁
	for goal: MapBox in inside:
		if goal.y1 < closed - 1e-3 or goal.z0 + goal.z1 > 1e-3:
			continue
		for foot: MapBox in inside:
			var gap: float = maxf(maxf(foot.x0 - goal.x1, goal.x0 - foot.x1), maxf(foot.z0 - goal.z1, goal.z0 - foot.z1))
			if foot.y1 >= closed - 1e-3 or goal.y1 - foot.y1 > 6.5 or gap > 5.0:
				continue
			for from: Vector2 in _starts(foot, goal):
				for frame: int in [9, 15, 18, 21, 24, 30]:
					_climb_once(made, Vector3(from.x, foot.y1, from.y), goal, frame, closed)
	return made


## foot の上で立てる所のうち、goal に近い所。
func _starts(foot: MapBox, goal: MapBox) -> Array[Vector2]:
	const AWAY: float = Rules.RADIUS + 0.01
	var x: float = clampf((goal.x0 + goal.x1) / 2.0, foot.x0, foot.x1)
	var z: float = clampf((goal.z0 + goal.z1) / 2.0, foot.z0, foot.z1)
	var spots: Array[Vector2] = [Vector2(x, z), Vector2(goal.x0 - AWAY, z), Vector2(goal.x1 + AWAY, z), Vector2(x, goal.z0 - AWAY), Vector2(x, goal.z1 + AWAY)]
	return spots.filter(func(at: Vector2) -> bool: return foot.under(at.x, at.y) and BodyPhysics.fits(at.x, foot.y1, at.y, 0.0))


## goal へ走りながら跳び、frame 番目の更新で真上へブリンクし、そのまま goal の上へ進む。
func _climb_once(made: Climb, from: Vector3, goal: MapBox, frame: int, closed: float) -> void:
	var body: PlayerBody = PlayerBody.at(from.x, from.y, from.z)
	var input: MoveInput = MoveInput.new()
	input.forward = 1.0
	input.sprint = true
	input.pitch = PI / 2.0
	made.count += 1
	for i: int in 75:
		input.jump = i == 0 or i == frame
		input.yaw = atan2(body.x - (goal.x0 + goal.x1) / 2.0, body.z - (goal.z0 + goal.z1) / 2.0)
		body.step(input, DT)
		made.rise = maxf(made.rise, body.y - from.y)
		if i > frame and body.on_ground:
			if body.y > closed - 0.05 and made.reached == "":
				made.reached = "%s から %d 番目の更新でブリンクして、高さ %.2f m に立った" % [from, frame, body.y]
			return


## 段丘の段は、跳べばどこからでも上がれ、跳ばずには上がれない。織り路地の壁と布の上には、いちばん高い床からブリンクしても届かない。
func test_段と壁の高さは_跳べる高さに合っている() -> void:
	assert_between(TerracesMap.TIER, Rules.STEP_HEIGHT + 0.1, Nav.jump_height() - 0.05)
	var body: PlayerBody = PlayerBody.at(-18.0, WeaveMap.LEVEL2, -18.0)
	Arena.use(3)
	var input: MoveInput = MoveInput.new()
	input.pitch = 1.5
	var top: float = 0.0
	for i: int in 90:
		input.jump = i == 0 or i == 21 # 跳んで、いちばん高い所でブリンク
		body.step(input, DT)
		top = maxf(top, body.y)
	assert_gt(top, WeaveMap.LEVEL2 + 4.0, "真上に上がった")
	assert_lt(top, WeaveMap.WALL_TOP)


## 1人用の人数で戦わせる。行き先があるのに同じ場所から動けなければ、はまっている。
func test_ボットは_どのマップでも_動き回って撃ち合い_はまらない() -> void:
	for number: int in _numbers():
		Arena.use(number)
		var world: GameWorld = GameWorld.new(SeededRandom.new(45 + number))
		for i: int in Rules.SOLO_BOTS + 1:
			world.add("ボット%d" % i, true)
		var from: Dictionary[int, Vector3] = {}
		var still: Dictionary[int, int] = {}
		var longest: int = 0
		var where: String = ""
		var highest: float = 0.0
		var walked: float = 0.0
		var counts: Dictionary[GameEvent.Kind, int] = {}
		for frame: int in 40 * 60:
			world.update(DT)
			for e: GameEvent in world.take_events():
				counts[e.kind] = counts.get(e.kind, 0) + 1
			for p: Fighter in world.players.values():
				var at: Vector3 = Vector3(p.x, p.y, p.z)
				highest = maxf(highest, p.y if p.on_ground else 0.0)
				if not p.alive or not from.has(p.id) or from[p.id].distance_to(at) > 1.0 or p.brain._target_id != 0:
					walked += from[p.id].distance_to(at) if from.has(p.id) and p.alive else 0.0
					from[p.id] = at
					still[p.id] = 0
				still[p.id] += 1
				if still[p.id] > longest:
					longest = still[p.id]
					where = "%s %s" % [p.name, at]
		var label: String = "マップ%d" % number
		gut.p("%s: 射撃 %d、命中 %d、撃破 %d、最も高い所 %.1f m、動かなかった最長 %.1f 秒(%s)" % [label, counts.get(GameEvent.Kind.SHOT, 0), counts.get(GameEvent.Kind.HIT, 0), counts.get(GameEvent.Kind.KILL, 0), highest, longest / 60.0, where])
		assert_gt(counts.get(GameEvent.Kind.SHOT, 0), 60, label + ": 撃ち合う")
		assert_gt(counts.get(GameEvent.Kind.KILL, 0), 5, label + ": 倒し合う")
		assert_gt(highest, 1.0 if number == 5 else 2.0, label + ": 高い所にも上がる") # 千本柱の庭は、ほとんどが平らな地面
		assert_gt(walked, 300.0, label + ": 動き回る")
		assert_lt(longest / 60.0, 4.0, label + ": 同じ場所から動けないボットがいない")


## 撃ち合いに邪魔されない1体だけなら、巡回するうちに、階段や橋を使っていちばん上まで自分で上がり、また降りてくる。
func test_新しいマップでも_ボットは自分でいちばん上まで上がり_降りてくる() -> void:
	var tops: Dictionary[int, float] = {4: SpiralMap.LEVEL3, 5: PillarsMap.WALK, 6: RavineMap.PLATEAU}
	for number: int in tops:
		var world: GameWorld = GameWorld.new(SeededRandom.new(number))
		world.change_map(number)
		var bot: Fighter = world.add("ボット", true)
		var climbs: int = 0
		var high: bool = false
		for frame: int in 180 * 60:
			world.update(DT)
			if bot.on_ground and bot.y >= tops[number] - 0.05 and not high:
				high = true
				climbs += 1
			elif bot.on_ground and bot.y == 0.0:
				high = false
			if climbs == 2:
				break
		assert_eq(climbs, 2, "マップ%d で、上がって、降りて、また上がる" % number)


# ---- 切り替え ----

func test_切り替えると_全員が新しいマップの出現地点に出直し_分身は消え_得点は残る() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(5))
	var me: Fighter = world.add("自分")
	for i: int in Rules.MAX_HUMANS + Rules.ROOM_BOTS - 1:
		world.add("相手%d" % i, i >= Rules.MAX_HUMANS - 1)
	var foe: Fighter = world.players[2]
	world._damage(me, foe, false, Rules.MAX_HP)
	world.update(DT)
	assert_gt(world.clones_of(foe.id).size(), 0)
	world._damage(me, world.players[3], false, Rules.MAX_HP) # 分身が出る前に切り替わる
	me.hp = 10
	me.weapon.ammo = 1
	me.skill_ready_at = world.time + 9.0
	world.fire(me, 0.0, 0.0, world.time, false)
	var lives: Dictionary[int, int] = {}
	for p: Fighter in world.players.values():
		lives[p.id] = p.life
	for number: int in [2, 3, 4, 5, 6, 1]:
		assert_true(world.change_map(number))
		assert_eq([Arena.number, world.snapshot().map], [number, number])
		assert_eq(world.players.size(), Rules.MAX_HUMANS + Rules.ROOM_BOTS, "分身だけが消える")
		var used: Dictionary[Vector2i, bool] = {}
		for p: Fighter in world.players.values():
			var at: Vector2i = Vector2i(roundi(p.x), roundi(p.z))
			assert_has(Arena.spawns, at)
			used[at] = true
			lives[p.id] += 1
			assert_eq([p.alive, p.hp, p.life, p.y], [true, Rules.MAX_HP, lives[p.id], 0.0], p.name)
			assert_gt(world.guard_left(p), 4.9, "復活と同じ無敵")
		assert_eq(used.size(), world.players.size(), "満員でも、1人ずつ違う場所に出る")
		var kinds: Array = world.take_events().map(func(e: GameEvent) -> GameEvent.Kind: return e.kind)
		assert_does_not_have(kinds, GameEvent.Kind.SHOT, "前のマップの弾は映さない")
		world.update(DT)
		assert_eq(world.players.size(), Rules.MAX_HUMANS + Rules.ROOM_BOTS, "後から分身が出てこない")
	assert_eq([me.kills, foe.deaths, me.weapon.ammo, me.skill_ready_at], [2, 1, Rules.MAGAZINE, 0.0])


func test_ない番号には切り替わらない() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("自分")
	for number: int in [0, 7, -1]:
		assert_false(world.change_map(number))
	assert_eq([Arena.number, world.map, me.life], [1, 1, 1])


func test_1人用で_選んだマップから始まり_次へ回る() -> void:
	var session: SoloSession = SoloSession.new("自分", 3, SeededRandom.new(1), 5)
	var play: Play = Play.new(session)
	var seen: Array[int] = []
	play.map_changed.connect(func(number: int) -> void: seen.append(number))
	play.tick(DT, DT)
	for want: int in [6, 1]:
		play.scan_left = 2.0
		session.next_map()
		assert_eq([Arena.number, play.map], [want, want], "呼んだらすぐに、画面にも届く")
		assert_has(Arena.spawns, Vector2i(roundi(play.body.x), roundi(play.body.z)), "自分の体も出直す")
		assert_eq(play.buffer.sample(DT).size(), 4)
		for shown: Snapshot.PlayerView in play.buffer.sample(DT): # 前のマップでの位置を映さない
			assert_has(Arena.spawns, Vector2i(roundi(shown.x), roundi(shown.z)))
		assert_eq(play.scan_left, 0.0)
		play.tick(DT, DT * 2.0)
	assert_eq(seen, [5, 6, 1])


func test_書き出してあるボットの道は_いまの地形と動き方で作ったものと同じ() -> void:
	for number: int in _numbers():
		var made: RoadData = RoadBuilder.build(number)
		var saved: RoadData = load(RoadData.path_of(number))
		for key: String in ["x", "y", "z", "cells_end", "links_end", "to", "jump", "cost", "mutual", "within_reach"]:
			assert_true(made.get(key) == saved.get(key), "マップ%d の %s が違う。地形か動き方を変えたら tests/export_roads.gd を流す" % [number, key])
	assert_eq(Arena.number, 1, "作っても、いまのマップは変わらない")


## 部屋を開いた直後に、次でないマップへ切り替えても、その場で道を用意することがない。
func test_試合を始めたときに_すべてのマップの道を読み終えている() -> void:
	Nav._read.clear()
	Nav._roads = null
	var session: SoloSession = SoloSession.new("あなた", 1)
	assert_eq(Nav._read.keys(), _numbers())
	var read: Dictionary[int, Nav.Roads] = Nav._read.duplicate()
	for number: int in [6, 5, 4, 3, 2, 1]:
		session.change_map(number)
		Nav.prepare()
		assert_same(Nav._roads, read[number])


func test_画面は_いまのマップだけを見せる() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	arena.prepare_maps()
	assert_eq(Arena.number, 1, "用意しても、いまのマップは変わらない")
	var skies: Dictionary[Color, bool] = {}
	for number: int in _numbers():
		Arena.use(number)
		arena.add_tracer(_shot_event(false), false)
		arena.show_shots()
		arena.add_tracer(_shot_event(false), false)
		arena.show_map()
		arena.show_shots() # 前のマップで待っていた射撃も捨てる
		assert_eq(arena._maps.keys().filter(func(n: int) -> bool: return arena._maps[n].visible), [number])
		assert_eq(arena._tracers.size(), 0)
		skies[arena._environment.background_color] = true
	assert_eq(skies.size(), Arena.COUNT, "空の色も違う")


## 描くためのプログラムは、同じ描き方の素材が1つでもある間は残る。見本にない描き方があると、試合中に初めて出たときに画面が止まる。
func test_試合の途中で初めて出る見た目は_始める前に一度描いて_持ち続ける() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	await wait_process_frames(1)
	var nodes: int = arena._camera.get_child_count()
	var kept: Array = arena._samples.map(_drawing_of)
	await arena.warm_up()
	await wait_process_frames(1)
	assert_eq(arena._camera.get_child_count(), nodes, "見本は片付ける")
	var view: Snapshot.PlayerView = Snapshot.PlayerView.new()
	view.id = 5
	view.owner = 1 # 自分の分身。体力の色の影も出る
	view.alive = true
	view.guard = 3.0
	var foe: Snapshot.PlayerView = view.copy()
	foe.id = 6
	foe.owner = 0 # 敵。輪郭の線も出る
	foe.hook = PackedFloat64Array([1.0, 3.0, 1.0]) # スキルの見た目も出る
	foe.shield = Shield.TIME
	foe.boost = true
	arena.show_players([view, foe], 1)
	arena.add_tracer(_shot_event(true), false)
	arena.show_shots()
	arena.add_tracer(_shot_event(false), true)
	arena.burst(6, KillStyle.of(false, 1)) # 倒したときの爆発と血の跡
	var corpse: Snapshot.CorpseView = Snapshot.CorpseView.new() # 血の付いた、薄くなりかけの体
	corpse.id = 7
	corpse.left = 1.0
	corpse.headless = true
	arena.show_corpses([corpse], false)
	arena.prepare_maps()
	for plain: StandardMaterial3D in [Shapes.lit(0), Shapes.flat(0)]: # 銃と地形がいつも使っている
		kept.append(_drawing_of(plain))
	for part: MeshInstance3D in arena.find_children("*", "MeshInstance3D", true, false):
		assert_has(kept, _drawing_of(part.material_override))
		if part.material_overlay != null:
			assert_has(kept, _drawing_of(part.material_overlay))


## 描くためのプログラムを分ける、素材の設定。
func _drawing_of(drawn: Material) -> Array:
	if drawn is ShaderMaterial:
		return [(drawn as ShaderMaterial).shader]
	var material: StandardMaterial3D = drawn as StandardMaterial3D
	return [material.shading_mode, material.transparency, material.emission_enabled, material.no_depth_test, material.disable_fog, material.specular_mode, material.cull_mode, material.blend_mode]


func _shot_event(heavy: bool) -> GameEvent:
	var shot: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	shot.from = PackedFloat64Array([0, 1, 0])
	shot.to = PackedFloat64Array([0, 1, 9])
	shot.scoped = heavy
	return shot

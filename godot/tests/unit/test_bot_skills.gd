extends GutTest
## ボットが、スキルや特別な動きを人と同じ決まりで使い、強いほど多く使うかを確かめる。

const DT: float = 1.0 / 60.0
const BOTS: int = 6


## ボットどうしの試合で、使った回数と、決まりを破った回数。
class Tally extends RefCounted:
	var full_shot: int = 0
	var blink: int = 0
	var dash: int = 0
	var slide: int = 0
	## サーチとシールド
	var scan: int = 0
	var broken: Array[String] = []
	## いちばん長く同じ場所に止まっていた更新の数
	var still: int = 0


## 前の更新でのボット1体。
class Before extends RefCounted:
	var x: float
	var z: float
	var life: int = 0
	var ammo: int
	var sliding: bool
	var dashing: bool
	var blinking: bool
	var skill_ready_at: float = 0.0
	var slid_at: float = -INF
	var blinked_at: float = -INF
	var scanned_at: float = -INF
	## 弾を撃ち切った時刻
	var emptied_at: float = -INF
	var still: int = 0

	func forget_waits() -> void:
		slid_at = -INF
		blinked_at = -INF
		scanned_at = -INF


## いつも同じ値を返す乱数。割合で決まる動きを、使う側と使わない側のどちらかに固定する。
class FixedRandom extends RandomSource:
	var value: float

	func _init(p_value: float) -> void:
		value = p_value

	func next() -> float:
		return value


func _watch(level: BotStrength.Level, seconds: int, fixed: BotStrength = null) -> Tally:
	var tally: Tally = Tally.new()
	var world: GameWorld = GameWorld.new(SeededRandom.new(4))
	world.bot_level = level
	var before: Dictionary[int, Before] = {}
	for i: int in BOTS:
		before[world.add("ボット%d" % (i + 1), true, fixed).id] = Before.new()
	for frame: int in seconds * 60:
		for id: int in before:
			before[id].ammo = world.players[id].weapon.ammo
		world.update(DT)
		for e: GameEvent in world.take_events():
			if e.kind == GameEvent.Kind.KILL: # 倒すと、人と同じで待ち時間が消える
				before[e.by].forget_waits()
			if e.kind == GameEvent.Kind.ABSORB: # 体を吸収すると、弾がすぐ満タンになる
				before[e.by].emptied_at = -INF
			if e.kind != GameEvent.Kind.SHOT:
				continue
			if world.players[e.by].brain._moves.dashing:
				tally.broken.append("ダッシュ中に撃った")
			_wait(tally, "撃ち切った後の射撃", world.time - before[e.by].emptied_at, Rules.RELOAD_TIME)
			if e.bullets == before[e.by].ammo:
				before[e.by].emptied_at = world.time
			if e.scoped:
				tally.full_shot += 1
				if e.bullets != before[e.by].ammo:
					tally.broken.append("まとめ撃ちで %d 発中 %d 発を使った" % [before[e.by].ammo, e.bullets])
		for id: int in before:
			_check(tally, before[id], world.players[id], world.time)
			for clone: Fighter in world.clones_of(id): # いつも「中」の分身が割り込むと、設定した強さどうしを比べられない
				world.players.erase(clone.id)
	return tally


func _check(tally: Tally, last: Before, bot: Fighter, time: float) -> void:
	var moves: BotMoves = bot.brain._moves
	var blinking: bool = moves._body.blink_left > 0.0
	if bot.life != last.life: # 復活すると、人と同じで待ち時間が消える
		last.life = bot.life
		last.forget_waits()
		last.emptied_at = -INF
		last.sliding = false
		last.dashing = false
		last.blinking = false
		last.skill_ready_at = 0.0
	elif bot.alive:
		var moved: float = sqrt((bot.x - last.x) ** 2 + (bot.z - last.z) ** 2)
		var limit: float = Rules.SPRINT_SPEED
		if blinking or last.blinking:
			limit = Rules.BLINK_SPEED
		elif bot.sliding or last.sliding or moves._body.slide_wait == Rules.SLIDE_INTERVAL: # 壁の前では、滑り出した更新のうちに終わることもある
			limit = Rules.SLIDE_SPEED
		if moved > limit * DT + 1e-6:
			tally.broken.append("速すぎる: %.2f m/秒" % (moved / DT))
		last.still = last.still + 1 if moved < 0.005 else 0
		tally.still = maxi(tally.still, last.still)
		if not BodyPhysics.fits(bot.x, bot.y, bot.z, bot.crouch):
			tally.broken.append("壁にめり込んだ")
	if bot.sliding and not last.sliding:
		tally.slide += 1
		_wait(tally, "スライディング", time - last.slid_at, Rules.SLIDE_INTERVAL)
		last.slid_at = time
	if blinking and not last.blinking:
		tally.blink += 1
		_wait(tally, "ブリンク", time - last.blinked_at, Rules.BLINK_INTERVAL)
		last.blinked_at = time
	if bot.skill_ready_at > last.skill_ready_at:
		tally.scan += 1
		if last.skill_ready_at > time - DT - 1e-6 and last.scanned_at > -INF: # 待ち時間は、サーチとシールドで1つ
			tally.broken.append("スキルを、待ち時間のうちに使い直した")
		last.scanned_at = time
	tally.dash += int(moves.dashing and not last.dashing)
	last.x = bot.x
	last.z = bot.z
	last.sliding = bot.sliding
	last.dashing = moves.dashing
	last.blinking = blinking
	last.skill_ready_at = bot.skill_ready_at


func _wait(tally: Tally, skill: String, waited: float, interval: float) -> void:
	if waited < interval - DT - 1e-6:
		tally.broken.append("%s を %.2f 秒で使い直した" % [skill, waited])


func _uses(t: Tally) -> Array[int]:
	return [t.full_shot, t.blink, t.dash, t.slide, t.scan]


func _total(t: Tally) -> int:
	return _uses(t).reduce(func(sum: int, n: int) -> int: return sum + n, 0)


func test_強いほど多く使い_待ち時間と弾と速さの決まりを守る() -> void:
	var weak: Tally = _watch(BotStrength.Level.WEAK, 60)
	var normal: Tally = _watch(BotStrength.Level.NORMAL, 60)
	var strong: Tally = _watch(BotStrength.Level.STRONG, 60)
	gut.p("まとめ撃ち・ブリンク・ダッシュ・スライディング・スキル: 弱 %s 中 %s 強 %s" % [_uses(weak), _uses(normal), _uses(strong)])
	for tally: Tally in [weak, normal, strong]:
		assert_eq(tally.broken, [] as Array[String])
		assert_lt(tally.still, 180, "3秒以上、同じ場所で動けなくならない")
	for i: int in range(1, 5): # まとめ撃ちは1分に数回で、偶然で並ぶ。割合の違いは次の次のテストで見る
		assert_lt(_uses(weak)[i] * 1.5, float(_uses(strong)[i]), "弱と強 %d" % i)
	# サーチのようにめったに使わないものは、隣の強さとは偶然で並ぶことがあるので、合計で比べる
	assert_lt(_total(weak) * 1.3, float(_total(normal)))
	assert_lt(_total(normal) * 1.3, float(_total(strong)))


func test_強さを個別に決めたボットは_試合の設定が強でも_中と同じだけ使う() -> void:
	var normal: Array[int] = _uses(_watch(BotStrength.Level.NORMAL, 15))
	assert_eq(_uses(_watch(BotStrength.Level.STRONG, 15, BotStrength.medium())), normal)
	assert_ne(_uses(_watch(BotStrength.Level.STRONG, 15)), normal)


func test_使う割合は_強いほど高い() -> void:
	var weak: BotStrength = BotStrength.of(BotStrength.Level.WEAK)
	var normal: BotStrength = BotStrength.medium()
	var strong: BotStrength = BotStrength.of(BotStrength.Level.STRONG)
	for rate: StringName in [&"fire_rate", &"full_shot_rate", &"blink_rate", &"dash_rate", &"slide_rate", &"scan_rate", &"shield_rate"]:
		assert_gt(weak.get(rate), 0.0, rate)
		assert_lt(weak.get(rate), normal.get(rate), rate)
		assert_lt(normal.get(rate), strong.get(rate), rate)


## 相手が近くにいて、撃てるようになった瞬間に必ず撃つボットで確かめる。
func test_まとめ撃ちの後は_リロードが終わるまで撃たない() -> void:
	for level: BotStrength.Level in BotStrength.Level.values():
		# 通常の射撃は必ず選ばれ、ほかの動きは選ばれない値
		var world: GameWorld = GameWorld.new(FixedRandom.new(BotStrength.of(level).fire_rate * DT * 0.9))
		world.bot_level = level
		var me: Fighter = world.add("人")
		var bot: Fighter = world.add("ボット", true)
		var shots: Array[GameEvent] = []
		var times: Array[float] = []
		for i: int in 240:
			me.hp = Rules.MAX_HP * 100 # 一発でも倒れず、すぐ次を撃たせる
			for pair: Array in [[me, -2.0], [bot, 2.0]]:
				(pair[0] as Fighter).x = pair[1]
				(pair[0] as Fighter).z = -18.0
			if i == 1:
				bot.brain._aim_left = DT / 2.0 # 構え終わる
			world.update(DT)
			for e: GameEvent in world.take_events():
				if e.kind == GameEvent.Kind.SHOT:
					shots.append(e)
					times.append(world.time)
		assert_true(shots[0].shotgun and shots[0].bullets == Rules.MAGAZINE, "まず、まとめて撃つ。すぐ近くなのでショットガン")
		assert_false(shots[1].scoped or shots[1].shotgun, "次は通常の射撃")
		assert_between(times[1] - times[0], Rules.RELOAD_TIME - 1e-6, Rules.RELOAD_TIME + DT * 2.0, "リロードが終わったらすぐ撃つ")


## どの強さでも、相手を探している間に実際に使い、待ち時間を守り、また使う。割合より少し大きい乱数では使わない。
func test_サーチは_どの強さでも割合どおりに使い_待ち時間を守る() -> void:
	for level: BotStrength.Level in BotStrength.Level.values():
		var threshold: float = BotStrength.of(level).scan_rate * DT
		assert_eq(_scans(level, threshold * 1.01, 5.0), [] as Array[float], "強さ %d: 割合の外" % level)
		var times: Array[float] = _scans(level, threshold * 0.99, Rules.SCAN_INTERVAL * 2.0 + 1.0)
		assert_eq(times.size(), 3, "強さ %d: 始めと、待ち時間が明けるたび" % level)
		if times.size() == 3:
			assert_lt(times[0], 0.5)
			for i: int in 2:
				assert_between(times[i + 1] - times[i], Rules.SCAN_INTERVAL - 1e-6, Rules.SCAN_INTERVAL + 0.5)


## 見えない相手を探し続けるボットが、サーチを使った時刻。
func _scans(level: BotStrength.Level, roll: float, seconds: float) -> Array[float]:
	var world: GameWorld = GameWorld.new(FixedRandom.new(roll))
	world.bot_level = level
	var me: Fighter = world.add("人")
	me.y = Rules.RANGE # 見える距離の外
	var bot: Fighter = world.add("ボット", true)
	var times: Array[float] = []
	for i: int in roundi(seconds / DT):
		if bot.brain._path.size() < 2 and not bot.brain._moves.busy: # 着いたら離れた所に戻し、探し続けさせる
			bot.x = 18.0
			bot.z = 18.0
			bot.y = 0.0
		world.update(DT)
		for e: GameEvent in world.take_events():
			if e.kind == GameEvent.Kind.SCANNED and e.only == me.id:
				times.append(world.time)
	return times


## 撃ち合いの途中でときどき跳ぶ動きが、始めたダッシュを打ち消さない。
func test_撃ち合いの途中でも_ダッシュを走りきる() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("人")
	var bot: Fighter = world.add("ボット", true)
	me.x = -9.0
	me.z = -18.0
	bot.x = 9.0
	bot.z = -18.0
	world.bots_use_skills = false # ここで始めたダッシュだけを見る
	world.update(DT)
	bot.brain._hop = true
	bot.brain._moves.dash(0.5, -1.0, 0.0)
	for i: int in 30:
		world.update(DT)
	assert_almost_eq(bot.x, 9.0 - Rules.SPRINT_SPEED * 0.5, 0.3)


## 南の低い通路の西側から、通路の中へ向けて滑らせる。
func test_立てない通路へは滑り込まない() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var bot: Fighter = world.add("ボット", true)
	bot.x = -7.0
	bot.z = 10.0
	var moves: BotMoves = BotMoves.new()
	moves.slide(1.0, 0.0)
	var slid: bool = false
	for i: int in 120:
		moves.step(bot, 0.0, 0.0, false, DT)
		slid = slid or bot.sliding
	assert_true(slid)
	assert_lt(bot.x, -4.0, "通路の手前で止まる")
	assert_eq(bot.crouch, 0.0, "立っている")


## 北の低い通路の角で滑り終わり、来たほうが壁でふさがっている所。
func test_立てない所で止まり_戻る向きがふさがっていても抜け出す() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var bot: Fighter = world.add("ボット", true)
	bot.x = -4.345
	bot.z = -9.4001
	bot.crouch = 1.0
	assert_false(BodyPhysics.fits(bot.x, bot.y, bot.z, 0.0), "立てない所")
	var moves: BotMoves = BotMoves.new()
	moves._body.crouch = 1.0
	moves._body.slide_z = -1.0
	for i: int in 120:
		moves.step(bot, -0.7, 4.0, false, DT)
	assert_eq(bot.crouch, 0.0, "出て、立っている")


func test_参加者の画面にも_ボットの動きと一発とサーチが届く() -> void:
	var rooms: Dictionary = {}
	var near: FakeNetwork = FakeNetwork.new(rooms)
	var far: FakeNetwork = FakeNetwork.new(rooms)
	var host: HostSession = HostSession.new("親", 1, near, SeededRandom.new(1))
	host.open()
	host.tick(DT)
	var guest: GuestSession = GuestSession.new("参加者", FakeNetwork.CODE, far)
	var kinds: Array[String] = []
	guest.event_happened.connect(func(e: GameEvent) -> void:
		if e.kind == GameEvent.Kind.SHOT and e.scoped:
			kinds.append("一発 %d" % e.bullets)
		elif e.kind == GameEvent.Kind.SCANNED:
			kinds.append("見られた"))
	var seen: Dictionary = {"sliding": false, "crouch": 0.0}
	guest.snapshot_ready.connect(func(s: Snapshot) -> void:
		for p: Snapshot.PlayerView in s.players:
			if p.bot:
				seen.sliding = seen.sliding or p.sliding
				seen.crouch = maxf(seen.crouch, p.crouch))
	guest.open()
	for i: int in 10:
		host.tick(DT)
		guest.wait(DT)
	var world: GameWorld = host._world
	var bot: Fighter = world.players.values().filter(func(p: Fighter) -> bool: return p.bot)[0]
	bot.x = 0.0
	bot.z = -18.0
	bot.weapon.refill()
	world.fire(bot, 0.0, 0.0, world.time, true)
	world.scan_from(bot.id, Pose.of(bot, 0.0, 0.0, bot.life))
	var ahead: Nav.PathPoint = Nav.PathPoint.new() # 行き先が滑る向きと違うと、すぐに立つ
	ahead.x = 12.0
	ahead.z = -18.0
	bot.brain._path = [ahead]
	bot.brain._moves.slide(1.0, 0.0)
	for i: int in 40:
		host.tick(DT)
		guest.tick(DT)
	assert_has(kinds, "一発 12")
	assert_has(kinds, "見られた")
	assert_true(seen.sliding, "滑る姿")
	assert_eq(seen.crouch, 1.0, "低い姿勢")
	near._links.clear()
	far._links.clear()


## 体が多いと、相手を探すのは何回かに1回になる。それでも、見つけるまでは 0.1 秒かからず、見つけた相手は毎回狙い続ける。
func test_体が大勢いても_ボットは目の前の相手をすぐに見つける() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(4))
	var bot: Fighter = world.add("ボット1", true)
	for i: int in BotBrain.CROWD:
		var far: Fighter = world.add("遠く%d" % i)
		far.x = 21.0
		far.z = 21.0
	var foe: Fighter = world.add("相手")
	foe.guard_until = INF
	var found_at: int = 0
	for frame: int in range(1, 61):
		for p: Fighter in [bot, foe]:
			p.x = -5.0 if p == bot else 5.0
			p.y = 0.0
			p.z = -18.0
		world.update(1.0 / 60.0)
		if found_at == 0 and bot.brain._target_id == foe.id:
			found_at = frame
		elif found_at != 0:
			assert_eq(bot.brain._hidden, 0.0, "見失わない")
	assert_between(found_at, 1, 6)

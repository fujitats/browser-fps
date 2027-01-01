extends GutTest
## 連射の拡散に比例して、同時に出る弾が増えること。弾が増えても、1回の射撃の威力は増えないこと。

const DT: float = 1.0 / 60.0

var _world: GameWorld
var _shooter: Fighter
var _target: Fighter
var _play: Play


func before_each() -> void:
	Tuning.apply({})
	Arena.use(Arena.FIRST)
	_world = GameWorld.new(SeededRandom.new(5))
	_shooter = _world.add("撃つ人")
	_target = _world.add("相手")


func after_each() -> void:
	Tuning.apply({})
	_play = null


## 撃つ人から far m 先に相手を置く。
func _place(far: float) -> void:
	for pair: Array in [[_shooter, -20.5], [_target, -20.5 + far]]:
		var p: Fighter = pair[0]
		p.x = pair[1]
		p.y = 0.0
		p.z = -18.0
	_world._history.clear()


## 足元から height の所を狙って1回撃ち、[撃った知らせ, 当たった知らせ(なければ null)] を返す。体力は満タンに戻す。
func _shoot(far: float, height: float, scoped: bool = false) -> Array[GameEvent]:
	_target.hp = Rules.MAX_HP * 10
	_world.take_events()
	assert_true(_world.fire(_shooter, -PI / 2.0, atan2(height - Rules.EYE, far), _world.time, scoped))
	var events: Array[GameEvent] = _world.take_events()
	return [events[0], events[1] if events.size() > 1 else null]


func _wait(seconds: float) -> void:
	for i: int in roundi(seconds / DT):
		_world.update(DT)


func test_弾の数は_広がりに比例して1発から9発まで増える() -> void:
	assert_eq(range(9).map(func(i: int) -> int: return Spread.pellets(i * Rules.SPREAD_PER_SHOT)), [1, 2, 3, 4, 5, 6, 7, 8, 9])
	Tuning.apply({"Rules.PELLETS_MAX": 5})
	assert_eq([0.0, 0.25, 0.5, 0.75, 1.0].map(Spread.pellets), [1, 2, 3, 4, 5])
	Tuning.apply({"Rules.PELLETS_MAX": 1})
	assert_eq(Spread.pellets(1.0), 1)


func test_撃ち続けると弾が増え_やめるとしだいに戻る() -> void:
	_place(15.0)
	var counts: Array[int] = []
	var widest: Array[float] = []
	for i: int in 11:
		var shot: GameEvent = _shoot(15.0, 1.2)[0]
		counts.append(shot.more.size() + 1)
		assert_eq(shot.bullets, 1, "減る弾は、いつも1発")
		widest.append(_widest(shot, atan2(1.2 - Rules.EYE, 15.0)))
		_wait(Rules.FIRE_INTERVAL + DT)
	assert_eq(counts, [1, 2, 3, 4, 5, 6, 7, 8, 9, 9, 9] as Array[int])
	assert_eq(_shooter.weapon.ammo, Rules.MAGAZINE - 11)
	assert_almost_eq(widest[0], 0.0, 1e-6, "撃ち始めは、狙った所へまっすぐ飛ぶ")
	assert_gt(widest[9], 0.03)
	assert_lt(widest.max(), Rules.SPREAD_MAX + 1e-6, "散る範囲からは出ない")
	# 撃つのをやめる
	var after: Array[int] = []
	for i: int in 6:
		_wait(0.12)
		after.append(Spread.pellets(_shooter.weapon.heat))
	assert_eq(after[0], 9, "少しの間は広がったまま")
	assert_eq(after[-1], 1, "撃ち始めの1発に戻る")
	assert_true(after.any(func(n: int) -> bool: return n > 1 and n < 9), "一度にではなく、しだいに戻る: %s" % [after])
	assert_eq((_shoot(15.0, 1.2)[0] as GameEvent).more.size(), 0)


## 狙った向きから、いちばん離れて飛んだ弾の角度。
func _widest(shot: GameEvent, pitch: float) -> float:
	var aim: PackedFloat64Array = BodyPhysics.look_dir(-PI / 2.0, pitch)
	var most: float = 0.0
	for to: PackedFloat64Array in [shot.to] + shot.more:
		var x: float = to[0] - shot.from[0]
		var y: float = to[1] - shot.from[1]
		var z: float = to[2] - shot.from[2]
		most = maxf(most, acos(minf(1.0, (x * aim[0] + y * aim[1] + z * aim[2]) / sqrt(x * x + y * y + z * z))))
	return most


## 弾が何発でも、どの距離でも、頭でも胴でも、全部当たれば弾が1発だけのときと同じ。端数も失わず、増えもしない。
func test_全部当たったときの威力の合計は_1発のときと同じ() -> void:
	Tuning.apply({"Rules.SPREAD_MAX": 0.0}) # 全部が同じ所に当たるようにする
	for far: float in [2.0, 10.0, 20.0, 30.0, 41.0]:
		_place(far)
		for row: Array in [[0.9, false], [1.5, true]]:
			for pellets: int in range(1, 10):
				_shooter.weapon.refill()
				_shooter.weapon.heat = (pellets - 1) / 8.0
				var hit: GameEvent = _shoot(far, row[0])[1]
				var body: BodyPhysics.PlayerHit = BodyPhysics.ray_player(PackedFloat64Array([_shooter.x, Rules.EYE, -18.0]), BodyPhysics.look_dir(-PI / 2.0, atan2(float(row[0]) - Rules.EYE, far)), _target.x, 0.0, -18.0, 0.0)
				assert_eq([hit.hits, hit.head, hit.amount], [pellets, row[1], Rules.bullet_damage(row[1], body.dist, false)], "%s m 先に %d 発" % [far, pellets])
				assert_eq(_target.hp, Rules.MAX_HP * 10 - hit.amount)


func test_目の前なら_散っても全部当たり_威力は今までの1発分() -> void:
	_place(2.0)
	_shooter.weapon.heat = 1.0
	var hit: GameEvent = _shoot(2.0, 0.9)[1]
	assert_eq([hit.hits, hit.amount], [9, 25])


func test_頭と胴の差と_距離の減りは_弾ごとに効く() -> void:
	assert_eq(Rules.shared_damage(25 * 5 + 50 * 4, 9), 36)
	assert_eq(Rules.shared_damage(25, 9), 3, "9発のうち胴に1発")
	_place(12.0)
	var mixed: int = 0
	var missed: int = 0
	for i: int in 30:
		_shooter.weapon.refill()
		_shooter.weapon.heat = 1.0
		var events: Array[GameEvent] = _shoot(12.0, 1.35)
		var sum: int = 0
		var hits: int = 0
		var heads: int = 0
		for to: PackedFloat64Array in [events[0].to] + events[0].more:
			if absf(to[0] - _target.x) > Rules.RADIUS + 1e-6: # 壁や床に当たった弾
				continue
			var head: bool = to[1] > Rules.NECK
			sum += Rules.bullet_damage(head, sqrt((to[0] - _shooter.x) ** 2 + (to[1] - Rules.EYE) ** 2 + (to[2] + 18.0) ** 2), false)
			hits += 1
			heads += int(head)
		missed += int(hits < 9)
		mixed += int(heads > 0 and heads < hits)
		assert_eq([events[1].hits, events[1].amount, events[1].head], [hits, roundi(sum / 9.0), heads * 2 >= hits])
		assert_lte(events[1].amount, Rules.HEAD_DAMAGE)
	assert_gt(mixed, 5, "頭と胴の両方に当たった射撃も見ている")
	assert_gt(missed, 5, "外れた弾のある射撃も見ている")


func test_何人かに当たると_それぞれに当たった弾の分だけ減る() -> void:
	var other: Fighter = _world.add("隣")
	_place(10.0)
	_target.z = -18.35
	other.x = _target.x
	other.y = 0.0
	other.z = -17.55
	_shooter.weapon.heat = 1.0
	_world.take_events()
	_world.fire(_shooter, -PI / 2.0, atan2(-0.7, 10.0), _world.time, false)
	var events: Array[GameEvent] = _world.take_events()
	var hits: Array[GameEvent] = events.filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.HIT)
	assert_eq(hits.size(), 2, "知らせは1人に1つ")
	assert_lte(hits[0].hits + hits[1].hits, 9)
	assert_lte(hits[0].amount + hits[1].amount, Rules.BODY_DAMAGE + 1, "2人に分かれても、丸めの分しか増えない")


## 撃ち続けて広がった直後でも、覗いて撃てば今までどおりの1発。
func test_スコープの一発は_弾が増えず_威力も変わらない() -> void:
	_place(2.0)
	_shooter.weapon.heat = 1.0
	_shooter.weapon.ammo = 7
	var events: Array[GameEvent] = _shoot(2.0, 0.9, true)
	assert_eq([events[0].more.size(), events[0].bullets, events[0].scoped], [0, 7, true])
	assert_eq([events[1].hits, events[1].amount], [1, 7 * Rules.SCOPED_BODY_DAMAGE])


func test_ボットも_続けて撃つほど弾が増える() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(3))
	world.bot_level = BotStrength.Level.STRONG
	world.bots_use_skills = false
	var me: Fighter = world.add("人")
	var bot: Fighter = world.add("ボット", true)
	for pair: Array in [[me, -5.0], [bot, 5.0]]:
		(pair[0] as Fighter).x = pair[1]
		(pair[0] as Fighter).z = -18.0
	var most: int = 0
	for frame: int in 900:
		me.hp = Rules.MAX_HP
		world.update(DT)
		for e: GameEvent in world.take_events():
			if e.kind == GameEvent.Kind.SHOT:
				assert_eq(e.more.size() + 1, Spread.pellets(bot.weapon.shot_heat))
				most = maxi(most, e.more.size() + 1)
	assert_gt(most, 3)


# ---- 画面 ----

func test_左クリックを押し続けると_弾の線が増え_離すと戻る() -> void:
	var session: SoloSession = SoloSession.new("自分", 0, SeededRandom.new(1))
	_play = Play.new(session)
	var shots: Array[GameEvent] = []
	_play.event_happened.connect(func(e: GameEvent) -> void:
		if e.kind == GameEvent.Kind.SHOT:
			shots.append(e))
	var time: float = DT
	_play.tick(DT, time) # 出てくるのを待つ。前から押していたボタンでは撃たない
	_play.controls.firing = true
	for i: int in 100:
		time += DT
		_play.tick(DT, time)
	_play.controls.firing = false
	assert_gt(shots.size(), 7, "押したままで連射する")
	for i: int in shots.size():
		assert_eq(shots[i].more.size(), mini(i, 8), "%d 回目" % (i + 1))
	for i: int in 50:
		time += DT
		_play.tick(DT, time)
	assert_eq(Spread.pellets(_play.weapon.heat), 1)


func test_弾の線は_弾の数だけ引く() -> void:
	var view: ArenaView = ArenaView.new()
	add_child_autofree(view)
	for count: int in [1, 4, 9]:
		var shot: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
		shot.from = PackedFloat64Array([0.0, 1.0, 0.0])
		shot.to = PackedFloat64Array([0.0, 1.0, 9.0])
		for i: int in count - 1:
			shot.more.append(PackedFloat64Array([float(i + 1), 1.0, 9.0]))
		view.add_tracer(shot, false)
		var points: PackedVector3Array = view._tracers[-1].node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		assert_eq(points.size(), count * 2)
		assert_eq(points[-1], Vector3(count - 1, 1.0, 9.0))


func test_当たった表示は_2発以上なら弾の数も出す() -> void:
	var hud: Hud = Hud.new()
	add_child_autofree(hud)
	hud.flash_hit(false, 25)
	assert_eq(hud._hit.text, "×\n25")
	hud.flash_hit(false, 17, 6)
	assert_eq(hud._hit.text, "×\n17\n6発")


# ---- 知らせの形 ----

func test_増えた弾と当たった数が_参加者に届く() -> void:
	_place(5.0)
	_shooter.weapon.heat = 1.0
	var events: Array[GameEvent] = _shoot(5.0, 1.2)
	var sent: Dictionary = JSON.parse_string(JSON.stringify(Wire.unpack(JSON.parse_string(JSON.stringify(Wire.pack(Wire.state_of_match(_world.snapshot(), events)))))))
	var shot: GameEvent = Wire.to_event(sent.events[0])
	assert_eq(shot.more.size(), 8)
	for i: int in 8:
		for axis: int in 3:
			assert_almost_eq(shot.more[i][axis], events[0].more[i][axis], 0.0051, "1cm 単位で届く")
	var hit: GameEvent = Wire.to_event(sent.events[1])
	assert_eq([hit.hits, hit.amount, hit.head], [events[1].hits, events[1].amount, events[1].head])
	for bad: Variant in [null, 1.0, [1.0], [1.0, 2.0, 3.0, 4.0], [1.0, 2.0, "3"], [[1.0, 2.0, 3.0]]]:
		assert_null(Wire.to_event((sent.events[0] as Dictionary).merged({"more": bad}, true)), str(bad))
	for bad: Variant in [null, 0.0, 1.5, "2"]:
		assert_null(Wire.to_event((sent.events[1] as Dictionary).merged({"hits": bad}, true)), str(bad))


func test_1発だけなら_知らせの形は今までと同じ() -> void:
	_place(5.0)
	var events: Array[GameEvent] = _shoot(5.0, 1.2)
	assert_does_not_have(Wire.from_event(events[0]), "more")
	assert_does_not_have(Wire.from_event(events[1]), "hits")

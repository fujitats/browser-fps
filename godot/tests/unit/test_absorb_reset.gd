extends GutTest
## 能力の待ち時間は、相手を倒しても消えず、倒された人の体を吸収するとすべて消える決まり。画面の表示は test_play.gd、オンラインの同期は test_online.gd で確かめる。

const WAIT: float = 9.0

var _world: GameWorld
var _me: Fighter
var _bot: Fighter


func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(5))
	_me = _world.add("自分")
	_bot = _world.add("ボット1", true)


## 能力をどれも使った直後にする。
func _use_all(p: Fighter) -> void:
	p.skill_ready_at = _world.time + WAIT
	if p.bot:
		p.brain._moves._body.blink_wait = Rules.BLINK_INTERVAL
		p.brain._moves._body.slide_wait = Rules.SLIDE_INTERVAL


func _is_ready(p: Fighter) -> bool:
	return p.skill_ready_at <= _world.time and (not p.bot or (p.brain._moves.can_blink and p.brain._moves.can_slide))


## どの能力も、まだ使えないままか。
func _is_waiting(p: Fighter) -> bool:
	return p.skill_ready_at > _world.time and (not p.bot or not (p.brain._moves.can_blink or p.brain._moves.can_slide))


func _clone_of(owner: Fighter) -> Fighter:
	_world._add_clone(owner, owner)
	return _world.clones_of(owner.id)[-1]


## 待ち時間が消えたと知らされた人の番号。
func _told() -> Array[int]:
	var told: Array[int] = []
	for e: GameEvent in _world.take_events():
		if e.kind == GameEvent.Kind.SCAN:
			assert_eq([e.wait, e.accepted], [0.0, false])
			told.append(e.only)
	return told


## p の足元に、すぐ吸収できる体を置いて、1回進める。
func _feed(p: Fighter) -> void:
	_world.corpses.leave(p)
	_world.corpses.all[-1].age = Corpse.READY
	_world.take_events()
	_world.update(1.0 / 60.0)


func test_人でもボットでも_人_ボット_分身を倒しても_消えない() -> void:
	for killer_is_bot: bool in [false, true]:
		for target: String in ["人", "ボット", "分身"]:
			for by_clone: bool in [false, true]:
				before_each()
				var owner: Fighter = _bot if killer_is_bot else _me
				var killer: Fighter = _clone_of(owner) if by_clone else owner
				var victim: Fighter = _world.add("相手", target != "人")
				if target == "分身":
					victim = _clone_of(victim)
				var label: String = "%s が %s を倒す" % [killer.name, target]
				for p: Fighter in _world.players.values():
					_use_all(p)
				_world.take_events()
				_world._damage(killer, victim, false, Rules.MAX_HP)
				assert_false(victim.alive, label)
				assert_eq(_told(), [] as Array[int], label)
				for p: Fighter in _world.players.values():
					assert_true(_is_waiting(p), "%s: %s" % [label, p.name])


func test_人でもボットでも_体を吸収すると_その人だけ消える() -> void:
	for taker_is_bot: bool in [false, true]:
		before_each()
		var taker: Fighter = _bot if taker_is_bot else _me
		taker.hp = 10
		for p: Fighter in _world.players.values():
			_use_all(p)
		_feed(taker)
		assert_eq(_world.corpses.all.size(), 0, taker.name)
		assert_eq(taker.hp, 10 + Corpse.HEAL, taker.name)
		assert_eq(_told(), [taker.id] as Array[int], taker.name + ": 吸収した人にだけ知らせる")
		for p: Fighter in _world.players.values():
			assert_true(_is_ready(p) if p == taker else _is_waiting(p), "%s が吸収: %s" % [taker.name, p.name])


func test_体力も弾も満タンなら_スキルの待ち時間があるときだけ吸収する() -> void:
	_feed(_me)
	assert_eq(_world.corpses.all.size(), 1, "戻るものがなければ、体は残る")
	_me.skill_ready_at = _world.time + WAIT
	_world.update(1.0 / 60.0)
	assert_eq(_world.corpses.all.size(), 0)
	assert_eq(_me.skill_ready_at, 0.0)


## 待ち時間は1つ目で消えるので、2つ目は、体力がまだ足りないときだけ吸収する。
func test_体が重なっていても_スキルの待ち時間のために使うのは1つだけ() -> void:
	for taker_is_bot: bool in [false, true]:
		for row: Array in [[Rules.MAX_HP, 1], [10, 0]]: # [体力, 残る体の数]
			before_each()
			var taker: Fighter = _bot if taker_is_bot else _me
			var label: String = "%s、体力 %d" % [taker.name, row[0]]
			taker.hp = row[0]
			_use_all(taker)
			for i: int in 2:
				_world.corpses.leave(taker)
				_world.corpses.all[-1].age = Corpse.READY
			_world.take_events()
			_world.update(1.0 / 60.0)
			var absorbed: Array[GameEvent] = _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.ABSORB)
			assert_eq(_world.corpses.all.size(), row[1], label)
			assert_eq(absorbed.size(), 2 - (row[1] as int), label)
			assert_true(_is_ready(taker), label)
			_world.update(1.0 / 60.0)
			assert_eq(_world.corpses.all.size(), row[1], label + ": 次の更新でも使わない")


func test_版の印がある() -> void:
	assert_has(WireVersion.marks(), "absorbskills")

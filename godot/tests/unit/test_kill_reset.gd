extends GutTest
## 自分で相手を倒すと、能力の待ち時間がすべて消える決まり。画面の表示は test_play.gd、オンラインの同期は test_online.gd で確かめる。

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
	p.scan_ready_at = _world.time + WAIT
	if p.bot:
		p.brain._moves._body.blink_wait = Rules.BLINK_INTERVAL
		p.brain._moves._body.slide_wait = Rules.SLIDE_INTERVAL


func _is_ready(p: Fighter) -> bool:
	return p.scan_ready_at <= _world.time and (not p.bot or (p.brain._moves.can_blink and p.brain._moves.can_slide))


## どの能力も、まだ使えないままか。
func _is_waiting(p: Fighter) -> bool:
	return p.scan_ready_at > _world.time and (not p.bot or not (p.brain._moves.can_blink or p.brain._moves.can_slide))


func _clone_of(owner: Fighter) -> Fighter:
	_world._add_clone(owner, Pose.of(owner, 0.0, 0.0, 1))
	var clone: Fighter = _world.clones_of(owner.id)[-1]
	clone.guard_until = 0.0
	return clone


## by が target に amount のダメージを与え、待ち時間の知らせを受けた人の番号を返す。
func _hit(by: Fighter, target: Fighter, amount: int = Rules.MAX_HP) -> Array[int]:
	_world.take_events()
	_world._damage(by, target, false, amount)
	var told: Array[int] = []
	for e: GameEvent in _world.take_events():
		if e.kind == GameEvent.Kind.SCAN:
			assert_eq([e.wait, e.accepted], [0.0, false])
			told.append(e.only)
	return told


func test_人でもボットでも_人_ボット_分身を倒すと消える() -> void:
	for killer_is_bot: bool in [false, true]:
		for target: String in ["人", "ボット", "分身"]:
			before_each()
			var killer: Fighter = _bot if killer_is_bot else _me
			var victim: Fighter = _world.add("相手", target != "人")
			if target == "分身":
				victim = _clone_of(victim)
			var label: String = "%s が %s を倒す" % [killer.name, target]
			for p: Fighter in _world.players.values():
				_use_all(p)
			assert_eq(_hit(killer, victim, 1), [] as Array[int], label)
			assert_true(_is_waiting(killer), label + ": 当てただけでは消えない")
			assert_eq(_hit(killer, victim), [killer.id] as Array[int], label + ": 倒した人にだけ知らせる")
			assert_false(victim.alive, label)
			for p: Fighter in _world.players.values():
				assert_true(_is_ready(p) if p == killer else _is_waiting(p), "%s: %s" % [label, p.name])


func test_分身が倒しても_持ち主の待ち時間は変わらない() -> void:
	for owner_is_bot: bool in [false, true]:
		before_each()
		var owner: Fighter = _bot if owner_is_bot else _me
		var clone: Fighter = _clone_of(owner)
		_use_all(owner)
		_use_all(clone)
		assert_eq(_hit(clone, _world.add("相手")), [clone.id] as Array[int], owner.name)
		assert_eq(owner.kills, 1, "得点は今までどおり持ち主に付く")
		assert_true(_is_waiting(owner), owner.name)
		assert_true(_is_ready(clone), owner.name)

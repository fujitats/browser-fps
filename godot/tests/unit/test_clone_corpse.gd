extends GutTest
## 分身も倒されると体が残り、本人の体と同じ決まりで吸収できること。体の決まりそのものは test_corpse.gd で見る。

const DT: float = 1.0 / 60.0
## 広く空いた所
const X: float = 0.0
const Z: float = -18.0

var _world: GameWorld
var _me: Fighter
var _foe: Fighter
var _clone: Fighter


## 相手を倒して出た分身のうち1体を残し、相手の体は片付けておく。
func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(1))
	_me = _world.add("自分")
	_foe = _world.add("相手")
	_put(_me, 10.0)
	_kill(_foe)
	_foe.respawn_at = INF
	_world.update(DT)
	_clone = _world.clones_of(_foe.id)[0]
	for other: Fighter in _world.clones_of(_foe.id).slice(1):
		_world.players.erase(other.id)
	_put(_clone, 0.0)
	_world.corpses.clear()
	_world.take_events()


## 残る体から far m 離れた所に立たせる。
func _put(p: Fighter, far: float) -> void:
	p.x = X + far
	p.y = 0.0
	p.z = Z


func _kill(target: Fighter) -> void:
	target.guard_until = 0.0
	_world._damage(_me, target, false, Rules.MAX_HP)


func _go(seconds: float) -> void:
	for i: int in ceili(seconds / DT):
		_world.update(DT)


func _absorbs() -> Array[GameEvent]:
	return _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.ABSORB)


func test_分身が倒されると_その場に分身の体が残り_時間で消える() -> void:
	_kill(_clone)
	_world.update(DT)
	assert_eq(_world.corpses.all.size(), 1)
	var corpse: Corpse = _world.corpses.all[0]
	assert_eq([corpse.x, corpse.z, corpse.color, corpse.skin], [X, Z, _foe.color, _foe.skin])
	assert_eq(_world.clones_of(_foe.id).size(), 0, "分身そのものは消える")
	_go(Corpse.SECONDS - 0.1)
	assert_eq(_world.corpses.all.size(), 1)
	_go(0.2)
	assert_eq(_world.corpses.all.size(), 0)


func test_触れると体力が戻って弾が満タンになり_1回だけ() -> void:
	_kill(_clone)
	_me.hp = 10
	_me.weapon.ammo = 3
	_put(_me, 0.5)
	_go(Corpse.READY - 0.1)
	assert_eq(_me.hp, 10, "倒れきるまでは吸収できない")
	_go(1.0)
	assert_eq(_absorbs().map(func(e: GameEvent) -> Array: return [e.by, e.healed]), [[_me.id, Corpse.HEAL]])
	_world.refill(_me.id, _me.life)
	assert_eq([_me.hp, _me.weapon.ammo], [10 + Corpse.HEAL, Rules.MAGAZINE])
	assert_eq(_world.corpses.all.size(), 0)


func test_分身の体を吸収しても_スキルの待ち時間が消える() -> void:
	_kill(_clone)
	_go(Corpse.READY + 0.1)
	_me.skill_ready_at = _world.time + 9.0
	_world.take_events()
	_put(_me, 0.0)
	_world.update(DT)
	assert_eq(_world.corpses.all.size(), 0, "体力も弾も満タンでも、待ち時間があれば吸収する")
	assert_eq(_me.skill_ready_at, 0.0)
	var told: Array[GameEvent] = _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.SCAN)
	assert_eq(told.map(func(e: GameEvent) -> Array: return [e.only, e.wait]), [[_me.id, 0.0]], "吸収した人にだけ知らせる")


func test_持ち主も自分の分身の体を吸収できる() -> void:
	_kill(_clone)
	_world.respawn(_foe.id, _foe.life)
	_go(1.0)
	_foe.hp = 30
	_put(_foe, 0.0)
	_world.update(DT)
	assert_eq(_foe.hp, 30 + Corpse.HEAL)


func test_ほかの分身は吸収できない() -> void:
	_kill(_clone)
	_clone.alive = true
	_clone.hp = 10
	_world.corpses.all[0].age = Corpse.READY
	_world.corpses.update(DT, [_clone])
	assert_eq([_clone.hp, _world.corpses.all.size()], [10, 1])


func test_体力の減ったボットは_分身の体も吸収しに行く() -> void:
	var bot: Fighter = _world.add("ボット", true)
	_kill(_clone)
	_me.alive = false # 撃ち合いにしない
	_me.respawn_at = INF
	_put(bot, 8.0)
	bot.hp = 40
	bot.weapon.ammo = 5
	_go(4.0)
	assert_eq([bot.hp, bot.weapon.ammo], [40 + Corpse.HEAL, Rules.MAGAZINE])


func test_入れ替わりで消えた分身は_体を残さない() -> void:
	_world.respawn(_foe.id, _foe.life)
	_foe.alive = true
	_kill(_foe)
	_world.update(DT)
	assert_false(_world.players.has(_clone.id))
	assert_eq(_world.corpses.all.size(), 1, "残るのは本人の体だけ")


func test_体の線も輪も_本人の体と同じ淡い緑で_参加者にも届く() -> void:
	_kill(_clone)
	_world.corpses.leave(_foe)
	var read: Snapshot = Wire.to_snapshot(JSON.parse_string(JSON.stringify(Wire.from_snapshot(_world.snapshot()))))
	assert_eq(read.corpses.size(), 2)
	for c: Snapshot.CorpseView in read.corpses:
		var figure: CorpseFigure = autofree(CorpseFigure.new(c))
		var lines: Array[Node] = figure.find_children("*", "MeshInstance3D", true, false).filter(
			func(part: MeshInstance3D) -> bool: return part.material_override is ShaderMaterial)
		assert_gt(lines.size(), 0)
		for line: MeshInstance3D in lines:
			assert_eq((line.material_override as ShaderMaterial).get_shader_parameter("color"), Shapes.color(CorpseFigure.COLOR))
		assert_eq(Color(figure._ring_material.albedo_color, 1.0), Shapes.color(CorpseFigure.COLOR))
	assert_has(WireVersion.marks(), "clonecorpse")

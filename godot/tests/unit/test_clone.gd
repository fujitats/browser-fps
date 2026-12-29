extends GutTest
## 倒された人の分身のボット。オンラインでの見え方は test_online.gd、JS 版の計算との突き合わせは test_match.gd にある。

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


## 倒されて、分身が出たところまで。
func _clone_of(owner: Fighter, by: Fighter) -> Fighter:
	_kill(by, owner)
	_run(1)
	return _world.clones_of(owner.id)[-1]


func _shots(by: Fighter) -> int:
	return _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.SHOT and e.by == by.id).size()


func test_倒された場所に_持ち主と同じ色の分身が1体出る() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	assert_eq(_world.players.size(), 3)
	assert_eq([clone.x, clone.y, clone.z], [-5.0, 0.0, -18.0])
	assert_eq([clone.name, clone.color, clone.bot, clone.hp, clone.alive], ["自分の分身", _me.color, true, Rules.MAX_HP, true])
	assert_eq(_me.deaths, 1)
	assert_false(_me.alive)
	_run(181)
	assert_true(_me.alive, "本人は今までどおり3秒で復活する")


func test_ボットが倒されても_分身は出ない() -> void:
	var bot: Fighter = _world.add("ボット1", true)
	_kill(_me, bot)
	_run(2)
	assert_eq(_world.players.size(), 3)
	assert_eq(_me.kills, 1)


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
	_world.take_events()
	_run(180)
	assert_gt(_shots(clone), 0)


func test_分身は1人1体まで() -> void:
	var first: Fighter = _clone_of(_me, _foe)
	for i: int in 3:
		_world.respawn(_me.id, _me.life)
		_me.guard_until = 0.0
		var next: Fighter = _clone_of(_me, _foe)
		assert_eq(_world.clones_of(_me.id), [next] as Array[Fighter])
		assert_ne(next.id, first.id, "古い分身を消して、新しい分身を出す")
	assert_eq(_foe.kills, 4, "入れ替わりで消えた分身は、だれの得点にもならない")
	_world._add_clone(_foe, Pose.of(_foe, 0.0, 0.0, 1))
	assert_eq(_world.players.size(), 4, "ほかの人の分身は消さない")


func test_持ち主が抜けると分身も消え_倒された直後に抜けても出ない() -> void:
	_clone_of(_me, _foe)
	_world.remove(_me.id)
	assert_eq(_world.players.keys(), [_foe.id])
	_me = _world.add("自分")
	_kill(_foe, _me)
	_world.remove(_me.id)
	_run(2)
	assert_eq(_world.players.keys(), [_foe.id])


## 立てない高さの通路でしゃがんで倒されても、天井の上に飛び出さず、抜けて立つ。
func test_低い通路と空中でも_その場所に出る() -> void:
	var low: Vector2 = _low_spot()
	_put(_me, low.x, low.y)
	_me.crouch = 1.0
	var clone: Fighter = _clone_of(_me, _foe)
	assert_eq(clone.crouch, 1.0)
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
	assert_almost_eq(clone.y, 3.0, 0.01)
	_run(60)
	assert_eq(clone.y, 0.0, "空中に残らず落ちる")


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
	var idle: BotStrength = BotStrength.new(0.0, 0.5, 0.0) # 撃たないボット
	var bot: Fighter = _world.add("ボット1", true, idle)
	_put(bot, 0.0)
	var clone: Fighter = _clone_of(_me, _foe)
	var medium: BotStrength = BotStrength.medium()
	assert_eq([clone.strength.aim_error, clone.strength.reaction, clone.strength.fire_rate], [medium.aim_error, medium.reaction, medium.fire_rate])
	_world.take_events()
	_run(180)
	var shooters: Array = _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.SHOT).map(func(e: GameEvent) -> int: return e.by)
	assert_has(shooters, clone.id)
	assert_does_not_have(shooters, bot.id, "渡した強さが効く")


func test_分身は_持ち主の色を残して透け_見分けられる() -> void:
	_clone_of(_me, _foe)
	var players: Array[Snapshot.PlayerView] = _world.snapshot().players
	players[0].alive = true
	var owner: Avatar = autofree(Avatar.new(players[0]))
	var clone: Avatar = autofree(Avatar.new(players[2]))
	owner.show_state(players[0])
	clone.show_state(players[2])
	for i: int in owner._materials.size():
		assert_eq(owner._materials[i].albedo_color.a, 1.0)
		assert_almost_eq(clone._materials[i].albedo_color.a, Clone.OPACITY, 1e-4)
		assert_ne(clone._materials[i].transparency, BaseMaterial3D.TRANSPARENCY_DISABLED)
	var apart: float = absf(clone._materials[0].albedo_color.h - owner._materials[0].albedo_color.h)
	assert_lt(minf(apart, 1.0 - apart), 0.12, "胴の色合いは持ち主に近い") # 色合いは輪になっている


func test_自分の分身が視点に重なる間は描かない() -> void:
	var clone: Fighter = _clone_of(_me, _foe)
	var arena: ArenaView = ArenaView.new()
	add_child_autofree(arena)
	arena._camera.position = Vector3(_me.x, 0.4, _me.z)
	for row: Array in [[_me.id, 0.0, 0.0, false], [_me.id, 1.4, 0.0, false], [_me.id, 1.6, 0.0, true], [_foe.id, 0.0, 0.0, true], [_me.id, 0.0, 3.3, true], [_me.id, 0.0, -3.3, true]]:
		clone.x = _me.x + row[1]
		clone.y = row[2] # 上の階と下の階なら見える
		arena.show_players(_world.snapshot().players, row[0])
		assert_eq(arena._avatars[clone.id].visible, row[3], "%s の画面で横 %s m、高さ %s m" % [row[0], row[1], row[2]])
	arena.clear()


func test_分身を倒した音は_ほかの音と違う() -> void:
	var recorder: SoundRecorder = autofree(SoundRecorder.new())
	var ears: Soundscape = Soundscape.new(recorder)
	var mine: Fighter = _clone_of(_me, _foe)
	_world.take_events()
	_kill(_foe, mine)
	for e: GameEvent in _world.take_events():
		ears.event(e, _foe.id, 0.0)
	assert_eq(recorder.names, "hit cloneKill")
	var made: Dictionary[String, bool] = {}
	for sound: SoundCue.Name in SoundCue.Name.values():
		made[SoundRecipes.make(SoundCue.new(sound)).contents()] = true
	assert_eq(made.size(), SoundCue.Name.size(), "中身が同じ音はない")

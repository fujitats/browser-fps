extends GutTest
## 倒した瞬間に出る、入った点と、懸賞金のかかった1位を倒したときの演出。

const DT: float = 1.0 / 60.0

var _world: GameWorld
var _me: Fighter
var _foe: Fighter


func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(1))
	_me = _world.add("自分")
	_foe = _world.add("相手")
	_world.add("もう1人")


## by が target を倒したときの知らせ。
func _kill(by: Fighter, target: Fighter) -> GameEvent:
	target.guard_until = 0.0
	_world.take_events()
	_world._damage(by, target, false, Rules.MAX_HP)
	return _world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.KILL)[0]


func test_知らせの点は_実際に増えた点と同じ() -> void:
	var before: int = _me.round_points()
	var plain: GameEvent = _kill(_me, _foe)
	assert_eq([plain.gained, plain.bounty], [10, false])
	assert_eq(_me.round_points() - before, plain.gained)
	_world.update(DT)
	before = _me.round_points()
	var clone: GameEvent = _kill(_me, _world.clones_of(_foe.id)[0])
	assert_eq([clone.gained, clone.bounty], [1, false])
	assert_eq(_me.round_points() - before, clone.gained)
	_foe.alive = true
	_foe.kills = 9
	before = _me.round_points()
	var wanted: GameEvent = _kill(_me, _foe)
	assert_eq([wanted.gained, wanted.bounty], [15, true])
	assert_eq(_me.round_points() - before, wanted.gained)


func test_自分の分身を倒しても_点は出ない() -> void:
	_kill(_foe, _me)
	_world.update(DT)
	_me.alive = true
	var before: int = _me.round_points()
	assert_eq(_kill(_me, _world.clones_of(_me.id)[0]).gained, 0)
	assert_eq(_me.round_points(), before)


func test_点と懸賞金は_部屋の人にも届く() -> void:
	for row: Array in [[10, false], [15, true], [1, false], [0, false]]:
		var e: GameEvent = GameEvent.new(GameEvent.Kind.KILL)
		e.by = 1
		e.target = 2
		e.gained = row[0]
		e.bounty = row[1]
		var sent: Dictionary = JSON.parse_string(JSON.stringify(Wire.from_event(e)))
		var got: GameEvent = Wire.to_event(sent)
		assert_eq([got.gained, got.bounty], row)
		for broken: Variant in [-5, 1.5, "15", null]:
			assert_null(Wire.to_event(sent.merged({"gained": broken}, true)), "読めない点 %s" % broken)


func test_点の文字() -> void:
	assert_eq([10, 15, 1, 25].map(Points.gain_text), ["+1", "+1.5", "+0.1", "+2.5"])


func test_懸賞金の見た目は_どの段階よりも派手() -> void:
	var wanted: KillStyle = KillStyle.of(false, 1, true)
	var top: KillStyle = KillStyle.of(false, KillStreak.STAGES)
	for field: String in ["drops", "speed", "stains", "stain_size", "blast", "mark", "rays", "glow", "roll", "zoom", "rings", "seconds"]:
		assert_gt(wanted.get(field), top.get(field), field)
	assert_same(KillStyle.of(false, 4, true), wanted, "続けた数によらない")


func _loudness(cue: SoundCue) -> float:
	var spec: SoundSpec = SoundRecipes.make(cue)
	var power: float = 0.0
	var x: PackedFloat32Array = SoundSynth.render(spec.layers).slice(0, SoundSynth.RATE / 2)
	for v: float in x:
		power += v * v
	return sqrt(power / x.size()) * spec.volume


func test_懸賞金の音は_どの段階よりも大きく厚いが_耳に痛いほどではない() -> void:
	var wanted: SoundCue = SoundCue.new(SoundCue.Name.KILL)
	wanted.bounty = true
	var top: SoundCue = SoundCue.new(SoundCue.Name.KILL)
	top.stage = KillStreak.STAGES
	assert_gt(_loudness(wanted), _loudness(top) * 1.1)
	assert_lt(_loudness(wanted), _loudness(SoundCue.new(SoundCue.Name.HEAVY_SHOT)) * 1.5)
	assert_gt(SoundRecipes.make(wanted).layers.size(), SoundRecipes.make(top).layers.size())


func test_点は続けた数と同じ長さだけ出て_点がなければ出ない() -> void:
	var mark: KillMark = add_child_autofree(KillMark.new())
	mark.strike(KillStyle.of(false, 1), 1, 10)
	mark.update(KillMark.COUNT_SECONDS - 0.01)
	assert_true(mark.is_shown())
	mark.update(0.02)
	assert_false(mark.is_shown())
	mark.strike(KillStyle.of(false, 1), 1, 0)
	mark.update(KillStyle.of(false, 1).seconds + 0.01)
	assert_false(mark.is_shown())


class CueKeeper extends Sounds:
	var cues: Array[SoundCue] = []

	func play(cue: SoundCue) -> SoundMixer.Voice:
		cues.append(cue)
		return null


func _start() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false)
	main._joining = SoloSession.new("自分", 1, SeededRandom.new(1))
	main._on_entered()
	main.play.tick(DT, Main._now())
	return main


## 自分の一射で、並べた [入った点, 懸賞金か] の人たちを倒した知らせを、描く間を置かずに届ける。
func _shoot(main: Main, kills: Array) -> Array:
	var shot: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	shot.by = main.play.session.my_id
	shot.from = PackedFloat64Array([0.0, 1.6, 0.0])
	shot.to = PackedFloat64Array([0.0, 1.6, -5.0])
	main.play._on_event(shot)
	for row: Array in kills:
		var kill: GameEvent = GameEvent.new(GameEvent.Kind.KILL)
		kill.by = shot.by
		kill.target = 99
		kill.gained = row[0]
		kill.bounty = row[1]
		main.play._on_event(kill)
	var mark: KillMark = main.hud.kill_mark
	return [mark._gained, mark._style == KillStyle.of(false, 1, true), mark._count]


func test_点と演出は一射ごとにまとめ_描く前に次の一射が届いても混ざらない() -> void:
	var main: Main = _start()
	assert_eq(_shoot(main, [[15, true]]), [15, true, 1])
	assert_eq(_shoot(main, [[10, false]]), [10, false, 2], "描く間を置かずに届いた、別の一射")
	assert_eq(_shoot(main, [[15, true], [10, false]]), [25, true, 4], "一射で2人なら合計")
	assert_eq(_shoot(main, [[10, false], [15, true]]), [25, true, 6], "倒れた順によらない")
	assert_eq(_shoot(main, [[1, false]]), [1, false, 7])
	assert_eq(_shoot(main, []), [1, false, 7], "外した一射では、前の表示を変えない")
	main.leave()


## 線がピンク寄りの人たちと、表に的の印がある人たちの名前。
func _wanted_names(main: Main) -> Array:
	var pink: Array = []
	for p: Snapshot.PlayerView in main.play.buffer.latest().players:
		if main.arena._avatars.has(p.id) and main.arena._avatars[p.id]._wanted:
			pink.append(p.name)
	var marked: Array = []
	var cells: Array = main.hud._scores.get_children()
	for i: int in cells.size():
		if cells[i].get_children().any(func(node: Node) -> bool: return node is BountyMark):
			marked.append(cells[i - i % Hud.SCORE_COLUMNS].text.lstrip("　 ")) # 前の空きは、顔の分
	return [pink, marked]


## 位置は 0.1 秒前を映すので、得点が変わった直後は、映している人の得点が古い。
func test_得点が変わった直後も_輪郭の線と得点の表が同じ人を指す() -> void:
	var main: Main = _start()
	var world: GameWorld = (main.play.session as SoloSession)._world
	world.add("相手")
	world.add("もう1人")
	var names: Array = world.players.values().slice(-2).map(func(p: Fighter) -> String: return p.name)
	for row: Array in [[[1, 0], [1, 1], []], [[0, 0], [1, 0], [names[0]]], [[2, 1], [2, 3], [names[1]]]]: # [前の撃破, 今の撃破, 今かかっている人]
		main.play.buffer.forget()
		var now: float = Main._now()
		for i: int in 2:
			var snapshot: Snapshot = world.snapshot()
			snapshot.time = now + i * 0.05
			for n: int in 2:
				snapshot.players[-2 + n].kills = row[i][n]
				snapshot.players[-2 + n].x += i
			main.play.buffer.push(snapshot, now + i * 0.05)
		main._process(DT)
		var drawn: Snapshot.PlayerView = main.play.buffer.sample(Main._now())[-2]
		assert_eq(drawn.kills, row[0][0], "映しているのは、まだ前の状態")
		assert_eq(_wanted_names(main), [row[2], row[2]], "%s から %s" % [row[0], row[1]])
	main.leave()


## 実際の試合で倒して、画面と音に届くところまでを見る。
func test_懸賞金のかかった1位を倒すと_画面と音に届く() -> void:
	var main: Main = _start()
	var world: GameWorld = (main.play.session as SoloSession)._world
	var me: Fighter = world.players[main.play.session.my_id]
	var foe: Fighter = world.players.values()[1]
	foe.brain = null
	foe.bot = false
	foe.kills = 3
	foe.guard_until = 0.0
	var sounds: CueKeeper = autofree(CueKeeper.new())
	main.soundscape._sounds = sounds
	main.arena.show_players(world.snapshot().players, me.id)
	world._damage(me, foe, false, Rules.MAX_HP)
	main.play.tick(DT, Main._now())
	assert_same(main.hud.kill_mark._style, KillStyle.of(false, 1, true))
	assert_eq(main.hud.kill_mark._gained, 15)
	assert_eq(main.arena._bursts.size(), 1)
	assert_eq(sounds.cues.filter(func(cue: SoundCue) -> bool: return cue.name == SoundCue.Name.KILL).map(func(cue: SoundCue) -> bool: return cue.bounty), [true])
	main.leave()

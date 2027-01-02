extends GutTest
## 倒したときの演出。本人と分身を合わせ、倒されずに続けるほど段階が上がって頭打ちになり、倒されると戻る。金属の音は本人だけ。

const DT: float = 1.0 / 60.0
const ME: int = 1
const FOE: int = 2


func after_each() -> void:
	Arena.use(Arena.FIRST)


func _kill_event(by: int, target: int, clone: bool = false) -> GameEvent:
	var e: GameEvent = GameEvent.new(GameEvent.Kind.KILL)
	e.by = by
	e.target = target
	e.target_clone = clone
	return e


func test_本人と分身を続けて倒すと段階が上がって頭打ちになり_倒されると戻る() -> void:
	var streak: KillStreak = KillStreak.new()
	var stages: Array[int] = []
	for i: int in 8:
		streak.hear(_kill_event(ME, 5 if i % 2 == 0 else FOE, i % 2 == 0), ME)
		stages.append(streak.stage)
		streak.hear(_kill_event(3, FOE), ME)
		streak.hear(_kill_event(6, FOE), ME) # 自分の分身が倒した分は、自分が倒した数に入れない
	assert_eq(stages, [1, 2, 3, 4, 5, 5, 5, 5] as Array[int], "ほかの人と自分の分身の撃破では、増えも途切れもしない")
	assert_eq(streak.count, 8, "頭打ちの後も数は続く")
	streak.hear(_kill_event(FOE, ME), ME)
	assert_eq([streak.count, streak.stage], [0, 1])
	streak.hear(_kill_event(ME, FOE), ME)
	assert_eq(streak.stage, 1, "1人目からやり直し")


## 見た目の強さを並べたもの。
func _strength(style: KillStyle) -> Array[float]:
	return [style.drops, style.speed, style.stains, style.stain_size, style.blast, style.mark, style.glow, style.roll, style.zoom]


func test_見た目は_1人目の分身がいちばん弱く_段階ごとにすべて強くなる() -> void:
	var last: Array[float] = _strength(KillStyle.of(true, 1))
	for stage: int in range(1, KillStreak.STAGES + 1):
		var now: Array[float] = _strength(KillStyle.of(false, stage))
		for i: int in now.size():
			assert_gt(now[i], last[i], "段階 %d の %d 番目" % [stage, i])
		last = now
		if stage >= 2:
			assert_same(KillStyle.of(true, stage), KillStyle.of(false, stage), "2人目からは、分身でも同じ")
	assert_gt(KillStyle.of(false, 1).drops, KillStyle.of(true, 1).drops * 3, "本人は、1人目でもはっきり派手")
	assert_same(KillStyle.of(false, KillStreak.STAGES + 4), KillStyle.of(false, KillStreak.STAGES))


func _spec(clone: bool, stage: int, take: int = 0) -> SoundSpec:
	var cue: SoundCue = SoundCue.new(SoundCue.Name.CLONE_KILL if clone else SoundCue.Name.KILL)
	cue.stage = stage
	cue.take = take
	return SoundRecipes.make(cue)


## 初めの 0.5 秒の、平均の大きさ。
func _loudness(spec: SoundSpec) -> float:
	var x: PackedFloat32Array = SoundSynth.render(spec.layers).slice(0, SoundSynth.RATE / 2)
	var power: float = 0.0
	for v: float in x:
		power += v * v
	return sqrt(power / x.size()) * spec.volume


func _has_bat(spec: SoundSpec) -> bool:
	return spec.layers.any(func(layer: SoundSpec.Layer) -> bool: return layer.wave == SoundSpec.Wave.CLIP and int(layer.from) == SoundClips.Kind.BAT)


func test_音は_分身が小さく_段階ごとに高く厚く大きくなる() -> void:
	var loud: float = _loudness(_spec(true, 1))
	assert_gt(_loudness(_spec(false, 1)), loud * 2.0, "本人は分身の2倍より大きい")
	var clone_loud: float = 0.0
	var pitch: float = 0.0
	var layers: int = 0
	for stage: int in range(1, KillStreak.STAGES + 1):
		var spec: SoundSpec = _spec(false, stage)
		assert_true(_has_bat(spec))
		assert_gt(spec.pitch, pitch)
		assert_gt(_loudness(spec), loud, "段階 %d" % stage)
		assert_gte(spec.layers.size(), layers)
		pitch = spec.pitch
		loud = _loudness(spec)
		layers = spec.layers.size()
		var clone: SoundSpec = _spec(true, stage)
		assert_false(_has_bat(clone), "金属バットの響きは本人だけ")
		assert_eq(clone.pitch, pitch)
		assert_gt(_loudness(clone), clone_loud, "分身の段階 %d" % stage)
		clone_loud = _loudness(clone)
		assert_lt(clone_loud, loud, "同じ段階なら、本人のほうが大きい")
	assert_eq(_spec(false, KillStreak.STAGES + 3).contents(), _spec(false, KillStreak.STAGES).contents(), "頭打ち")
	assert_lt(loud, _loudness(SoundRecipes.make(SoundCue.new(SoundCue.Name.HEAVY_SHOT))) * 1.5, "耳に痛いほど大きくしない")
	assert_eq(_spec(false, 1).takes(), 3, "録音と同じように、鳴らすたびに替える")
	assert_ne(_spec(false, 1, 0).contents(), _spec(false, 1, 1).contents())


func _view(id: int, at: Vector3, owner: int = 0) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.owner = owner
	p.alive = true
	p.x = at.x
	p.y = at.y
	p.z = at.z
	return p


func test_血の跡は_床と壁の面からはみ出さず_時間で消える() -> void:
	seed(3)
	for number: int in Arena.COUNT:
		Arena.use(Arena.FIRST + number)
		for i: int in range(0, Arena.waypoints.size(), 3):
			var at: Vector3 = Vector3(Arena.waypoints[i], Arena.waypoints[i + 1] + 1.0, Arena.waypoints[i + 2])
			var stain: BloodStain = BloodStain.new(at, KillStyle.of(false, 5))
			assert_between(stain.count, 1, 16)
			var points: PackedVector3Array = stain.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for n: int in range(0, points.size(), 4):
				if not _on_face(points.slice(n, n + 4)):
					fail_test("マップ%d の %s で、面から外れた跡" % [Arena.number, at])
			assert_true(stain.advance(BloodStain.SECONDS - 0.1))
			assert_false(stain.advance(0.2))
			stain.free()


## 4つの角が、地面か、どれか1つの箱の同じ面の上にあるか。
func _on_face(corners: PackedVector3Array) -> bool:
	var box: AABB = AABB(corners[0], Vector3.ZERO)
	for corner: Vector3 in corners:
		box = box.expand(corner)
	if box.end.y < 0.02:
		return absf(box.position.x) <= Arena.HALF + 0.01 and absf(box.end.z) <= Arena.HALF + 0.01
	return Arena.boxes.any(func(b: MapBox) -> bool:
		var whole: AABB = AABB(Vector3(b.x0, b.y0, b.z0), Vector3(b.x1 - b.x0, b.y1 - b.y0, b.z1 - b.z0))
		return whole.grow(BloodStain.LIFT + 1e-3).encloses(box) and not whole.grow(-1e-3).intersects(box))


func test_爆発は相手の所で起き_数は増えすぎず_片付く() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	arena.show_players([_view(FOE, Vector3(3.0, 0.0, 4.0)), _view(5, Vector3(-3.0, 0.0, 4.0), FOE)], ME)
	arena.burst(99, KillStyle.of(false, 1))
	assert_eq(arena._bursts.size(), 0, "映っていない相手では何もしない")
	arena.burst(5, KillStyle.of(true, 1))
	arena.burst(FOE, KillStyle.of(false, 1))
	assert_eq(arena._bursts[1].position, Vector3(3.0, ArenaView.BURST_HEIGHT, 4.0))
	assert_gt(arena._stains[1].count, arena._stains[0].count, "本人のほうが血の跡が多い")
	for i: int in 30:
		arena.burst(FOE, KillStyle.of(false, 5))
		var total: int = 0
		for stain: BloodStain in arena._stains:
			total += stain.count
		assert_between(total, 1, BloodStain.MOST)
	arena._advance_bursts(KillBurst.SECONDS + KillStyle.HOLD)
	assert_eq(arena._bursts.size(), 0, "粒と光は1秒ほどで消える")
	assert_gt(arena._stains.size(), 0)
	arena._advance_bursts(BloodStain.SECONDS)
	assert_eq(arena._stains.size(), 0)
	arena.burst(FOE, KillStyle.of(false, 5))
	arena.clear()
	assert_eq(arena._bursts.size() + arena._stains.size(), 0, "マップが替わると消える")


## 実際に倒して、画面と音に届く強さを見る。
func test_倒した相手と続けた数が_画面と音に届く() -> void:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false)
	main._joining = SoloSession.new("自分", 1, SeededRandom.new(1))
	main._on_entered()
	main.play.tick(DT, Main._now())
	var world: GameWorld = (main.play.session as SoloSession)._world
	var me: Fighter = world.players[main.play.session.my_id]
	var foe: Fighter = world.players.values()[1]
	for p: Fighter in [me, foe]:
		p.bot = false
		p.brain = null
	var sounds: CueKeeper = autofree(CueKeeper.new())
	main.soundscape._sounds = sounds
	var seen: Array = []
	for victim: String in ["clone", "clone", "foe", "clone", "me", "foe"]:
		main.arena.clear()
		if victim == "clone":
			world._add_clone(foe, Body.new())
		var target: Fighter = world.players.values()[-1] if victim == "clone" else me if victim == "me" else foe
		target.brain = null
		target.bot = false
		target.guard_until = 0.0
		main.arena.show_players(world.snapshot().players, me.id)
		main.hud.kill_mark.clear()
		world._damage(foe if victim == "me" else me, target, false, Rules.MAX_HP)
		world._fallen.clear()
		main.play.tick(DT, Main._now())
		seen.append([main.hud.kill_mark._style if main.hud.kill_mark.is_shown() else null, main.hud.kill_mark._count, main.arena._bursts.size()])
		for p: Fighter in [me, foe]:
			if not p.alive:
				world.respawn(p.id, p.life)
			p.guard_until = 0.0
	var kills: Array = sounds.cues.map(func(cue: SoundCue) -> SoundCue.Name: return cue.name).filter(func(sound: SoundCue.Name) -> bool: return sound in [SoundCue.Name.KILL, SoundCue.Name.CLONE_KILL])
	assert_eq(seen[0], [KillStyle.of(true, 1), 1, 1], "分身")
	assert_eq(seen[1], [KillStyle.of(true, 2), 2, 1], "分身だけでも続く")
	assert_eq(seen[2], [KillStyle.of(false, 3), 3, 1], "本人と合わせて数える")
	assert_eq(seen[3], [KillStyle.of(true, 4), 4, 1])
	assert_eq(kills, [SoundCue.Name.CLONE_KILL, SoundCue.Name.CLONE_KILL, SoundCue.Name.KILL, SoundCue.Name.CLONE_KILL, SoundCue.Name.KILL], "金属の音は本人だけ")
	assert_null(seen[4][0], "倒されたときは出さない")
	assert_eq(seen[5], [KillStyle.of(false, 1), 1, 1], "倒された後は戻る")
	main.leave()


func test_音の頼みにも_段階が付く() -> void:
	var sounds: CueKeeper = autofree(CueKeeper.new())
	var ears: Soundscape = Soundscape.new(sounds)
	ears.event(_kill_event(ME, FOE), ME, 4)
	ears.event(_kill_event(3, FOE), ME, 4)
	assert_eq(sounds.cues.size(), 1, "ほかの人の撃破では鳴らない")
	ears.event(_kill_event(ME, 5, true), ME, 5)
	assert_eq(sounds.cues.map(func(cue: SoundCue) -> Array: return [cue.name, cue.stage]), [[SoundCue.Name.KILL, 4], [SoundCue.Name.CLONE_KILL, 5]])


class CueKeeper extends Sounds:
	var cues: Array[SoundCue] = []

	func play(cue: SoundCue) -> SoundMixer.Voice:
		cues.append(cue)
		return null


## 揺れは画面の中心を軸にした傾きだけ。狙いがずれたり、いつまでも揺れたりしない。
func test_揺れても_狙いの中心は動かず_すぐ止まる() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	arena.show_players([_view(FOE, Vector3(0.0, 0.0, -6.0))], ME)
	arena._place_camera(Vector3(1.0, 1.6, 2.0), 0.7, -0.2, arena.fov, 1.0)
	var aim: Vector3 = -arena._camera.basis.z
	arena.burst(FOE, KillStyle.of(false, 5))
	var most: float = 0.0
	for i: int in 24:
		arena._place_camera(Vector3(1.0, 1.6, 2.0), 0.7, -0.2, arena.fov, DT)
		arena._advance_bursts(DT)
		most = maxf(most, absf(arena._camera.rotation.z))
		assert_almost_eq((-arena._camera.basis.z).distance_to(aim), 0.0, 1e-5)
	assert_between(rad_to_deg(most), 0.3, 1.6)
	assert_lt(rad_to_deg(absf(arena._camera.rotation.z)), 0.05, "0.4秒で止まる")
	assert_almost_eq(arena._camera.fov, arena.fov, 0.1)


func test_照準の印は_半秒で消え_数は2人目から出る() -> void:
	var mark: KillMark = add_child_autofree(KillMark.new())
	assert_false(mark.is_shown())
	mark.strike(KillStyle.of(false, 1), 1)
	mark.update(KillStyle.of(false, 1).seconds - 0.01)
	assert_true(mark.is_shown())
	mark.update(0.02)
	assert_false(mark.is_shown())
	mark.strike(KillStyle.of(false, 2), 2)
	mark.update(KillStyle.of(false, 2).seconds + 0.1)
	assert_true(mark.is_shown(), "続けて倒した数は、少し長く出す")
	mark.update(KillMark.COUNT_SECONDS)
	assert_false(mark.is_shown())

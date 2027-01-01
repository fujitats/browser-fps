extends GutTest
## スキンごとの足音と銃声。全スキンに別々の音があり、大きさと届く距離は、いつもの姿と同じこと。銃の性能が同じことは test_skin.gd が確かめる。

const AT: Array[float] = [1.0, 2.0, 3.0]
## いつもの音との、大きさの違いの限り(dB)。こもっていない音と、遠さや壁でこもった音
const EVEN: float = 0.5
const EVEN_MUFFLED: float = 1.6


func _painted() -> Array:
	return range(Skins.PLAIN + 1, Skins.KEYS.size())


func _spec(sound: SoundCue.Name, skin: int, at: Array[float] = []) -> SoundSpec:
	var cue: SoundCue = SoundCue.new(sound, PackedFloat64Array(at))
	cue.skin = skin
	return SoundRecipes.make(cue)


func test_どのスキンにも_ほかと違う足音と銃声がある() -> void:
	for table: Dictionary in [SkinSounds.PITCHES, SkinSounds.ACCENTS, SkinSounds.LEVELS]:
		assert_eq(table.keys(), Array(Skins.KEYS.slice(Skins.PLAIN + 1)), "スキンを足したら、音も足す")
	for sound: SoundCue.Name in SkinSounds.STEPS + SkinSounds.SHOTS:
		assert_null(_spec(sound, Skins.PLAIN).accent, "いつもの姿は、いつもの音")
		var made: Dictionary[String, bool] = {}
		for skin: int in _painted():
			var spec: SoundSpec = _spec(sound, skin)
			assert_gt(spec.accent.layers.size(), 0, "%s %s" % [Skins.KEYS[skin], SoundRecorder.name_of(sound)])
			assert_ne(spec.pitch, 1.0)
			made[spec.accent.contents()] = true
		assert_eq(made.size(), _painted().size(), SoundRecorder.name_of(sound))


func test_足音と銃声のほかは_どのスキンでも同じ() -> void:
	for sound: SoundCue.Name in SoundCue.Name.values():
		if sound in SkinSounds.STEPS or sound in SkinSounds.SHOTS:
			continue
		for skin: int in _painted():
			var spec: SoundSpec = _spec(sound, skin, AT)
			var usual: SoundSpec = _spec(sound, Skins.PLAIN, AT)
			assert_eq([spec.contents(), spec.volume, spec.pitch, spec.accent], [usual.contents(), usual.volume, usual.pitch, null], SoundRecorder.name_of(sound))


func test_届く距離と聞こえ方の決まりは_どのスキンでも同じ() -> void:
	for sound: SoundCue.Name in SkinSounds.STEPS + SkinSounds.SHOTS:
		var usual: SoundSpec = _spec(sound, Skins.PLAIN, AT)
		for skin: int in _painted():
			var spec: SoundSpec = _spec(sound, skin, AT)
			assert_eq([spec.reach, spec.near, spec.priority, spec.echo, spec.bright], [usual.reach, usual.near, usual.priority, usual.echo, usual.bright], Skins.KEYS[skin])
			assert_eq(spec.contents(), usual.contents(), "床と遠さが分かる元の録音は、いつもと同じ")


func test_聞こえる大きさは_壁の向こうでも_どのスキンでもほぼ同じ() -> void:
	for cutoff: float in SoundMixer.CUTOFFS: # 壁の向こうは、いちばん下の段まで使う
		for skin: int in _painted():
			for ratio: float in SkinSoundMix.ratios(skin, cutoff):
				assert_almost_eq(linear_to_db(ratio), 0.0, EVEN_MUFFLED if cutoff > 0.0 else EVEN, "%s の、%d Hz の段" % [Skins.KEYS[skin], cutoff])


func test_自分の足音は_どのスキンでも小さいまま() -> void:
	var shot: float = SkinSoundMix.loudness(_spec(SoundCue.Name.SHOT, Skins.PLAIN))
	for skin: int in _painted():
		for sound: SoundCue.Name in SkinSounds.STEPS:
			assert_between(SkinSoundMix.loudness(_spec(sound, skin)) / shot, 0.002, 0.06, Skins.KEYS[skin])


func test_重ねた音も_割れずに鳴り_一緒に片付く() -> void:
	var mixer: SoundMixer = SoundMixer.new()
	add_child_autofree(mixer)
	mixer.set_process(false)
	mixer.set_volume(1.0, 1.0)
	for skin: int in _painted():
		for i: int in 3:
			mixer.play(_spec(SoundCue.Name.SHOT, skin))
		var most: float = 0.0
		for voice: SoundMixer.Voice in mixer.voices:
			assert_true((voice._accent as AudioStreamPlayer).playing)
			most += voice.level()
		assert_lt(most * db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(SoundMixer.BUS))), SoundMixer.CEILING + 1e-3, Skins.KEYS[skin])
		for i: int in 180:
			mixer._process(1.0 / 60.0)
		assert_eq(mixer.voices.size(), 0, "鳴り終わると片付く")
	await wait_process_frames(2)
	assert_eq(mixer.get_child_count(), 1, "聞く人だけが残る")


## 頼まれた音の中身を、そのまま取っておく。
class CueKeeper extends Sounds:
	var cues: Array[SoundCue] = []

	func play(cue: SoundCue) -> SoundMixer.Voice:
		cues.append(cue)
		return null


func test_撃った人と歩いた人の_スキンの音が鳴る() -> void:
	var sounds: CueKeeper = autofree(CueKeeper.new())
	var ears: Soundscape = Soundscape.new(sounds)
	var all: Array[Snapshot.PlayerView] = []
	for row: Array in [[1, 4, null], [2, 7, null], [3, 7, 2]]: # 自分、相手、相手の分身
		var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
		p.id = row[0]
		p.skin = row[1]
		if row[2] != null:
			p.owner = row[2]
		p.alive = true
		p.life = 1
		p.x = -20.0
		p.z = -20.0
		all.append(p)
	ears.meet(all, 1)
	for i: int in 60:
		for p: Snapshot.PlayerView in all:
			p.x += 0.1
		ears.others(all, 1, i / 60.0)
	assert_gt(sounds.cues.size(), 2)
	for cue: SoundCue in sounds.cues:
		assert_eq([cue.name, cue.skin], [SoundCue.Name.STEP_WALK, 7], "分身の足音も、本人と同じ")
	all.remove_at(1)
	ears.meet(all, 1)
	ears.others(all, 1, 1.1)
	for by: int in [2, 3]:
		var e: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
		e.by = by
		e.from = PackedFloat64Array([0.0, 1.0, 0.0])
		e.to = PackedFloat64Array([0.0, 1.0, -9.0])
		ears.event(e, 1)
		assert_eq(sounds.cues.back().skin, 7, "いなくなった人の弾も、分身の弾も")
	ears.own_shot(false)
	assert_eq(sounds.cues.back().skin, 4, "自分の銃声")


func test_描くより先に届いた_相手の最初の1発も_スキンの音になる() -> void:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false) # まだ一度も描いていない
	main.set_physics_process(false)
	main.start()
	await wait_process_frames(5)
	for i: int in 10:
		main._physics_process(1.0 / 60.0)
	var sounds: CueKeeper = autofree(CueKeeper.new())
	main.soundscape = Soundscape.new(sounds)
	var other: Snapshot.PlayerView = Snapshot.PlayerView.new()
	other.id = 90
	other.skin = 7
	var snapshot: Snapshot = main.play.buffer.latest()
	snapshot.players.append(other)
	var shot: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	shot.by = other.id
	shot.from = PackedFloat64Array([0.0, 1.0, 0.0])
	shot.to = PackedFloat64Array([0.0, 1.0, -9.0])
	main.play.session.snapshot_ready.emit(snapshot) # 1つの知らせに、ようすと射撃が一緒に入っている
	main.play.session.event_happened.emit(shot)
	assert_eq(sounds.cues.map(func(cue: SoundCue) -> Array: return [cue.name, cue.skin]), [[SoundCue.Name.SHOT, 7]])
	main.leave()

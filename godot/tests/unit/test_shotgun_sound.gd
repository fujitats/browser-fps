extends GutTest
## ショットガンの銃声。スナイパーや通常の射撃と違う音で、どのスキンでも同じ大きさに聞こえること。


func _spec(sound: SoundCue.Name, skin: int = Skins.PLAIN, far: bool = false, take: int = 0) -> SoundSpec:
	var cue: SoundCue = SoundCue.new(sound, PackedFloat64Array([1.0, 2.0, 3.0]))
	cue.skin = skin
	cue.far = far
	cue.take = take
	return SoundRecipes.make(cue)


func _loudness(skin: int, far: bool, cutoff: float) -> float:
	var total: float = 0.0
	for take: int in SkinSoundMix.TAKES:
		total += SkinSoundMix.loudness(_spec(SoundCue.Name.SHOTGUN, skin, far, take), cutoff)
	return total


func test_どのスキンでも_ほぼ同じ大きさに聞こえる() -> void:
	assert_eq(ShotgunSound.LEVELS.keys(), Array(Skins.KEYS.slice(Skins.PLAIN + 1)), "スキンを足したら、ここも足す")
	for far: bool in [false, true]:
		for cutoff: float in SoundMixer.CUTOFFS:
			var usual: float = _loudness(Skins.PLAIN, far, cutoff)
			for skin: int in range(Skins.PLAIN + 1, Skins.KEYS.size()):
				var ratio: float = _loudness(skin, far, cutoff) / usual
				var key: String = Skins.KEYS[skin]
				var fitted: String = "。LEVELS を %.2f に" % (ShotgunSound.LEVELS[key][int(far)] / ratio) if cutoff == 0.0 else ""
				assert_almost_eq(linear_to_db(ratio), 0.0, 1.6 if cutoff > 0.0 else 0.5, "%s、遠く %s、%d Hz の段%s" % [key, far, cutoff, fitted])


func test_通常の射撃より大きく_撃った本人にも相手にも鳴る() -> void:
	assert_gt(SkinSoundMix.loudness(_spec(SoundCue.Name.SHOTGUN)), SkinSoundMix.loudness(_spec(SoundCue.Name.SHOT)))
	var heard: Array[SoundCue.Name] = []
	var sounds: Keeper = autofree(Keeper.new())
	sounds.names = heard
	var ears: Soundscape = Soundscape.new(sounds)
	ears.own_shot(false, true)
	var e: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	e.by = 2
	e.shotgun = true
	e.from = PackedFloat64Array([0.0, 1.0, 0.0])
	e.to = PackedFloat64Array([0.0, 1.0, -9.0])
	ears.event(e, 1)
	assert_eq(heard, [SoundCue.Name.SHOTGUN, SoundCue.Name.SHOTGUN] as Array[SoundCue.Name])


class Keeper extends Sounds:
	var names: Array[SoundCue.Name] = []

	func play(cue: SoundCue) -> SoundMixer.Voice:
		names.append(cue.name)
		return null

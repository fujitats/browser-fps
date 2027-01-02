extends SceneTree
## スキンごとの足音と銃声を、聞き比べられる wav に書き出し、大きさを測る。SkinSounds の音を変えたときに流す。
## 使い方: godot --headless --path godot -s tests/export_skin_sounds.gd -- <書き出すフォルダー>
## 1つのファイルに、足音(地面・木・金属を4歩ずつ)か、銃声(単発3つと連射)が入る。
## 最後に出る行が、大きさをそろえた LEVELS の値。今の値に掛けてあるので、そのまま SkinSounds に書き写す。

const PEAK: float = 0.9


func _initialize() -> void:
	await process_frame
	var folder: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(folder)
	# 大きさの違いも比べられるよう、どのスキンも同じ倍率で書き出す
	var steps: float = 0.0
	var shots: float = 0.0
	var made: Dictionary[String, PackedFloat32Array] = {}
	for skin: int in Skins.KEYS.size():
		var walk: PackedFloat32Array = _walk(skin)
		var fire: PackedFloat32Array = _fire(skin)
		steps = maxf(steps, SoundSynth.peak(walk, 0, walk.size()))
		shots = maxf(shots, SoundSynth.peak(fire, 0, fire.size()))
		made[Skins.KEYS[skin] + "_step"] = walk
		made[Skins.KEYS[skin] + "_shot"] = fire
	for key: String in made:
		SoundSynth.stream(made[key], (steps if key.ends_with("_step") else shots) / PEAK, SoundSynth.RATE, false).save_to_wav(folder.path_join(key + ".wav"))
	for skin: int in range(Skins.PLAIN + 1, Skins.KEYS.size()):
		var key: String = Skins.KEYS[skin]
		var ratios: Array[float] = SkinSoundMix.ratios(skin)
		print("	\"%s\": [%s]," % [key, ", ".join(range(7).map(func(i: int) -> String: return "%.2f" % (SkinSounds.LEVELS[key][i] / ratios[i])))])
		for cutoff: float in SoundMixer.CUTOFFS.slice(1):
			var heard: Array[float] = SkinSoundMix.ratios(skin, cutoff)
			print("	# そろえた後の、%d Hz の段での差(dB): " % cutoff, ", ".join(range(7).map(func(i: int) -> String: return "%+.1f" % linear_to_db(heard[i] / ratios[i]))))
	quit()


static func _put(made: PackedFloat32Array, cue: SoundCue, at: float) -> void:
	var x: PackedFloat32Array = SkinSoundMix.render(SoundRecipes.make(cue))
	var start: int = int(at * SoundSynth.RATE)
	for i: int in mini(x.size(), made.size() - start):
		made[start + i] += x[i]


static func _walk(skin: int) -> PackedFloat32Array:
	var made: PackedFloat32Array = PackedFloat32Array()
	made.resize(int(5.0 * SoundSynth.RATE))
	for i: int in 12:
		var cue: SoundCue = SkinSoundMix.cues(skin, i % 4)[i / 4]
		cue.left = i % 2 == 1
		_put(made, cue, i * 0.36 + (i / 4) * 0.15)
	return made


static func _fire(skin: int) -> PackedFloat32Array:
	var made: PackedFloat32Array = PackedFloat32Array()
	made.resize(int(4.2 * SoundSynth.RATE))
	for i: int in 9:
		_put(made, SkinSoundMix.cues(skin, i % 4)[3], i * 0.7 if i < 3 else 2.1 + (i - 3) * Rules.FIRE_INTERVAL)
	return made

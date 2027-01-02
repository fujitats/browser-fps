extends SceneTree
## スコープの一発(全弾の一発)を、試合で鳴るときと同じ重ね方・残響・音割れの防止を通して、聞き比べられる wav に書き出し、大きさを測る。
## 使い方: godot --headless --path godot -s tests/export_heavy_shot.gd -- <書き出すフォルダー>
## どのファイルも同じ倍率なので、大きさの違いも比べられる。音量の設定は、初めの値にする。

const GAP: float = 2.4
const FRAME: float = 1.0 / 60.0
## [ファイルの名前, スキン, 聞く人からの遠さ(0 は自分の銃), 壁の向こうか, 屋根の下か]
const SCENES: Array[Array] = [
	["own", "plain", 0.0, false, false], ["own_indoor", "plain", 0.0, false, true],
	["other_10m", "plain", 10.0, false, false], ["other_50m", "plain", 50.0, false, false],
	["wall_10m", "plain", 10.0, true, false], ["wall_40m", "plain", 40.0, true, false],
	["own_shark", "shark", 0.0, false, false], ["own_skeleton", "skeleton", 0.0, false, false],
	["own_ninja", "ninja", 0.0, false, false], ["own_astronaut", "astronaut", 0.0, false, false],
]


func _initialize() -> void:
	await process_frame
	var folder: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(folder)
	for scene: Array in SCENES:
		var made: PackedFloat32Array = PackedFloat32Array()
		for take: int in 2:
			var x: PackedFloat32Array = _play(SoundCue.Name.HEAVY_SHOT, scene, take)
			x.resize(int(GAP * SoundSynth.RATE))
			made.append_array(x)
		SoundSynth.stream(made, 1.0, SoundSynth.RATE, false).save_to_wav(folder.path_join(str(scene[0]) + ".wav"))
		print("%s: いちばん大きい所 %.2f、初めの0.2秒 %.1f dB、0.3〜1秒 %.1f dB" % [scene[0], SoundSynth.peak(made, 0, made.size()), _db(made, 0.0, 0.2), _db(made, 0.3, 1.0)])
	quit()


static func _db(x: PackedFloat32Array, from: float, to: float) -> float:
	var power: float = 0.0
	var first: int = int(from * SoundSynth.RATE)
	var last: int = int(to * SoundSynth.RATE)
	for i: int in range(first, last):
		power += x[i] * x[i]
	return linear_to_db(sqrt(power / (last - first)))


## SoundMixer が1発を鳴らしたときの波形。左右の振り分けと、遠さによる遅れは入れない。
static func _play(sound: SoundCue.Name, scene: Array, take: int) -> PackedFloat32Array:
	var far: float = scene[2]
	var cue: SoundCue = SoundCue.new(sound, PackedFloat64Array([0.0, 0.0, -far] if far > 0.0 else []))
	cue.skin = maxi(Skins.PLAIN, Skins.KEYS.find(scene[1]))
	cue.take = take
	cue.far = far > Soundscape.FAR_SHOT
	cue.blocked = scene[3]
	cue.indoor = scene[4]
	var spec: SoundSpec = SoundRecipes.make(cue)
	var mixer: SoundMixer = SoundMixer.new()
	var made: PackedFloat32Array = SkinSoundMix.render(spec, INF, mixer.cutoff(spec))
	var gain: float = SoundMixer.reach_gain(far, spec) * SoundMixer.distance_gain(far, spec.near) if far > 0.0 else 1.0
	mixer.free()
	var dry: PackedFloat32Array = made.duplicate()
	var source: PackedFloat32Array = SoundSynth.render(spec.layers)
	var echo: SoundEcho = SoundEcho.new(SoundSynth.muffled(source, SoundMixer.BLOCKED_ECHO_CUTOFF) if spec.blocked else source)
	echo.work(1000000)
	made.resize(maxi(made.size(), int(echo.seconds * SoundSynth.RATE / spec.pitch)))
	var wet: float = echo.scale * spec.echo * spec.volume / 32767.0
	for i: int in made.size():
		var n: int = int(i * spec.pitch / 2.0) * 4
		if n + 3 < echo.stream.data.size():
			made[i] += (echo.stream.data.decode_s16(n) + echo.stream.data.decode_s16(n + 2)) / 2.0 * wet
	# 音割れの防止(SoundMixer._limit)。1コマごとに、これから鳴る所の大きさで全体を抑える
	var set_gain: float = (Settings.DEFAULT_VOLUME / 100.0) ** 4
	var squeeze: float = 1.0
	var step: int = int(FRAME * SoundSynth.RATE)
	for from: int in range(0, made.size(), step):
		var level: float = SoundSynth.peak(dry, mini(from, dry.size()), mini(from + int(0.04 * SoundSynth.RATE), dry.size())) * gain
		var loud: float = level * SoundMixer.BUS_GAIN
		var target: float = SoundMixer._curve(loud) / loud if loud > 1e-4 else 1.0
		var out: float = loud * SoundMixer._makeup * set_gain
		if out * target > SoundMixer.CEILING:
			target = SoundMixer.CEILING / out
		squeeze = target if target < squeeze else target + (squeeze - target) * exp(-FRAME / SoundMixer.LIMIT_RELEASE)
		for i: int in range(from, mini(from + step, made.size())):
			made[i] = clampf(made[i] * gain * SoundMixer.BUS_GAIN * squeeze * SoundMixer._makeup * set_gain, -1.0, 1.0)
	return made

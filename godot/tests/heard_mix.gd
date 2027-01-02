class_name HeardMix
extends RefCounted
## 1つの音を、聞く人に届く大きさ(遠さ・壁)と残響まで入れて1本の波形にする。聞く人は原点で、-z を向く。左右の振り分け・遅れ・音割れの防止は入れない。


## 残響を除いた波形。
static func dry(spec: SoundSpec) -> PackedFloat32Array:
	var mixer: SoundMixer = SoundMixer.new()
	var made: PackedFloat32Array = SkinSoundMix.render(spec, INF, mixer.cutoff(spec))
	mixer.free()
	var gain: float = _gain(spec)
	for i: int in made.size():
		made[i] *= gain
	return made


static func render(spec: SoundSpec) -> PackedFloat32Array:
	var made: PackedFloat32Array = dry(spec)
	if spec.echo <= 0.0:
		return made
	var source: PackedFloat32Array = SoundSynth.render(spec.layers)
	var echo: SoundEcho = SoundEcho.new(SoundSynth.muffled(source, SoundMixer.BLOCKED_ECHO_CUTOFF) if spec.blocked else source)
	echo.work(1000000)
	made.resize(maxi(made.size(), int(echo.seconds * SoundSynth.RATE / spec.pitch)))
	var wet: float = echo.scale * spec.echo * spec.volume * _gain(spec) / 32767.0
	for i: int in made.size():
		var n: int = int(i * spec.pitch / 2.0) * 4
		if n + 3 < echo.stream.data.size():
			made[i] += (echo.stream.data.decode_s16(n) + echo.stream.data.decode_s16(n + 2)) / 2.0 * wet
	return made


static func _gain(spec: SoundSpec) -> float:
	if spec.at.is_empty():
		return 1.0
	var far: float = Vector3(spec.at[0], spec.at[1], spec.at[2]).length()
	return SoundMixer.reach_gain(far, spec) * SoundMixer.distance_gain(far, spec.near)


## 10m 前の石の床を、ふつうに歩く相手の一歩。
static func walker(take: int) -> SoundCue:
	var cue: SoundCue = SoundCue.new(SoundCue.Name.STEP_WALK, PackedFloat64Array([0.0, 0.0, -10.0]))
	cue.take = take
	return cue


## from 秒から 0.2 秒間の、500Hz より上の大きさ。足音の聞き分けに効く高さだけを見る。
static func level(x: PackedFloat32Array, from: float) -> float:
	var part: PackedFloat32Array = x.slice(maxi(0, int((from - 0.05) * SoundSynth.RATE)), int((from + 0.2) * SoundSynth.RATE))
	SoundSynth._filter(part, part.size(), SoundSpec.Wave.HIGHPASS, SkinSoundMix.EAR_LOW, SkinSoundMix.EAR_LOW, 0.0)
	var power: float = 0.0
	var first: int = maxi(0, part.size() - int(0.2 * SoundSynth.RATE))
	for i: int in range(first, part.size()):
		power += part[i] * part[i]
	return sqrt(power / (0.2 * SoundSynth.RATE))


## steps 秒に鳴り始めるほかの人の足音に、SoundMixer と同じように譲った波形。画面の更新は1秒に60回とする。
static func yielding(x: PackedFloat32Array, steps: Array) -> PackedFloat32Array:
	var made: PackedFloat32Array = x.duplicate()
	var held: float = 1.0
	var hop: int = SoundSynth.RATE / 60
	for from: int in range(0, made.size(), hop):
		var at: float = float(from) / SoundSynth.RATE
		held = SoundMixer.held(held, steps.any(func(step: float) -> bool: return at > step - 1.0 / 60.0 and at < step + SoundMixer.GIVE_WAY_SECONDS), 1.0 / 60.0)
		for i: int in range(from, mini(from + hop, made.size())):
			made[i] *= held
	return made

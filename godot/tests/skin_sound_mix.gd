class_name SkinSoundMix
extends RefCounted
## スキンの音を、鳴るときと同じ重ね方で1本の波形にする。試聴の書き出しと、大きさの確かめに使う。

## これより低い音(Hz)は耳に小さく聞こえるので、大きさにあまり数えない
const EAR_LOW: float = 500.0
## 大きさを測る、鳴り始めの秒
const SECONDS: float = 0.2
## 近くの壁の向こうの音に残る高さ(Hz)の目安
const BEHIND_WALL: float = 1000.0

static var _plain: Dictionary[float, Array] = {}


## seconds より後は作らない。
static func render(spec: SoundSpec, seconds: float = INF) -> PackedFloat32Array:
	var base: PackedFloat32Array = SoundSynth.render(spec.layers)
	var accent: PackedFloat32Array = SoundSynth.render(spec.accent.layers) if spec.accent != null else PackedFloat32Array()
	var made: PackedFloat32Array = PackedFloat32Array()
	made.resize(int(minf(maxf(base.size() / spec.pitch, accent.size()), seconds * SoundSynth.RATE)))
	for i: int in made.size():
		var at: float = i * spec.pitch
		var n: int = int(at)
		var v: float = lerpf(base[n], base[n + 1], at - n) if n + 1 < base.size() else 0.0
		made[i] = (v + (accent[i] if i < accent.size() else 0.0)) * spec.volume
	return made


## 耳に届く大きさの目安。muffle があれば、壁の向こうのように、その高さより上を落としてから測る。
static func loudness(spec: SoundSpec, muffle: float = 0.0) -> float:
	var x: PackedFloat32Array = render(spec, SECONDS)
	if muffle > 0.0:
		x = SoundSynth.muffled(x, muffle)
	else:
		SoundSynth._filter(x, x.size(), SoundSpec.Wave.HIGHPASS, EAR_LOW, EAR_LOW, 0.0)
	var power: float = 0.0
	for v: float in x:
		power += v * v
	return sqrt(power / (SECONDS * SoundSynth.RATE))


## LEVELS の並びと同じ7通りの頼み。
static func cues(skin: int, take: int) -> Array[SoundCue]:
	var made: Array[SoundCue] = []
	for i: int in 7:
		var cue: SoundCue = SoundCue.new([SoundCue.Name.STEP_WALK, SoundCue.Name.SHOT, SoundCue.Name.HEAVY_SHOT][maxi(0, (i - 1) / 2)], PackedFloat64Array([1.0, 2.0, 3.0]))
		cue.skin = skin
		cue.take = take
		if i < 3:
			cue.floor_kind = i as Footing.Kind
		else:
			cue.far = i % 2 == 0
		made.append(cue)
	return made


## 7通りの大きさ。録音ごとの違いは平均する。
static func _levels(skin: int, muffle: float) -> Array[float]:
	var made: Array[float] = []
	made.resize(7)
	for take: int in 4:
		var list: Array[SoundCue] = cues(skin, take)
		for i: int in list.size():
			made[i] += loudness(SoundRecipes.make(list[i]), muffle) / 4.0
	return made


## いつもの音を 1 とした大きさを、7通りについて。
static func ratios(skin: int, muffle: float = 0.0) -> Array[float]:
	if not _plain.has(muffle):
		_plain[muffle] = _levels(Skins.PLAIN, muffle)
	var made: Array[float] = _levels(skin, muffle)
	for i: int in made.size():
		made[i] /= _plain[muffle][i]
	return made

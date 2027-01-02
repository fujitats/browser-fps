class_name Sounds
extends Node
## 効果音の窓口。頼まれた音を、録音と合成した波を混ぜて鳴らす。

## 踏んでいる床で変わる音と、相手が鳴らす音
const ON_FLOOR: Array[SoundCue.Name] = [SoundCue.Name.STEP_WALK, SoundCue.Name.JUMP, SoundCue.Name.LAND, SoundCue.Name.SLIDE]
const FROM_OTHERS: Array[SoundCue.Name] = [
	SoundCue.Name.SHOT, SoundCue.Name.STEP_WALK, SoundCue.Name.IMPACT_WALL, SoundCue.Name.IMPACT_BODY, SoundCue.Name.IMPACT_HEAD, SoundCue.Name.HEAVY_SHOT,
	SoundCue.Name.BLINK, SoundCue.Name.LAND, SoundCue.Name.JUMP, SoundCue.Name.SLIDE, SoundCue.Name.CROUCH, SoundCue.Name.APPEAR,
	SoundCue.Name.SHOTGUN, SoundCue.Name.GRAPPLE, SoundCue.Name.GRAPPLE_OFF, SoundCue.Name.SHIELD, SoundCue.Name.BOOST, SoundCue.Name.SWAP, SoundCue.Name.ABSORB,
]

var mixer: SoundMixer = SoundMixer.new()
## 前もって作っておく音。試合中に画面が止まらないよう、少しずつ作る
var _ahead: Array[SoundCue] = _common()
## 同じ種類の音で、最後に使った録音の番号
var _last_takes: Dictionary[String, int] = {}


func _init() -> void:
	add_child(mixer)


## 鳴らさなかったときは null。
func play(cue: SoundCue) -> SoundMixer.Voice:
	# 同じ波形を使い回せるよう、聞き分けられない細かさの違いをまとめる
	cue.elapsed = floorf(cue.elapsed * 10.0 + 1e-6) / 10.0
	cue.take = _next_take(SoundRecipes.make(cue))
	return mixer.play(SoundRecipes.make(cue))


## 次に使う録音の番号。続けて同じものは選ばない。
func _next_take(spec: SoundSpec) -> int:
	var count: int = spec.takes()
	if count == 1:
		return 0
	var key: String = spec.family()
	var take: int = (_last_takes.get(key, randi() % count) + randi_range(1, count - 1)) % count
	_last_takes[key] = take
	return take


## 自分の音を1つ鳴らす。
func play_name(sound: SoundCue.Name) -> SoundMixer.Voice:
	return play(SoundCue.new(sound))


## よく鳴る順に並べる。位置のある音は、遠さや壁でのこもり具合も一通り作る。
static func _common() -> Array[SoundCue]:
	var cues: Array[SoundCue] = []
	var away: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
	var kinds: Array = Footing.Kind.values()
	for sound: SoundCue.Name in SoundCue.Name.values(): # 自分の音
		for kind: Footing.Kind in kinds if sound in ON_FLOOR else kinds.slice(0, 1):
			var cue: SoundCue = SoundCue.new(sound)
			cue.floor_kind = kind
			cue.strength = 0.3 # その場のジャンプの着地
			cues.append(cue)
	for stage: int in range(2, KillStreak.STAGES + 1): # 続けて倒したときの音
		for sound: SoundCue.Name in [SoundCue.Name.KILL, SoundCue.Name.CLONE_KILL]:
			var kill: SoundCue = SoundCue.new(sound)
			kill.stage = stage
			cues.append(kill)
	var wanted: SoundCue = SoundCue.new(SoundCue.Name.KILL)
	wanted.bounty = true
	cues.append(wanted)
	for sound: SoundCue.Name in FROM_OTHERS:
		for kind: Footing.Kind in kinds if sound in ON_FLOOR else kinds.slice(0, 1):
			for far: bool in [false, true] if sound in SkinSounds.SHOTS else [false]:
				var cue: SoundCue = SoundCue.new(sound, away)
				cue.floor_kind = kind
				cue.far = far
				cue.strength = 0.3
				cues.append(cue)
	for skin: int in range(Skins.PLAIN + 1, Skins.KEYS.size()): # スキンごとに重ねる短い音
		for sound: SoundCue.Name in [SoundCue.Name.STEP_WALK, SoundCue.Name.SHOT]:
			var cue: SoundCue = SoundCue.new(sound, away)
			cue.skin = skin
			cues.append(cue)
	return cues


func _process(_delta: float) -> void:
	if _ahead.is_empty() or not mixer.is_idle():
		return
	var cue: SoundCue = _ahead[0]
	var spec: SoundSpec = SoundRecipes.make(cue)
	mixer.prepare(spec)
	cue.take += 1
	if cue.take >= spec.takes():
		_ahead.pop_front()

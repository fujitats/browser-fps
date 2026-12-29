class_name Sounds
extends Node
## 効果音の窓口。頼まれた音を、その場で合成して鳴らす(音声ファイルなし)。

var mixer: SoundMixer = SoundMixer.new()
## 前もって作っておく音。初めて鳴るときに画面が止まらないよう、1コマに1つずつ作る
var _ahead: Array[SoundCue] = _common()


func _init() -> void:
	add_child(mixer)


## 鳴らさなかったときは null。
func play(cue: SoundCue) -> SoundMixer.Voice:
	return mixer.play(SoundRecipes.make(_rounded(cue)))


## 自分の音を1つ鳴らす。
func play_name(sound: SoundCue.Name) -> SoundMixer.Voice:
	return play(SoundCue.new(sound))


## 同じ波形を使い回せるよう、聞き分けられない細かさの違いをまとめる。
static func _rounded(cue: SoundCue) -> SoundCue:
	cue.heat = snappedf(cue.heat, 0.125)
	cue.strength = snappedf(cue.strength, 0.1)
	cue.elapsed = floorf(cue.elapsed * 10.0 + 1e-6) / 10.0
	return cue


static func _common() -> Array[SoundCue]:
	var cues: Array[SoundCue] = []
	for sound: SoundCue.Name in SoundCue.Name.values():
		cues.append(SoundCue.new(sound))
	var near: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
	for at: PackedFloat64Array in [near, PackedFloat64Array()]: # 銃声は、自分と相手で中身が少し違う
		for i: int in 9:
			var shot: SoundCue = SoundCue.new(SoundCue.Name.SHOT, at)
			shot.heat = i / 8.0
			cues.append(shot)
	for kind: Footing.Kind in Footing.Kind.values():
		for sound: SoundCue.Name in [SoundCue.Name.STEP_WALK, SoundCue.Name.STEP_SPRINT, SoundCue.Name.STEP_CROUCH, SoundCue.Name.SLIDE, SoundCue.Name.JUMP, SoundCue.Name.LAND]:
			for left: bool in [false, true]:
				var cue: SoundCue = SoundCue.new(sound)
				cue.floor_kind = kind
				cue.left = left
				cue.strength = 0.3 # その場のジャンプの着地
				cues.append(cue)
	return cues


func _process(_delta: float) -> void:
	if not _ahead.is_empty() and mixer.is_idle():
		var spec: SoundSpec = SoundRecipes.make(_ahead.pop_front())
		mixer.take(spec)
		mixer.echo(spec)

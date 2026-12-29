class_name SoundRecorder
extends Sounds
## 鳴らす代わりに、頼まれた音を書き取る。1行は [コマ, 名前, 数値…]。数値の順は tools/golden.mjs の cueNumbers() と同じ。

var frame: int = 0
var heard: Array[Array] = []
## 名前だけを並べて取り出し、書き取った分を空にする
var names: String:
	get:
		var list: PackedStringArray = PackedStringArray(heard.map(func(row: Array) -> String: return row[1]))
		heard.clear()
		return " ".join(list)


class SilentVoice extends SoundMixer.Voice:
	var sound: String
	var recorder: SoundRecorder

	func _init(p_recorder: SoundRecorder, p_sound: String) -> void: # 波形は作らない
		recorder = p_recorder
		sound = p_sound

	func move(_at: PackedFloat64Array) -> void:
		pass

	func stop(_fade: float = 0.08) -> void:
		recorder.heard.append([recorder.frame, sound + ":stop"])


## 音の名前。JS 版の書き方(stepWalk など)に合わせる。
static func js_name(sound: SoundCue.Name) -> String:
	return (SoundCue.Name.find_key(sound) as String).to_lower().to_camel_case()


## 位置がない音の座標は NAN。
static func numbers(cue: SoundCue) -> Array:
	var at: Array = [NAN, NAN, NAN] if cue.at.is_empty() else Array(cue.at)
	return at + [int(cue.floor_kind), int(cue.indoor), int(cue.blocked), cue.level, int(cue.left), cue.heat,
		cue.strength, cue.elapsed, cue.amount, int(cue.head), int(cue.up), int(cue.out)]


func play(cue: SoundCue) -> SoundMixer.Voice:
	heard.append([frame, js_name(cue.name)] + numbers(cue))
	return SilentVoice.new(self, js_name(cue.name))

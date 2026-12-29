class_name Sounds
extends Node
## 効果音。始めるときに波形をその場で合成する(音声ファイルなし)。

enum Name { SHOT, HEAVY_SHOT, BLINK, SCAN, SCANNED, HIT, HURT, RELOAD, KILL }
enum Wave { SINE, SQUARE, SAWTOOTH, TRIANGLE }

const RATE: int = 22050
const VOICES: int = 12

var _streams: Dictionary[Name, AudioStreamWAV] = {}
var _voices: Array[AudioStreamPlayer] = []
var _next_voice: int = 0


func _ready() -> void:
	# 音色は [波形, 始めの高さ, 終わりの高さ, 秒, 音量, 遅れ] の重ね合わせ
	_streams[Name.SHOT] = _mix([[Wave.SAWTOOTH, 500.0, 60.0, 0.12, 0.12, 0.0]])
	_streams[Name.HEAVY_SHOT] = _mix([[Wave.SAWTOOTH, 1800.0, 90.0, 0.08, 0.16, 0.0], [Wave.SQUARE, 160.0, 32.0, 0.45, 0.22, 0.0],
		[Wave.TRIANGLE, 90.0, 28.0, 0.9, 0.25, 0.05]])
	_streams[Name.BLINK] = _mix([[Wave.SINE, 300.0, 1300.0, 0.14, 0.12, 0.0]])
	_streams[Name.SCAN] = _mix([[Wave.SINE, 700.0, 1500.0, 0.18, 0.1, 0.0], [Wave.SINE, 1500.0, 1500.0, 0.25, 0.06, 0.16]])
	_streams[Name.SCANNED] = _mix([[Wave.TRIANGLE, 980.0, 940.0, 0.1, 0.16, 0.0], [Wave.TRIANGLE, 740.0, 700.0, 0.16, 0.16, 0.13]])
	_streams[Name.HIT] = _mix([[Wave.SQUARE, 1400.0, 900.0, 0.06, 0.08, 0.0]])
	_streams[Name.HURT] = _mix([[Wave.TRIANGLE, 220.0, 80.0, 0.2, 0.2, 0.0]])
	_streams[Name.RELOAD] = _mix([[Wave.SQUARE, 300.0, 200.0, 0.05, 0.08, 0.0], [Wave.SQUARE, 420.0, 280.0, 0.05, 0.08, 1.2]])
	_streams[Name.KILL] = _mix([[Wave.SQUARE, 700.0, 700.0, 0.08, 0.08, 0.0], [Wave.SQUARE, 1050.0, 1050.0, 0.12, 0.08, 0.08]])
	for i: int in VOICES:
		var voice: AudioStreamPlayer = AudioStreamPlayer.new()
		add_child(voice)
		_voices.append(voice)


## volume は 0〜1。
func play(sound: Name, volume: float = 1.0) -> void:
	var voice: AudioStreamPlayer = _voices[_next_voice]
	_next_voice = (_next_voice + 1) % VOICES
	voice.stream = _streams[sound]
	voice.volume_db = linear_to_db(volume)
	voice.play()


static func _mix(tones: Array[Array]) -> AudioStreamWAV:
	var seconds: float = 0.0
	for tone: Array in tones:
		seconds = maxf(seconds, float(tone[3]) + float(tone[5]))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(ceili(seconds * RATE))
	for tone: Array in tones:
		_add_tone(samples, tone[0], tone[1], tone[2], tone[3], tone[4], tone[5])
	var data: PackedByteArray = PackedByteArray()
	data.resize(samples.size() * 2)
	for i: int in samples.size():
		data.encode_s16(i * 2, roundi(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	return stream


## 高さも音量も、同じ割合で変わり続ける音を足す。
static func _add_tone(samples: PackedFloat32Array, wave: Wave, from: float, to: float, seconds: float, volume: float, delay: float) -> void:
	var start: int = roundi(delay * RATE)
	var count: int = mini(roundi(seconds * RATE), samples.size() - start)
	var phase: float = 0.0
	for i: int in count:
		var k: float = float(i) / count
		phase = fmod(phase + from * pow(to / from, k) / RATE, 1.0)
		var value: float = 0.0
		match wave:
			Wave.SINE:
				value = sin(phase * TAU)
			Wave.SQUARE:
				value = 1.0 if phase < 0.5 else -1.0
			Wave.SAWTOOTH:
				value = phase * 2.0 - 1.0
			Wave.TRIANGLE:
				value = 1.0 - 4.0 * absf(phase - 0.5)
		samples[start + i] += value * volume * pow(0.001 / volume, k)

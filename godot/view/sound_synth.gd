class_name SoundSynth
extends RefCounted
## 層の重ね合わせから波形を作る。Web の Godot では鳴らす途中でフィルターをかけられないので、こもり具合も波形に焼き込む。
## 波とノイズの作り方は Web Audio に合わせている。

const RATE: int = 44100
const SILENT: float = 0.0001
## 音の大きさの移り変わりを残す間隔(秒)
const HOP: float = 0.01
## フィルターの高さを計算し直す間隔(サンプル数)
const BLOCK: int = 32

static var _hiss: PackedFloat32Array = _white_noise()


## 作った波形。鳴らすときの音量に scale を掛けると、元の大きさになる。
class Take extends RefCounted:
	var dry: AudioStreamWAV
	var dry_scale: float
	var seconds: float
	## HOP 秒ごとの、いちばん大きい所
	var peaks: PackedFloat32Array = PackedFloat32Array()

	## これから鳴る所の大きさ。画面の更新の間に鳴る分まで見込む。
	func level(age: float) -> float:
		var most: float = 0.0
		var first: int = int(age / HOP)
		for i: int in range(first, mini(first + 4, peaks.size())):
			most = maxf(most, peaks[i])
		return most


static func _white_noise() -> PackedFloat32Array:
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = 1
	var noise: PackedFloat32Array = PackedFloat32Array()
	noise.resize(RATE)
	for i: int in RATE:
		noise[i] = random.randf() * 2.0 - 1.0
	return noise


## render で作った音を、鳴らせる形にする。cutoff より高い音は落とす。0 なら落とさない。
static func bake(rendered: PackedFloat32Array, cutoff: float) -> Take:
	var samples: PackedFloat32Array = rendered
	if cutoff > 0.0:
		samples = muffled(rendered, cutoff)
	var take: Take = Take.new()
	take.seconds = float(samples.size()) / RATE
	var hop: int = int(HOP * RATE)
	for start: int in range(0, samples.size(), hop):
		take.peaks.append(peak(samples, start, mini(start + hop, samples.size())))
	take.dry_scale = 1e-6
	for most: float in take.peaks:
		take.dry_scale = maxf(take.dry_scale, most)
	take.dry = stream(samples, take.dry_scale, RATE, false)
	return take


static func muffled(samples: PackedFloat32Array, cutoff: float) -> PackedFloat32Array:
	var low: PackedFloat32Array = samples.duplicate()
	_filter(low, low.size(), SoundSpec.Wave.LOWPASS, cutoff, cutoff, 1.0)
	return low


static func render(layers: Array[SoundSpec.Layer]) -> PackedFloat32Array:
	var seconds: float = 0.0
	for layer: SoundSpec.Layer in layers:
		seconds = maxf(seconds, layer.delay + maxf(layer.time, layer.attack + 0.005))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(ceili(seconds * RATE))
	for i: int in layers.size():
		_add_layer(samples, layers[i], i * 9973)
	return samples


static func _add_layer(samples: PackedFloat32Array, layer: SoundSpec.Layer, noise_from: int) -> void:
	var start: int = roundi(layer.delay * RATE)
	var rise: int = maxi(1, roundi(layer.attack * RATE))
	var count: int = mini(roundi(maxf(layer.time, layer.attack + 0.005) * RATE), samples.size() - start)
	var wave: PackedFloat32Array
	if layer.wave >= SoundSpec.Wave.LOWPASS:
		wave = PackedFloat32Array()
		wave.resize(count)
		for i: int in count:
			wave[i] = _hiss[(noise_from + i) % RATE]
		_filter(wave, roundi(layer.time * RATE), layer.wave, layer.from, layer.to, layer.q)
	else:
		wave = _tone(layer, count)
	var volume: float = SILENT
	var step: float = (layer.gain - SILENT) / rise
	for i: int in mini(rise, count):
		samples[start + i] += wave[i] * volume
		volume += step
	var fade: float = pow(SILENT / layer.gain, 1.0 / maxi(1, count - rise))
	volume = layer.gain
	for i: int in range(rise, count):
		samples[start + i] += wave[i] * volume
		volume *= fade


static func _tone(layer: SoundSpec.Layer, count: int) -> PackedFloat32Array:
	var wave: PackedFloat32Array = PackedFloat32Array()
	wave.resize(count)
	var phase: float = 0.0
	var pace: float = layer.from / RATE
	var change: float = pow(layer.to / layer.from, 1.0 / (layer.time * RATE))
	var kind: SoundSpec.Wave = layer.wave
	for i: int in count:
		if kind == SoundSpec.Wave.SINE:
			wave[i] = sin(phase * TAU)
		elif kind == SoundSpec.Wave.TRIANGLE:
			wave[i] = 1.0 - 4.0 * absf(fmod(phase + 0.25, 1.0) - 0.5)
		elif kind == SoundSpec.Wave.SAWTOOTH:
			wave[i] = 2.0 * fmod(phase + 0.5, 1.0) - 1.0
		else:
			wave[i] = 1.0 if phase < 0.5 else -1.0
		phase = fmod(phase + pace, 1.0)
		pace *= change
	return wave


## 高さが from から to へ、length サンプルかけて変わるフィルター。wave をその場で書き換える。
static func _filter(wave: PackedFloat32Array, length: int, kind: SoundSpec.Wave, from: float, to: float, q: float) -> void:
	# 低い音だけ・高い音だけを通すときの q は dB で表す
	var sharp: float = q if kind == SoundSpec.Wave.BANDPASS else pow(10.0, q / 20.0)
	var x1: float = 0.0
	var x2: float = 0.0
	var y1: float = 0.0
	var y2: float = 0.0
	for block: int in range(0, wave.size(), BLOCK):
		var hertz: float = from * pow(to / from, minf(1.0, float(block) / length))
		var w: float = TAU * minf(hertz, RATE * 0.49) / RATE
		var c: float = cos(w)
		var alpha: float = sin(w) / (2.0 * sharp)
		var a0: float = 1.0 + alpha
		var a1: float = -2.0 * c / a0
		var a2: float = (1.0 - alpha) / a0
		var b0: float = alpha / a0
		var b1: float = 0.0
		var b2: float = -b0
		if kind == SoundSpec.Wave.LOWPASS:
			b0 = (1.0 - c) / 2.0 / a0
			b1 = 2.0 * b0
			b2 = b0
		elif kind == SoundSpec.Wave.HIGHPASS:
			b0 = (1.0 + c) / 2.0 / a0
			b1 = -2.0 * b0
			b2 = b0
		for i: int in range(block, mini(block + BLOCK, wave.size())):
			var x: float = wave[i]
			var y: float = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
			x2 = x1
			x1 = x
			y2 = y1
			y1 = y
			wave[i] = y


static func peak(samples: PackedFloat32Array, from: int, to: int) -> float:
	var most: float = 1e-6
	for i: int in range(from, to):
		most = maxf(most, absf(samples[i]))
	return most


static func stream(samples: PackedFloat32Array, scale: float, rate: int, stereo: bool) -> AudioStreamWAV:
	var data: PackedByteArray = PackedByteArray()
	data.resize(samples.size() * 2)
	for i: int in samples.size():
		data.encode_s16(i * 2, int(samples[i] / scale * 32767.0))
	var made: AudioStreamWAV = AudioStreamWAV.new()
	made.format = AudioStreamWAV.FORMAT_16_BITS
	made.mix_rate = rate
	made.stereo = stereo
	made.data = data
	return made

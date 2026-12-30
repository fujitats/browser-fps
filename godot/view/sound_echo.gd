class_name SoundEcho
extends RefCounted
## 1つの音の残響だけを取り出した波形。Web の Godot では鳴らす途中で残響をかけられないので、先に作っておく。
## 作るのに時間がかかるので、画面が止まらないよう work で少しずつ進める。
## 作り方: 音を細かくにじませてから、長さの違う4つの遅れに回し続ける。

const RATE: int = 22050
## 響きの長さ
const SECONDS: float = 0.7
const DECAY: float = 0.2
const FADE_SECONDS: float = 0.2
## 部屋の響きのエネルギー。もとは Web Audio で鳴らしていたので、残響の元をその決まりで正規化したときの値にしてある
const ENERGY: float = 0.227
const DELAYS: Array[int] = [331, 421, 557, 677]
const SMEARS: Array[int] = [37, 113, 241]
const SMEAR: float = 0.6

static var _room: float = 0.0

## できあがるまでは null
var stream: AudioStreamWAV = null
var scale: float = 0.0
var seconds: float
var _source: PackedFloat32Array
var _soft: bool
var _low: float = 0.0
var _smears: Array[PackedFloat32Array] = []
var _lines: Array[PackedFloat32Array] = []
var _keep: PackedFloat64Array = PackedFloat64Array()
var _out: PackedFloat32Array = PackedFloat32Array()
var _done: int = 0


## samples は SoundSynth.RATE の音。soft なら、壁に返った音らしく高い音を落とす。
func _init(samples: PackedFloat32Array, soft: bool = true) -> void:
	_soft = soft
	_source = samples
	var length: int = ceili(samples.size() / 2.0) + int(SECONDS * RATE)
	seconds = float(length) / RATE
	_out.resize(length * 2)
	for delay: int in SMEARS:
		_smears.append(_silence(delay))
	for delay: int in DELAYS:
		_lines.append(_silence(delay))
		_keep.append(0.5 * exp(-delay / (RATE * DECAY)))


static func _silence(count: int) -> PackedFloat32Array:
	var line: PackedFloat32Array = PackedFloat32Array()
	line.resize(count)
	return line


## count サンプル分だけ進める。できあがったら true。
func work(count: int) -> bool:
	if stream != null:
		return true
	var length: int = _out.size() >> 1
	var end: int = mini(_done + count, length)
	_run(_done, end)
	_done = end
	if end < length:
		return false
	if _room == 0.0:
		_room = _measure_room()
	scale = SoundSynth.peak(_out, 0, _out.size())
	stream = SoundSynth.stream(_out, scale, RATE, true)
	scale *= _room
	# 元の音は使い回す波形と同じ物なので、中身は消さずに手放す
	_source = PackedFloat32Array()
	_out = PackedFloat32Array()
	return true


## 1つの点を響かせて、全体の大きさを合わせる倍率を求める。
static func _measure_room() -> float:
	var point: SoundEcho = SoundEcho.new(PackedFloat32Array([1.0, 1.0]), false)
	var length: int = point._out.size() >> 1
	point._run(0, length)
	var energy: float = 0.0
	for v: float in point._out:
		energy += v * v
	return sqrt(ENERGY / (energy / 2.0))


func _run(from: int, to: int) -> void:
	var length: int = _out.size() >> 1
	var fade_from: int = length - int(FADE_SECONDS * RATE)
	var input: int = _source.size() >> 1
	var a_line: PackedFloat32Array = _lines[0]
	var b_line: PackedFloat32Array = _lines[1]
	var c_line: PackedFloat32Array = _lines[2]
	var d_line: PackedFloat32Array = _lines[3]
	for i: int in range(from, to):
		var x: float = (_source[i * 2] + _source[i * 2 + 1]) / 2.0 if i < input else 0.0
		if _soft:
			_low += (x - _low) * 0.5775
			x = _low
		for n: int in 3:
			var at: int = i % SMEARS[n]
			var back: float = _smears[n][at]
			var v: float = x + SMEAR * back
			_smears[n][at] = v
			x = back - SMEAR * v
		var ai: int = i % DELAYS[0]
		var bi: int = i % DELAYS[1]
		var ci: int = i % DELAYS[2]
		var di: int = i % DELAYS[3]
		var a: float = a_line[ai] * _keep[0]
		var b: float = b_line[bi] * _keep[1]
		var c: float = c_line[ci] * _keep[2]
		var d: float = d_line[di] * _keep[3]
		a_line[ai] = x + a + b + c + d
		b_line[bi] = x + a - b + c - d
		c_line[ci] = x + a + b - c - d
		d_line[di] = x + a - b - c + d
		var fade: float = 1.0 if i < fade_from else float(length - i) / (length - fade_from)
		_out[i * 2] = (a + c) * fade
		_out[i * 2 + 1] = (b + d) * fade

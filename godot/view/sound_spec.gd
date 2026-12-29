class_name SoundSpec
extends RefCounted
## 1つの効果音の作り方。いくつかの層(波とノイズ)の重ね合わせと、鳴らし方。

enum Wave { SINE, SQUARE, SAWTOOTH, TRIANGLE, LOWPASS, HIGHPASS, BANDPASS }


## 1つの層。高さは from から to へ、音の大きさは gain から無音へ変わる。LOWPASS 以降はノイズで、高さはフィルターのもの。
class Layer extends RefCounted:
	var wave: Wave
	var from: float
	var to: float
	var time: float
	var gain: float
	var delay: float
	var attack: float
	var q: float

	func numbers() -> Array:
		return [wave, from, to, time, gain, delay, attack, q]


var layers: Array[Layer] = []
## 鳴る位置。空なら自分の音
var at: PackedFloat64Array = PackedFloat64Array()
var volume: float = 1.0
## 鳴る数が上限に達したとき、低くて古いものから消す
var priority: int = 1
## この距離(m)までは満額で聞こえる
var near: float = 4.0
## これより遠ければ鳴らさない
var reach: float = INF
var blocked: bool = false
## 残響に送る割合
var echo: float = 0.15


## 層の中身を1行の文字にしたもの。同じ文字なら同じ音。
func contents() -> String:
	var numbers: Array[Array] = []
	for layer: Layer in layers:
		numbers.append(layer.numbers())
	return str(numbers)


## 波の層。to が 0 なら高さは変わらない。
func tone(wave: Wave, from: float, to: float, time: float, gain: float, delay: float = 0.0, attack: float = 0.002) -> void:
	_add(wave, from, to, time, gain, delay, attack, 0.0)


## ノイズの層。
func noise(wave: Wave, from: float, to: float, time: float, gain: float, delay: float = 0.0, attack: float = 0.002, q: float = 0.8) -> void:
	_add(wave, from, to, time, gain, delay, attack, q)


func _add(wave: Wave, from: float, to: float, time: float, gain: float, delay: float, attack: float, q: float) -> void:
	var layer: Layer = Layer.new()
	layer.wave = wave
	layer.from = from
	layer.to = to if to > 0.0 else from
	layer.time = time
	layer.gain = gain
	layer.delay = delay
	layer.attack = attack
	layer.q = q
	layers.append(layer)

class_name SoundSpec
extends RefCounted
## 1つの効果音の作り方。いくつかの層(録音・波・ノイズ)の重ね合わせと、鳴らし方。

enum Wave { SINE, SQUARE, SAWTOOTH, TRIANGLE, LOWPASS, HIGHPASS, BANDPASS, CLIP }


## 1つの層。高さは from から to へ、音の大きさは gain から無音へ変わる。LOWPASS から BANDPASS はノイズで、高さはフィルターのもの。
## CLIP は録音で、from が種類(SoundClips.Kind)、to が何番目か、time が録音の何秒目から鳴らすか、speed が回す速さ(高さの倍率)。
class Layer extends RefCounted:
	var wave: Wave
	var from: float
	var to: float
	var time: float
	var gain: float
	var delay: float
	var attack: float
	var q: float
	var speed: float = 1.0

	func numbers() -> Array:
		var made: Array = [wave, from, to, time, gain, delay, attack, q]
		if speed != 1.0:
			made.append(speed)
		return made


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
## 鳴らし分ける録音の数の上限。組み合わせて使う音では減らし、作っておく波形を増やしすぎない
var variety: int = 6
## 遠さや壁でこもる度合いの倍率。大きいほど高い音が残る
var bright: float = 1.0
## 鳴らす高さの倍率
var pitch: float = 1.0
## 同時に重ねる短い音。高さ(pitch)は変えず、大きさはこの音に従う(volume はこの音に対する倍率)。残響は付けない
var accent: SoundSpec = null
## ほかの人の足音か。聞き逃すと近づかれるので、gives_way の音より前に出す
var footstep: bool = false
## ほかの人の足音が鳴る間だけ、小さくして譲るか
var gives_way: bool = false


## 層の中身を1行の文字にしたもの。同じ文字なら同じ音。
func contents() -> String:
	var numbers: Array[Array] = []
	for layer: Layer in layers:
		numbers.append(layer.numbers())
	return str(numbers)


## 録音の何番目かを除いた中身。同じ種類の録音は響き方がほぼ同じなので、残響はこの文字ごとに1つだけ作る。
func family() -> String:
	var numbers: Array[Array] = []
	for layer: Layer in layers:
		var row: Array = layer.numbers()
		if layer.wave == Wave.CLIP:
			row[2] = 0
		numbers.append(row)
	return str(numbers)


## 鳴らし分けられる録音の数。録音を使わない音は 1。
func takes() -> int:
	var most: int = 1
	for layer: Layer in layers:
		if layer.wave == Wave.CLIP:
			most = maxi(most, SoundClips.count(int(layer.from) as SoundClips.Kind))
	return mini(most, variety)


## 録音の層。index は何番目の録音か。数を超えたら初めに戻る。skip 秒だけ飛ばして鳴らす。
func clip(kind: SoundClips.Kind, index: int, gain: float, delay: float = 0.0, skip: float = 0.0, speed: float = 1.0) -> void:
	_add(Wave.CLIP, kind, 0.0, skip, gain, delay, 0.0, 0.0)
	layers[-1].to = index % SoundClips.count(kind)
	layers[-1].speed = speed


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

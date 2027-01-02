class_name KillStyle
extends RefCounted
## 倒したときの見た目の強さ。続けて倒した段階ごとに派手にし、1人目が分身のときだけ控えめにする。懸賞金のかかった1位を倒したときは、どの段階よりも派手にする。数値はここだけで決める。

## 爆ぜる前に、形を止めて見せる秒。試合は止めず、絵だけを止める
const HOLD: float = 0.05

## 飛び散る血の粒の数と、飛ぶ速さ(m/秒)
var drops: int
var speed: float
## 床と壁に付く血の跡の数と、大きさ(半径 m)
var stains: int
var stain_size: float
## 爆発の大きさ(半径 m)
var blast: float
## 照準のまわりの印の大きさ(画面の長さ)と、外へ伸びる線の数
var mark: float
var rays: int
## 画面の縁の光の濃さ
var glow: float
## 画面の傾き(ラジアン)と、寄る割合。どちらも画面の中心は動かないので、狙いはずれない
var roll: float
var zoom: float
## 光の色。熱くなるように、白から濃いオレンジへ変える。赤は、自分が撃たれたときの縁の色と紛れるので使わない。懸賞金のときは、その人の輪郭の線と同じピンク寄りの赤
var color: int
## 照準から外へ広がる輪の数と、照準のまわりの印と縁の光を出しておく秒。懸賞金のときだけ、輪を出して長く残す
var rings: int
var seconds: float


func _init(numbers: Array, p_rings: int = 0, p_seconds: float = 0.5) -> void:
	drops = numbers[0]
	speed = numbers[1]
	stains = numbers[2]
	stain_size = numbers[3]
	blast = numbers[4]
	mark = numbers[5]
	rays = numbers[6]
	glow = numbers[7]
	roll = deg_to_rad(numbers[8])
	zoom = numbers[9]
	color = numbers[10]
	rings = p_rings
	seconds = p_seconds


static var _clone: KillStyle = KillStyle.new([16, 3.0, 2, 0.28, 0.75, 13.0, 0, 0.0, 0.0, 0.0, 0xffc98a])
static var _stages: Array[KillStyle] = [
	KillStyle.new([64, 5.2, 7, 0.55, 1.6, 24.0, 0, 0.30, 0.6, 0.020, 0xfff1dc]),
	KillStyle.new([84, 5.8, 9, 0.62, 1.95, 28.0, 4, 0.36, 0.8, 0.026, 0xffe07a]),
	KillStyle.new([108, 6.4, 11, 0.70, 2.3, 33.0, 8, 0.42, 1.0, 0.032, 0xffc62e]),
	KillStyle.new([136, 7.0, 13, 0.78, 2.7, 38.0, 12, 0.48, 1.2, 0.038, 0xffa012]),
	KillStyle.new([170, 7.8, 16, 0.88, 3.1, 44.0, 16, 0.55, 1.5, 0.045, 0xff7a00]),
]
static var _bounty: KillStyle = KillStyle.new([230, 8.8, 20, 1.0, 3.8, 52.0, 24, 0.85, 2.2, 0.065, Outline.WANTED_COLOR], 3, 0.9)


## stage は続けて倒した段階(KillStreak.stage)。2人目からは、分身でも本人と同じ強さにする。
static func of(clone: bool, stage: int, bounty: bool = false) -> KillStyle:
	if bounty:
		return _bounty
	return _clone if clone and stage <= 1 else _stages[clampi(stage, 1, _stages.size()) - 1]

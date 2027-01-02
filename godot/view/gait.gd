class_name Gait
extends RefCounted
## ほかの人の、歩き・走り・しゃがみ歩きの脚の動き。画面に映した位置の変わり方だけから決める。
## 決めるのは振りの大きさと向きだけで、体の部品を動かすのは Avatar。見た目だけで、当たり判定には関係しない。
## 拍子は足音と同じ数え方(Soundscape.Steps)で決め、足が着いたときに足音が鳴る。

## 脚の振り(付け根を軸にしたラジアン)
const SWING_WALK: float = 0.42
const SWING_RUN: float = 0.72
## 前へ運ぶ足を上げる高さ(m)
const LIFT_WALK: float = 0.06
const LIFT_RUN: float = 0.16
const LIFT_CROUCH: float = 0.07
## しゃがみ歩きで、前に折った脚を前後に出し入れする長さ(m)
const SHUFFLE: float = 0.13
## しゃがみ歩きの歩幅は、足音1回につき2歩。小さく速く動かす
const CROUCH_BEATS: int = 2
## 体の上下(m)。頭が当たり判定からずれて見えないよう、小さくする
const BOB_WALK: float = 0.02
const BOB_RUN: float = 0.035
## 走るときの前への傾きと、脚と逆に胴をひねる角度(ラジアン)
const LEAN: float = 0.22
const TWIST: float = 0.16
## 横や斜めに動くときに、腰を動く向きへ回す割合
const HIP_TURN: float = 0.6
## 動きの大きさが、いまの速さに追いつく速さ(1秒あたり)。止まると 0.3 秒ほどで静かに戻る
const SETTLE: float = 10.0

## 進んだ歩数。整数のときに足が着く。奇数は左、偶数は右
var beat: float = 0.0
## 歩きの大きさ。0 = 止まっている、1 = 歩く速さ以上
var pace: float = 0.0
## 走りの度合い。0 = 歩き、1 = 走り
var run: float = 0.0
## 腰を動く向きへ回す角度(ラジアン)
var hips: float = 0.0

var _steps: Soundscape.Steps = Soundscape.Steps.new()
var _crouch: float = 0.0
var _aloft: bool = false
var _backward: bool = false
## 前へ進んでいる度合い。後ろや横へ動くときは、前に傾けない
var _ahead: float = 0.0


## last から p まで、dt 秒で動いた。
func advance(p: Snapshot.PlayerView, last: Snapshot.PlayerView, dt: float) -> void:
	_crouch = p.crouch
	var gap: float = Footing.at(p.x, p.y, p.z).height
	_aloft = gap >= 0.15 if _aloft else gap > 0.5 # 足音と同じ歩数になるよう、Soundscape と同じ高さで見分ける
	var way: Vector2 = Vector2(p.x - last.x, p.z - last.z)
	var far: float = way.length()
	var stepping: bool = not _aloft and not p.sliding
	if stepping:
		_step(far, dt)
	var speed: float = far / dt if stepping and not p.airborne else 0.0
	var ease: float = 1.0 - exp(-SETTLE * dt)
	pace = lerpf(pace, clampf(speed / (Rules.CROUCH_SPEED if p.crouch > 0.5 else Rules.WALK_SPEED), 0.0, 1.0), ease)
	run = lerpf(run, clampf((speed - Rules.WALK_SPEED) / maxf(Rules.SPRINT_SPEED - Rules.WALK_SPEED, 0.1), 0.0, 1.0) * (1.0 - p.crouch), ease)
	var turn: float = 0.0
	if stepping and far > 1e-4:
		var side: float = way.dot(Vector2(cos(p.yaw), -sin(p.yaw))) / far
		_ahead = way.dot(Vector2(-sin(p.yaw), -cos(p.yaw))) / far
		if absf(_ahead) > 0.2: # 真横へ動くときに、前向きと後ろ向きが細かく入れ替わらないようにする
			_backward = _ahead < 0.0
		turn = atan2(side, -_ahead) if _backward else atan2(-side, _ahead)
	hips = lerpf(hips, turn * HIP_TURN, ease)


## 歩数を進める。歩き・走り・しゃがみが切り替わって足音の拍子とずれたら、飛ばずに少しずつ合わせる。
func _step(far: float, dt: float) -> void:
	_steps.add(far, dt, _crouch)
	if far < 1e-4:
		return
	var low: bool = _steps.stride == Soundscape.STRIDE_CROUCH
	var beats: int = CROUCH_BEATS if low else 1
	beat += far / _steps.stride * beats
	var around: float = 0.5 if low else 1.0 # しゃがみ歩きは、どちらの足が着いてもよい
	beat += wrapf(_steps.taken() * beats - beat, -around, around) * (1.0 - exp(-SETTLE * dt))


## side が 1 なら左脚、-1 なら右脚の、前(1)から後ろ(-1)までの位置。
func _reach(side: float) -> float:
	return -side * cos(PI * beat)


## 脚を前へ振る角度。
func swing(side: float) -> float:
	return lerpf(SWING_WALK, SWING_RUN, run) * pace * _reach(side) * (1.0 - _crouch)


## しゃがみ歩きで、脚を前へ出す長さ。
func shuffle(side: float) -> float:
	return SHUFFLE * pace * _crouch * _reach(side)


## 足を上げる高さ。前へ運んでいる間だけ上げる。後ろへ下がるときは、後ろへ運んでいる間に上げる。
func lift(side: float) -> float:
	var carried: float = side * sin(PI * beat) * (-1.0 if _backward else 1.0)
	return lerpf(lerpf(LIFT_WALK, LIFT_RUN, run), LIFT_CROUCH, _crouch) * pace * maxf(0.0, carried)


## 体の上下。足が着いたときに低く、脚がすれ違うときに高い。
func bob() -> float:
	return -lerpf(BOB_WALK, BOB_RUN, run) * pace * cos(TAU * beat) * (1.0 - 0.5 * _crouch)


func lean() -> float:
	return LEAN * run * maxf(0.0, _ahead)


func twist() -> float:
	return TWIST * lerpf(0.6, 1.0, run) * pace * _reach(1.0)

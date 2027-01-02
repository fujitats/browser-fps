class_name Leap
extends RefCounted
## ほかの人の、ジャンプ・落下・着地・ブリンクの体の動き。踏み切りで沈み、上る間は脚を引き寄せ、下りる間は伸ばし、着地で沈んで受ける。
## 空中かどうかは届いた状態から、上下の速さは画面に映した位置の変わり方から読む。見た目だけで、当たり判定には関係しない。

## 踏み切りと着地で体が沈む深さ(m)。頭が当たり判定からずれて見えないよう、小さくする
const PUSH: float = 0.05
const SINK: float = 0.07
## 踏み切りの動きを見せる秒
const PUSH_SECONDS: float = 0.1
## これより速く上がり始めたら、踏み切った(歩いて段から落ちたのではない)とみなす(m/秒)
const PUSH_SPEED: float = 2.0
## 上る間に引き寄せる脚の、前への振り(ラジアン)と上げる高さ(m)。左を右より高くする
const TUCK_SWING: Vector2 = Vector2(0.6, 0.2)
const TUCK_LIFT: Vector2 = Vector2(0.2, 0.13)
## これより速く落ちているときは、脚をばたつかせる(m/秒)
const LONG_FALL: float = 9.0
## これより速ければ、ブリンクしているとみなす(m/秒)。足音と同じ見分け方
const BLINK: float = 16.0

## 空中にいる度合い
var air: float = 0.0
## 体が沈んでいる深さ(m)
var squat: float = 0.0
## ブリンクで前へ飛んでいる度合い。後ろへなら負
var dash: float = 0.0

var _rise: float = 0.0
var _air_for: float = 0.0
var _fall: float = 0.0
var _impact: float = 0.0


## 動きをつながずに、いまの様子の姿勢にする。
func settle(p: Snapshot.PlayerView) -> void:
	air = 1.0 if p.airborne and not p.sliding else 0.0
	squat = 0.0
	dash = 0.0
	_rise = 0.0
	_air_for = PUSH_SECONDS # 途中から見えた人は、踏み切らせない
	_fall = 0.0
	_impact = 0.0


func advance(p: Snapshot.PlayerView, last: Snapshot.PlayerView, dt: float) -> void:
	var flying: bool = p.airborne and not p.sliding
	var rise: float = (p.y - last.y) / dt
	if flying:
		_air_for = 0.0 if not last.airborne else _air_for + dt
		_fall = maxf(_fall, -rise)
	elif _fall > 0.0:
		if _fall > PUSH_SPEED and not p.sliding: # 滑り込んだときは、滑る姿勢で受ける
			_impact = SINK * clampf(0.6 + Soundscape.landing(_fall, p.crouch), 0.0, 1.0)
		_fall = 0.0
	_impact *= exp(-7.0 * dt)
	var push: float = PUSH if flying and _air_for < PUSH_SECONDS and rise > PUSH_SPEED else 0.0
	squat = lerpf(squat, maxf(push, _impact), 1.0 - exp(-30.0 * dt))
	air = lerpf(air, 1.0 if flying else 0.0, 1.0 - exp(-16.0 * dt))
	_rise = lerpf(_rise, rise, 1.0 - exp(-20.0 * dt))
	var way: Vector3 = Vector3(p.x - last.x, maxf(0.0, p.y - last.y), p.z - last.z) / dt
	var ahead: float = way.dot(Vector3(-sin(p.yaw), 0.0, -cos(p.yaw))) / BLINK
	dash = lerpf(dash, clampf(ahead, -1.0, 1.0) if way.length() > BLINK and not p.sliding else 0.0, 1.0 - exp(-20.0 * dt))


## 脚を引き寄せる度合い。踏み切った直後は伸ばしておき、落ちるにつれてまた伸ばす。
func _tuck() -> float:
	return air * clampf((_rise + 5.0) / 7.0, 0.0, 1.0) * clampf(_air_for / PUSH_SECONDS, 0.0, 1.0)


## side は、左脚なら 1、右脚なら -1。脚を前へ振る角度。
func swing(side: float) -> float:
	var reach: float = _tuck() * (TUCK_SWING.x if side > 0.0 else TUCK_SWING.y)
	reach += (air - _tuck()) * 0.14 * side # 下りる間は、前後に軽く開いて着地に備える
	reach += air * 0.25 * side * sin(_air_for * 11.0) * clampf((-_rise - LONG_FALL) / 4.0, 0.0, 1.0)
	return reach + squat / SINK * 0.22 * (1.0 - air) - dash * 0.55


func lift(side: float) -> float:
	return _tuck() * (TUCK_LIFT.x if side > 0.0 else TUCK_LIFT.y)


func lean() -> float:
	return squat / SINK * 0.2 + dash * 0.3

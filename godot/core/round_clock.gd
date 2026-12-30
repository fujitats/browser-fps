class_name RoundClock
extends RefCounted
## ラウンドの進み。戦う時間と、結果を見せる時間を繰り返す。JS 版にはない、Godot 版だけの決まり。
## 進めるのは試合の正本(GameWorld)だけで、画面と参加者は届いた写しを見る。

## 1ラウンドの長さ(秒)
const PLAY_SECONDS: float = 300.0
## ラウンドの後、結果を見せて全員が止まる長さ(秒)
const RESULT_SECONDS: float = 8.0

## 何回目のラウンドか(1 から)。地図の順番もこれで決まるので、途中から入った人も同じになる
var number: int = 1
## 結果を見せている間か
var resting: bool = false
## 戦う時間か、結果を見せる時間の残り(秒)
var left: float = PLAY_SECONDS
## このラウンドから先の長さ。短くするのは、テストと開発のときだけ
var _play_seconds: float = PLAY_SECONDS


## 今のラウンドから、長さを変える。
func set_length(seconds: float) -> void:
	_play_seconds = seconds
	if not resting:
		left = seconds


## 時間を進める。次のラウンドが始まったら true。
func advance(dt: float) -> bool:
	left -= dt
	if left > 1e-6: # 足し引きの誤差で、1回ぶん遅れないようにする
		return false
	resting = not resting
	left = RESULT_SECONDS if resting else _play_seconds
	if resting:
		return false
	number += 1
	return true


func copy() -> RoundClock:
	var c: RoundClock = RoundClock.new()
	c.number = number
	c.resting = resting
	c.left = left
	return c

class_name RoundClock
extends RefCounted
## ラウンドの進み。戦う時間と、結果を見せる時間を繰り返す。
## 進めるのは試合の正本(GameWorld)だけで、画面と参加者は届いた写しを見る。

## 1ラウンドの長さ(秒)
static var PLAY_SECONDS: float = 300.0
## ラウンドの後、結果を見せて全員が止まる長さ(秒)
static var RESULT_SECONDS: float = 8.0

## 何回目のラウンドか(1 から)。地図の順番もこれで決まるので、途中から入った人も同じになる
var number: int = 1
## 結果を見せている間か
var resting: bool = false
## 戦う時間か、結果を見せる時間の残り(秒)
var left: float = PLAY_SECONDS
## set_length で決めた、このラウンドから先の長さ。0 なら PLAY_SECONDS に従う。決めるのは、テストと開発のときだけ
var _fixed_seconds: float = 0.0
## いまの時間(戦う・結果を見せる)の、始めからの長さ
var _length: float = PLAY_SECONDS


## 今のラウンドから、長さを変える。
func set_length(seconds: float) -> void:
	_fixed_seconds = seconds
	if not resting:
		left = seconds
		_length = seconds


## 決まりの数値が変わったとき、過ぎた時間はそのままで、残りを新しい長さに合わせる。
func fit_rules() -> void:
	left = maxf(0.0, left + _full_length() - _length)
	_length = _full_length()


func _full_length() -> float:
	if resting:
		return RESULT_SECONDS
	return _fixed_seconds if _fixed_seconds > 0.0 else PLAY_SECONDS


## 時間を進める。次のラウンドが始まったら true。
func advance(dt: float) -> bool:
	left -= dt
	if left > 1e-6: # 足し引きの誤差で、1回ぶん遅れないようにする
		return false
	resting = not resting
	_length = _full_length()
	left = _length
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

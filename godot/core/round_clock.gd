class_name RoundClock
extends RefCounted
## ラウンドの進み。戦う時間・結果を見せる時間・次のマップを投票で選ぶ時間を繰り返す。
## 進めるのは試合の正本(GameWorld)だけで、画面と参加者は届いた写しを見る。

## 1ラウンドの長さ(秒)
static var PLAY_SECONDS: float = 300.0
## ラウンドの後、結果を見せて全員が止まる長さ(秒)
static var RESULT_SECONDS: float = 8.0
## 結果の後、次のマップの投票を受け付ける長さ(秒)。この間も全員が止まる
static var VOTE_SECONDS: float = 10.0
## 次のラウンドの初めに、投票で決まったマップを知らせる長さ(秒)。試合はもう始まっている
const NEWS_SECONDS: float = 4.0
## 部屋のルールでラウンドを短くしたとき、急に終わらないように残す長さ(秒)
const SHORTENED_SECONDS: float = 30.0

## 何回目のラウンドか(1 から)
var number: int = 1
## ラウンドの合間か。結果を見せている間と、投票の間の両方
var resting: bool = false
## 合間のうち、投票を受け付けている間か
var voting: bool = false
## 投票で決まったマップを知らせる残り(秒)。0 なら知らせない
var news_left: float = 0.0
## いまの時間(戦う・結果を見せる・投票)の残り(秒)
var left: float = PLAY_SECONDS
## set_length で決めた、このラウンドから先の長さ。0 なら PLAY_SECONDS に従う。決めるのは、テストと開発のときだけ
var _fixed_seconds: float = 0.0
## いまの時間(戦う・結果を見せる・投票)の、始めからの長さ
var _length: float = PLAY_SECONDS
## 急に終わらないように、残りに足した秒。長さを戻したとき、その分が残らないように引く
var _extra: float = 0.0


## 今のラウンドから、長さを変える。
func set_length(seconds: float) -> void:
	_fixed_seconds = seconds
	if not resting:
		left = seconds
		_length = seconds
		_extra = 0.0


## 決まりの数値が変わったとき、過ぎた時間はそのままで、残りを新しい長さに合わせる。
func fit_rules() -> void:
	var due: float = left - _extra + _full_length() - _length
	left = maxf(0.0, due)
	_extra = left - due
	_length = _full_length()
	if voting and MapVote.FIXED != 0: # 投票の途中でマップが決まったので、待たずに始める
		left = 0.0


## 戦っている間の残りが seconds より短ければ、そこまで延ばす。
func keep_at_least(seconds: float) -> void:
	if not resting and left < seconds:
		_extra += seconds - left
		left = seconds


func _full_length() -> float:
	if resting:
		return VOTE_SECONDS if voting else RESULT_SECONDS
	return _fixed_seconds if _fixed_seconds > 0.0 else PLAY_SECONDS


## 時間を進める。次のラウンドが始まったら true。
func advance(dt: float) -> bool:
	left -= dt
	news_left = maxf(0.0, news_left - dt)
	if left > 1e-6: # 足し引きの誤差で、1回ぶん遅れないようにする
		return false
	# 戦う → 結果 → 投票 → 戦う。マップが決まっていれば、投票を飛ばす
	var voted: bool = voting or (resting and MapVote.FIXED != 0)
	voting = resting and not voted
	resting = not voted
	_length = _full_length()
	_extra = 0.0
	left = _length
	if resting:
		return false
	number += 1
	news_left = NEWS_SECONDS
	return true


## 戦っている間はラウンドの残り、合間は次のラウンドまでの残り(秒)。結果を見せている間は、この後に投票があれば、その時間も入れる。
func until_change() -> float:
	return left + (VOTE_SECONDS if resting and not voting and MapVote.FIXED == 0 else 0.0)


func copy() -> RoundClock:
	var c: RoundClock = RoundClock.new()
	c.number = number
	c.resting = resting
	c.voting = voting
	c.news_left = news_left
	c.left = left
	return c

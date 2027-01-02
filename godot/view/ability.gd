class_name Ability
extends RefCounted
## 能力のアイコンに出す状態の計算。描き方は知らない。

## 使える / 効果中 / 待ち時間中 / 倒れていて使えない
enum State { READY, ACTIVE, COOLING, OFF }

var state: State = State.READY
## 縁を塗る割合。待ち時間中は 0 から 1 へ戻り、効果中は 1 から 0 へ減る
var fill: float = 1.0
## 画面に出す残り秒数。0 なら出さない
var seconds: int = 0
## 今使える回数。-1 なら出さない
var uses: int = -1


static func _of(alive: bool, wait: float, interval: float, effect: float = 0.0, effect_time: float = 1.0) -> Ability:
	var now: Ability = Ability.new()
	if alive and effect > 0.0:
		now.state = State.ACTIVE
		now.fill = clampf(effect / effect_time, 0.0, 1.0)
		return now
	now.state = State.OFF if not alive else State.COOLING if wait > 0.0 else State.READY
	now.fill = 1.0 - clampf(wait / interval, 0.0, 1.0)
	now.seconds = ceili(wait)
	return now


## effect は影が見えている残り秒数。倒れている間も待ち時間は進む。
static func scan(alive: bool, wait: float, effect: float) -> Ability:
	return _of(alive, wait, Rules.SCAN_INTERVAL, effect, Rules.SCAN_SHOW_TIME)


## サーチのほかのスキル。interval は最後に使ったスキルの待ち時間の長さ、effect は効果の残り秒。
static func skill(alive: bool, wait: float, interval: float, effect: float, effect_time: float) -> Ability:
	return _of(alive, wait, interval, effect, effect_time)


## ためられるのは1回。倒れると待ち時間は止まり、復活で消えるので、倒れている間は秒数を出さない。
static func blink(alive: bool, wait: float) -> Ability:
	var now: Ability = _of(alive, wait if alive else 0.0, Rules.BLINK_INTERVAL)
	now.uses = 1 if now.state == State.READY else 0
	return now


## 使えるようになった瞬間か。最初の表示(before が null)では光らせない。
static func became_ready(before: Ability, now: Ability) -> bool:
	return before != null and before.state != State.READY and now.state == State.READY

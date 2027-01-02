class_name Rules
extends RefCounted
## ゲームの数値。正解の記録(tests/golden/golden.json)と食い違うと tests/unit/test_golden.gd が止める。
## わざと変えたときは tests/export_golden.gd で記録し直す。
## static var のものは、デバッグの画面で遊びながら変えられる。変えてよいのは Tuning だけで、ここに書いた値が既定の値になる。

static var MAX_HP: int = 100
static var BODY_DAMAGE: int = 25
static var HEAD_DAMAGE: int = 50
## スコープの一発の、弾1発の、0m での威力。使った弾の数だけ掛けるので、通常の射撃より低くする
static var SCOPED_BODY_DAMAGE: int = 5
static var SCOPED_HEAD_DAMAGE: int = 10
## 通常の射撃の、距離による威力の減り方。0m から滑らかに減り、FALLOFF_END m 以上は FALLOFF_MIN 倍
static var FALLOFF_END: float = 40.0
static var FALLOFF_MIN: float = 0.4
## スコープの一発は、同じ減り方を距離だけこの倍率に引き伸ばす。2 なら、通常の射撃が 20m で受ける減りを 40m で受ける
static var SCOPED_FALLOFF_STRETCH: float = 2.0
static var MAGAZINE: int = 12
static var FIRE_INTERVAL: float = 0.18
static var RELOAD_TIME: float = 1.4
## 倒されてから、何もしなくても復活するまでの秒。人は、待たずに Space で復活できる
static var RESPAWN_DELAY: float = 3.0
## 復活してから無敵でいられる秒。左右どちらかのクリックか、撃った時点で先に終わる
static var GUARD_TIME: float = 5.0
## 部屋に入れる人の数と、1人用・部屋に出るボットの数。人の数は、部屋に入るときに比べる版(Wire.VERSION)に入るので、デバッグの画面では変えられない
const MAX_HUMANS: int = 4
static var SOLO_BOTS: int = 3
static var ROOM_BOTS: int = 3
## 立って動く速さ。歩きはなく、撃っている間も、横や後ろへも、いつもこの速さ
static var SPRINT_SPEED: float = 9.0
static var CROUCH_SPEED: float = 3.0
## 跳ばずに上り下りできる段差
const STEP_HEIGHT: float = 0.45
## 立つ・しゃがむの切り替えにかかる秒
const CROUCH_TIME: float = 0.12
## 滑り出しの速さ。SLIDE_FRICTION ずつ落ち、CROUCH_SPEED まで落ちたら終わる
static var SLIDE_SPEED: float = 10.5
static var SLIDE_FRICTION: float = 7.0
## 続けて滑って走るより速くならないための間隔
static var SLIDE_INTERVAL: float = 1.5
static var JUMP_SPEED: float = 7.0
## 空中でもう一度跳ぶと、BLINK_TIME 秒だけこの速さになる
static var BLINK_SPEED: float = 24.0
static var BLINK_TIME: float = 0.15
## ブリンクの終わりに残る、上下の速さの上限。地面から5m未満に収まる値
const BLINK_CARRY: float = 2.0
static var BLINK_INTERVAL: float = 2.0
static var GRAVITY: float = 20.0
const RANGE: float = 100.0
## 撃ち続けたときに弾が散る半径(ラジアン)。10m 先で約50cm
static var SPREAD_MAX: float = 0.05
## 1回撃つごとの広がり。8回で最大になる
static var SPREAD_PER_SHOT: float = 1.0 / 8.0
## 最後に撃ってから戻り始めるまでの秒。FIRE_INTERVAL より長くして、連射中は戻さない
static var SPREAD_DELAY: float = 0.3
## 1秒に戻る割合。最大からは0.4秒で戻りきる
static var SPREAD_RECOVERY: float = 2.5
static var SPREAD_CROUCH: float = 0.6
static var SPREAD_AIR: float = 1.5
## 最も広がったときに、通常の射撃1回で同時に出る弾の数。撃ち始めは1発で、広がりに比例して増える(Spread.pellets)。1 なら増えない
static var PELLETS_MAX: int = 9

## サーチ(E キー)。見つけた位置を表示する秒、次に使えるまでの秒。届く距離に限りはない
static var SCAN_SHOW_TIME: float = 3.0
static var SCAN_INTERVAL: float = 12.0

## 体の寸法(m)
const RADIUS: float = 0.4
const HEIGHT: float = 1.8
const EYE: float = 1.6
const NECK: float = 1.4
const HEAD_RADIUS: float = 0.27
const CROUCH_DROP: float = 0.6
const CROUCH_EYE_DROP: float = 0.5


## 弾が1発だけのときの威力。distance は撃った場所から当たった場所まで。scoped はスコープの一発か。ショットガンは Shotgun.bullet_damage。
static func bullet_damage(head: bool, distance: float, scoped: bool) -> int:
	var full: int = HEAD_DAMAGE if head else BODY_DAMAGE
	var end: float = FALLOFF_END
	if scoped:
		full = SCOPED_HEAD_DAMAGE if head else SCOPED_BODY_DAMAGE
		end *= SCOPED_FALLOFF_STRETCH
	return roundi(full * (1.0 - falloff(distance, end)))


## 離れて減る威力の割合。0m で 0、end m 以上で 1 - FALLOFF_MIN。end を省くと、通常の射撃の減り方。
static func falloff(distance: float, end: float = FALLOFF_END) -> float:
	return smoothstep(0.0, end, distance) * (1.0 - FALLOFF_MIN)


## 同時に出た pellets 発の威力を、当たった相手ごとに分ける。sums は、相手ごとの、当たった弾それぞれの bullet_damage の合計。
## 体力は整数なので、丸めるのは射撃全体を合わせた後の1回だけ。余りの大きい相手から 1 ずつ足して、その合計に合わせる。
## 何人に分かれても、全部当たったときの合計は、弾が1発だけのときを超えない。
static func share_damage(sums: Array[int], pellets: int) -> Array[int]:
	var total: int = 0
	var shares: Array[int] = []
	var order: Array[int] = []
	for i: int in sums.size():
		total += sums[i]
		shares.append(floori(float(sums[i]) / pellets))
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: # 余りが同じなら、先に並んでいるほう
		return sums[a] % pellets > sums[b] % pellets or (sums[a] % pellets == sums[b] % pellets and a < b))
	var left: int = roundi(float(total) / pellets)
	for share: int in shares:
		left -= share
	for i: int in left:
		shares[order[i]] += 1
	return shares

class_name Rules
extends RefCounted
## ゲームの数値。JS 版 js/core/rules.js の RULES・js/core/scan.js の SCAN・js/core/physics.js の BODY と同じ値。
## Godot 版だけの数値は BODY_SHOT_MAX だけで、tools/golden.mjs の同じ名前の数値と合わせる。
## 食い違うと tests/unit/test_rules.gd が止める。

const MAX_HP: int = 100
const BODY_DAMAGE: int = 25
const HEAD_DAMAGE: int = 50
## 頭以外に当たった1回の射撃で減る体力の上限。スコープの一発で残弾をまとめても、満タンの相手を倒すには2回当てる
const BODY_SHOT_MAX: int = 50
## 距離による威力の減り方。FALLOFF_START m までは満額、FALLOFF_END m 以上は FALLOFF_MIN 倍
const FALLOFF_START: float = 15.0
const FALLOFF_END: float = 40.0
const FALLOFF_MIN: float = 0.4
const MAGAZINE: int = 12
const FIRE_INTERVAL: float = 0.18
const RELOAD_TIME: float = 1.4
## 倒されてから、何もしなくても復活するまでの秒。Godot 版の人は、待たずに Space で復活できる
const RESPAWN_DELAY: float = 3.0
## 復活してから無敵でいられる秒。左右どちらかのクリックか、撃った時点で先に終わる
const GUARD_TIME: float = 5.0
const MAX_HUMANS: int = 6
const SOLO_BOTS: int = 3
const ROOM_BOTS: int = 2
const WALK_SPEED: float = 6.0
const SPRINT_SPEED: float = 9.0
const CROUCH_SPEED: float = 3.0
## 跳ばずに上り下りできる段差
const STEP_HEIGHT: float = 0.45
## 立つ・しゃがむの切り替えにかかる秒
const CROUCH_TIME: float = 0.12
## 滑り出しの速さ。SLIDE_FRICTION ずつ落ち、CROUCH_SPEED まで落ちたら終わる
const SLIDE_SPEED: float = 10.5
const SLIDE_FRICTION: float = 7.0
## 続けて滑って走るより速くならないための間隔
const SLIDE_INTERVAL: float = 1.5
const JUMP_SPEED: float = 7.0
## 空中でもう一度跳ぶと、BLINK_TIME 秒だけこの速さになる
const BLINK_SPEED: float = 24.0
const BLINK_TIME: float = 0.15
## ブリンクの終わりに残る、上下の速さの上限。地面から5m未満に収まる値
const BLINK_CARRY: float = 2.0
const BLINK_INTERVAL: float = 2.0
const GRAVITY: float = 20.0
const RANGE: float = 100.0
## 撃ち続けたときに弾が散る半径(ラジアン)。10m 先で約50cm
const SPREAD_MAX: float = 0.05
## 1発ごとの広がり。8発で最大になる
const SPREAD_PER_SHOT: float = 1.0 / 8.0
## 最後に撃ってから戻り始めるまでの秒。FIRE_INTERVAL より長くして、連射中は戻さない
const SPREAD_DELAY: float = 0.3
## 1秒に戻る割合。最大からは0.4秒で戻りきる
const SPREAD_RECOVERY: float = 2.5
const SPREAD_CROUCH: float = 0.6
const SPREAD_AIR: float = 1.5

## サーチ(E キー)。届く距離(m)、見つけた位置を表示する秒、次に使えるまでの秒
const SCAN_RANGE: float = 25.0
const SCAN_SHOW_TIME: float = 3.0
const SCAN_INTERVAL: float = 12.0

## 体の寸法(m)
const RADIUS: float = 0.4
const HEIGHT: float = 1.8
const EYE: float = 1.6
const NECK: float = 1.4
const HEAD_RADIUS: float = 0.27
const CROUCH_DROP: float = 0.6
const CROUCH_EYE_DROP: float = 0.5


## 弾1発の威力。distance は撃った場所から当たった場所まで。
static func bullet_damage(head: bool, distance: float) -> int:
	var far: float = clampf((distance - FALLOFF_START) / (FALLOFF_END - FALLOFF_START), 0.0, 1.0)
	return roundi((HEAD_DAMAGE if head else BODY_DAMAGE) * (1.0 - far * (1.0 - FALLOFF_MIN)))


## 1回の射撃の威力。bullets はその射撃で使った弾の数。頭以外には上限がある。
static func shot_damage(head: bool, distance: float, bullets: int) -> int:
	var amount: int = bullet_damage(head, distance) * bullets
	return amount if head else mini(BODY_SHOT_MAX, amount)

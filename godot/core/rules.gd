class_name Rules
extends RefCounted
## ゲームの数値。JS 版 js/core/rules.js の RULES・js/core/scan.js の SCAN・js/core/physics.js の BODY と同じ値。
## Godot 版だけの数値は SCOPED_BODY_DAMAGE・SCOPED_HEAD_DAMAGE・SCOPED_FALLOFF_STRETCH と、人とボットの数(MAX_HUMANS・SOLO_BOTS・ROOM_BOTS)で、tools/golden.mjs の数値と合わせる。
## 距離による威力の減り方も Godot 版だけの決まりで、JS 版の falloffStart に当たる数値はない。
## 食い違うと tests/unit/test_rules.gd が止める。

const MAX_HP: int = 100
const BODY_DAMAGE: int = 25
const HEAD_DAMAGE: int = 50
## スコープの一発の、弾1発の、0m での威力。使った弾の数だけ掛けるので、通常の射撃より低くする
const SCOPED_BODY_DAMAGE: int = 5
const SCOPED_HEAD_DAMAGE: int = 10
## 通常の射撃の、距離による威力の減り方。0m から滑らかに減り、FALLOFF_END m 以上は FALLOFF_MIN 倍
const FALLOFF_END: float = 40.0
const FALLOFF_MIN: float = 0.4
## スコープの一発は、同じ減り方を距離だけこの倍率に引き伸ばす。2 なら、通常の射撃が 20m で受ける減りを 40m で受ける
const SCOPED_FALLOFF_STRETCH: float = 2.0
const MAGAZINE: int = 12
const FIRE_INTERVAL: float = 0.18
const RELOAD_TIME: float = 1.4
## 倒されてから、何もしなくても復活するまでの秒。Godot 版の人は、待たずに Space で復活できる
const RESPAWN_DELAY: float = 3.0
## 復活してから無敵でいられる秒。左右どちらかのクリックか、撃った時点で先に終わる
const GUARD_TIME: float = 5.0
## 部屋に入れる人の数と、1人用・部屋に出るボットの数。広いマップに合わせて、どれも JS 版(6・3・2)より多い
const MAX_HUMANS: int = 8
const SOLO_BOTS: int = 7
const ROOM_BOTS: int = 3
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

## サーチ(E キー)。見つけた位置を表示する秒、次に使えるまでの秒。JS 版と違い、届く距離に限りはない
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


## 弾1発の威力。distance は撃った場所から当たった場所まで。scoped はスコープの一発か。
static func bullet_damage(head: bool, distance: float, scoped: bool) -> int:
	var full: int = HEAD_DAMAGE if head else BODY_DAMAGE
	var end: float = FALLOFF_END
	if scoped:
		full = SCOPED_HEAD_DAMAGE if head else SCOPED_BODY_DAMAGE
		end *= SCOPED_FALLOFF_STRETCH
	return roundi(full * (1.0 - smoothstep(0.0, end, distance) * (1.0 - FALLOFF_MIN)))

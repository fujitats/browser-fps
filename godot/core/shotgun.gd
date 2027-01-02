class_name Shotgun
extends RefCounted
## ショットガン(右クリックを短く押す)の決まり。スコープの一発と同じく、残っている弾をすべて使う。
## 散弾が全部当たったときの合計は、bullet_damage に使った弾の数を掛けたもの。
## static var のものは、デバッグの画面で変えられる(Tuning)。

## 1回で出る散弾の数。連射で出る弾の最大(Rules.PELLETS_MAX)と同じにして、通信の大きさを増やさない
static var PELLETS: int = 9
## 散る範囲の半径(ラジアン)。10m 先で約80cm。姿勢や連射では変わらない
static var SPREAD: float = 0.08
## 右クリックをこの秒数だけ押し続けたら、スコープを覗く。これより短く離したら、ショットガンを撃つ
static var HOLD: float = 0.18
## 使った弾1発の、0m での威力。使った弾の数を掛け、散弾の数で分ける
static var BODY_DAMAGE: int = 10
static var HEAD_DAMAGE: int = 20
## 離れて減る割合が、同じ距離の通常の射撃の何倍か。2 なら、通常の射撃が3割減る 20m で6割減る。減りきったら 0 になる
static var FALLOFF_SCALE: float = 2.0


## 使った弾1発の威力。distance は撃った場所から当たった場所まで。
static func bullet_damage(head: bool, distance: float) -> int:
	return roundi((HEAD_DAMAGE if head else BODY_DAMAGE) * maxf(0.0, 1.0 - Rules.falloff(distance) * FALLOFF_SCALE))

class_name Shotgun
extends RefCounted
## ショットガン(右クリックを短く押す)の決まり。スコープの一発と同じく、残っている弾をすべて使う。
## 散弾が全部当たったときの合計は、同じ距離・同じ残り弾数の、スコープの一発と同じ。威力の数値は Rules の SCOPED_ のものを使い、ここには持たない。
## static var のものは、デバッグの画面で変えられる(Tuning)。

## 1回で出る散弾の数。連射で出る弾の最大(Rules.PELLETS_MAX)と同じにして、通信の大きさを増やさない
static var PELLETS: int = 9
## 散る範囲の半径(ラジアン)。10m 先で約80cm。姿勢や連射では変わらない
static var SPREAD: float = 0.08
## 右クリックをこの秒数だけ押し続けたら、スコープを覗く。これより短く離したら、ショットガンを撃つ
static var HOLD: float = 0.18

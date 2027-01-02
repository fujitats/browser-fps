class_name Clone
extends RefCounted
## 倒された人とボットの分身の決まり。倒されるたびに、そのときの順位(Ranking)と同じ数が、LIMIT 体まで出て、前の分身と入れ替わる。体力の上限は本人の HP_SHARE 倍で、出た直後も無敵にならない。
## 変えたいときは、ここの数値だけを直す。変えたら tests/export_golden.gd で記録し直す。

## 1人が一度に持てる数。これより下の順位でも、この数までしか出ない
static var LIMIT: int = 4
## 体力の上限が、本人(Rules.MAX_HP)の何倍か
const HP_SHARE: float = 0.5
## 体の見た目は持ち主と同じなので(違うのは敵の輪郭の線の色だけ)、撃破の表示・倒されたときの表示・倒した記録では、この名前で分身だと分かる
const NAME: String = "%sの分身"
## 倒れている間だけ、自分の分身の体(足元から頭まで)が視点からこの距離(m)より近ければ描かない。そばを通ると、視点が体の中に入る。
## 生きている間は、弾を遮る分身が見えるように、近くても描く
const HIDE_WITHIN: float = 1.5


## 本人の体力の上限が full のときの、分身の体力の上限。
static func max_hp(full: int = Rules.MAX_HP) -> int:
	return maxi(1, roundi(full * HP_SHARE))


## 分身の強さ。設定でふつうのボットの強さを変えても、分身は撃ち方もスキルの使い方も、いつも「中」のまま。
static func strength() -> BotStrength:
	return BotStrength.medium()

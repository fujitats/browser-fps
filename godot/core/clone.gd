class_name Clone
extends RefCounted
## 倒されたプレイヤーの分身のボットの決まり。変えたいときは、ここの数値だけを直す。Godot 版だけのもので、tools/golden.mjs の CLONE と合わせる。

## 1人が同時に持てる数。超えるときは、古いものから消す
const LIMIT: int = 1
const HP: int = Rules.MAX_HP
const NAME: String = "%sの分身"
## 見た目。持ち主と同じ体を、この濃さで透かし、この色をこの割合だけ混ぜる
const OPACITY: float = 0.6
const TINT: int = 0xb9a5ff
const TINT_SHARE: float = 0.3
## 倒れている間だけ、自分の分身の体(足元から頭まで)が視点からこの距離(m)より近ければ描かない。倒された所に出るので、描くと視点が体の中に入る。
## 生きている間は、弾を遮る分身が見えるように、近くても描く
const HIDE_WITHIN: float = 1.5


## 分身の強さ。ふつうのボットの強さを変えても、分身はいつも「中」のまま。
static func strength() -> BotStrength:
	return BotStrength.medium()

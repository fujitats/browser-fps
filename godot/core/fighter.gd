class_name Fighter
extends Body
## 試合に出ている1人(人かボット)の、判定に使う状態。

## 体の色。人もボットも分身も、全員同じにする。人ごとに変えると、同じ色が2人いることや見慣れない色から、分身だと分かってしまう
const BODY_COLOR: int = 0xe2574c

var id: int
var name: String
var bot: bool
var color: int = BODY_COLOR
var yaw: float = 0.0
var pitch: float = 0.0
var hp: int = Rules.MAX_HP
var alive: bool = true
var kills: int = 0
var deaths: int = 0
## 何回目の命か。復活する前の古い知らせを見分ける
var life: int = 0
var respawn_at: float = 0.0
## 復活した後か、分身が出た後の無敵が終わる時刻
var guard_until: float = 0.0
var scan_ready_at: float = 0.0
var weapon: Weapon
var brain: BotBrain = null
## このボットだけの強さ。null なら、試合の設定(GameWorld.bot_level)に従う
var strength: BotStrength = null
## 分身なら、持ち主の番号。0 なら分身ではない
var owner: int = 0
## 分身が出た時刻。これより前の画面を見て撃った弾は当たらない
var born_at: float = 0.0


## 分身と持ち主、同じ持ち主の分身どうしか。味方の間では、分身は攻撃しない。
func is_ally(other: Fighter) -> bool:
	return side() == other.side()


func side() -> int:
	return owner if owner != 0 else id

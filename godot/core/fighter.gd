class_name Fighter
extends Body
## 試合に出ている1人(人かボット)の、判定に使う状態。

var id: int
var name: String
var bot: bool
var color: int
var yaw: float = 0.0
var pitch: float = 0.0
var hp: int = Rules.MAX_HP
var alive: bool = true
var kills: int = 0
var deaths: int = 0
## 何回目の命か。復活する前の古い知らせを見分ける
var life: int = 0
var respawn_at: float = 0.0
## 復活後の無敵が終わる時刻
var guard_until: float = 0.0
var scan_ready_at: float = 0.0
var weapon: Weapon
var brain: BotBrain = null
## このボットだけの強さ。null なら、試合の設定(GameWorld.bot_level)に従う
var strength: BotStrength = null

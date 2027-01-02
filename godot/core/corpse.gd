class_name Corpse
extends Body
## 倒されたプレイヤー・ボット・その分身の、その場に残る体。触れた1人が吸収して、体力と弾を戻す。分身の体も、効果・残る時間・消え方・見た目は本人と同じ。
## だれが吸収できるか・置き方・消え方は Corpses が決める。変えたいときは、まずここの数値を直す。

## 吸収すると戻る体力。Rules.MAX_HP は超えない
static var HEAL: int = 20
## 倒されてから消えるまでの秒
static var SECONDS: float = 15.0
## 体の真ん中からこの距離(m)まで近づくと、触れたことになる
static var REACH: float = 1.3
## 触れたことになる、足元の高さの違い(m)。上や下の階からは届かない
const REACH_HEIGHT: float = 1.2
## 倒れきって、吸収できるようになるまでの秒。目の前で倒した相手から、その場ですぐには戻らないようにする
const READY: float = 0.6
## 消える前に、薄くなって知らせる秒
const FADE: float = 4.0

var id: int
var yaw: float = 0.0
## 倒された人の見た目
var color: int
var skin: int = Skins.PLAIN
var tint: int = 0
## 頭を撃たれて倒され、頭がなくなったか
var headless: bool = false
## 消えるまでの残りの秒
var left: float = SECONDS
var age: float = 0.0


static func of(player: Fighter) -> Corpse:
	var made: Corpse = Corpse.new()
	made.x = player.x
	made.y = player.y
	made.z = player.z
	made.yaw = player.yaw
	made.color = player.color
	made.skin = player.skin
	made.tint = player.tint
	made.on_ground = false # 空中で倒されたら、床まで落ちる
	made.crouch = 1.0 # 倒れた体は低い
	return made


func is_ready() -> bool:
	return age >= READY


## player が触れているか。壁や床の向こうからは触れられない。
func touches(player: Fighter) -> bool:
	if absf(player.y - y) > REACH_HEIGHT or distance_to(player) > REACH:
		return false
	var from: PackedFloat64Array = PackedFloat64Array([x, y + 0.3, z])
	var way: PackedFloat64Array = PackedFloat64Array([player.x - x, player.y + 0.6 - y, player.z - z])
	var far: float = sqrt(way[0] ** 2 + way[1] ** 2 + way[2] ** 2)
	for i: int in 3:
		way[i] /= far
	return BodyPhysics.blocker(from, way, far) == null


## 水平の距離。
func distance_to(body: Body) -> float:
	return sqrt((body.x - x) ** 2 + (body.z - z) ** 2)

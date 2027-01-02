class_name GameEvent
extends RefCounted
## 試合で起きたこと。画面と音はこれを受け取って動く。使わない欄は初期値のまま。

enum Kind { SHOT, HIT, KILL, SCAN, SCANNED, JOINED, LEFT, SKILL, ABSORB }


## サーチで見つけた相手の、押した瞬間の位置と姿勢。
class Mark extends RefCounted:
	var id: int
	var life: int
	var x: float
	var y: float
	var z: float
	var crouch: float


var kind: Kind
## 0 でなければ、その人だけに届ける
var only: int = 0
## 撃った人・倒した人・体を吸収した人
var by: int = 0
## 当たった人・倒された人
var target: int = 0
## 撃った時点の、撃った人の目の位置(SHOT と HIT)。ABSORB では、吸収された体があった所(足元)
var from: PackedFloat64Array = PackedFloat64Array()
var to: PackedFloat64Array = PackedFloat64Array()
## 連射かショットガンで同時に出た弾の、to のほかの着弾点(SHOT)。to には、人に当たった弾か、いちばん近くに届いた弾が入る
var more: Array[PackedFloat64Array] = []
var scoped: bool = false
## ショットガンか。scoped と両方が true になることはない
var shotgun: bool = false
## 使った弾の数。連射で同時に出る弾が増えても、減るのは1発
var bullets: int = 0
## 頭に当てたことにするか(HIT)。1回の射撃で何人に当たっても、射撃全体で1つに決まる
var head: bool = false
var amount: int = 0
## 同時に出た弾のうち、当たった数(HIT)
var hits: int = 1
var by_name: String = ""
var target_name: String = ""
## 倒した人(JOINED と LEFT では、出入りした人)と、倒された人の見た目。届くころには試合にいないことがあるので、名前と一緒に運ぶ
var by_look: SkinLook = null
var target_look: SkinLook = null
## 倒されたのが分身か
var target_clone: bool = false
## 倒した側に入った点(0.1 点が 1)。自分の分身を倒したときは 0
var gained: int = 0
## 倒されたのが、懸賞金のかかった1位か(KILL)
var bounty: bool = false
## 吸収された体の番号(Corpse.id)
var corpse: int = 0
## 吸収した人の体力が、実際に戻った量
var healed: int = 0
## 部屋に入った人・抜けた人
var name: String = ""
## 使ったスキル(SKILL)。サーチの結果だけは SCAN で届く。入れ替えでは、to に飛ぶ先の足元、target に入れ替わった分身、warp にその分身が飛んだ回数が入る
var skill: Skill.Kind = Skill.Kind.SCAN
var warp: int = 0
## どの頼みへの答えか(SKILL)。頼んだ人が付けた番号を、そのまま返す
var ask: int = 0
## スキルを次に使えるまでの秒(SCAN と SKILL)
var wait: float = 0.0
## スキルが使えたか。false なら marks は空で、待ち時間だけを知らせる(まだ使えないときと、復活や体の吸収で待ち時間が消えたとき)
var accepted: bool = false
var marks: Array[Mark] = []


func _init(p_kind: Kind) -> void:
	kind = p_kind

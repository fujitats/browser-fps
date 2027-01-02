class_name SoundCue
extends RefCounted
## 「この音を、ここで、こう鳴らして」という頼み。使わない欄は初期値のまま。

enum Name {
	SHOT, HEAVY_SHOT, RELOAD, IMPACT_WALL, IMPACT_BODY, IMPACT_HEAD, HIT, KILL, HURT, DEATH, RESPAWN,
	STEP_WALK, STEP_SPRINT, STEP_CROUCH, LAND, JUMP, SLIDE, CROUCH, BLINK, SCOPE, SCAN, SCANNED, BLINK_READY, SCAN_READY,
	CLONE_KILL, APPEAR, ROUND_END, ROUND_START, SHOTGUN, GRAPPLE, GRAPPLE_OFF, SHIELD, BOOST, SWAP, ABSORB,
}

var name: Name
## 鳴る位置 [x, y, z]。空なら自分の音で、左右や距離をつけない
var at: PackedFloat64Array = PackedFloat64Array()
## 足元の床の材質と、頭の上に屋根があるか
var floor_kind: Footing.Kind = Footing.Kind.GROUND
var indoor: bool = false
## 聞く人との間に壁や床があるか
var blocked: bool = false
## 聞く人から見た階。1 は上、-1 は下
var level: int = 0
## 左右どちらの足か
var left: bool = false
## 遠くの銃声か。遠くで録った音に替える
var far: bool = false
## 何番目の録音を使うか。毎回変えて、同じ音の繰り返しに聞こえないようにする
var take: int = 0
## 着地の強さ(0〜1)
var strength: float = 0.5
## 滑り始めてからの秒
var elapsed: float = 0.0
## 受けたダメージ
var amount: int = 25
## 頭に当てたか
var head: bool = false
## 続けて倒した段階(KillStreak.stage)
var stage: int = 1
## 倒したのが、懸賞金のかかった1位か
var bounty: bool = false
## しゃがみから立つ音か
var up: bool = false
## スコープから目を離す音か
var out: bool = false
## 鳴らす人のスキン。足音と銃声だけが変わる(SkinSounds)
var skin: int = Skins.PLAIN


func _init(p_name: Name, p_at: PackedFloat64Array = PackedFloat64Array()) -> void:
	name = p_name
	at = p_at


## 足元の様子を別の頼みから写す。
func on(where: SoundCue) -> SoundCue:
	at = where.at
	floor_kind = where.floor_kind
	indoor = where.indoor
	blocked = where.blocked
	level = where.level
	skin = where.skin
	return self

class_name SoundCue
extends RefCounted
## 「この音を、ここで、こう鳴らして」という頼み。使わない欄は初期値のまま。

enum Name {
	SHOT, HEAVY_SHOT, RELOAD, IMPACT_WALL, IMPACT_BODY, IMPACT_HEAD, HIT, KILL, HURT, DEATH, RESPAWN,
	STEP_WALK, STEP_SPRINT, STEP_CROUCH, LAND, JUMP, SLIDE, CROUCH, BLINK, SCOPE, SCAN, SCANNED, BLINK_READY, SCAN_READY,
	CLONE_KILL,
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
## 連射の度合い(0〜1)
var heat: float = 0.0
## 着地の強さ(0〜1)
var strength: float = 0.5
## 滑り始めてからの秒
var elapsed: float = 0.0
## 受けたダメージ
var amount: int = 25
## 頭に当てたか
var head: bool = false
## しゃがみから立つ音か
var up: bool = false
## スコープから目を離す音か
var out: bool = false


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
	return self

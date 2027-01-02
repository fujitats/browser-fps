class_name Pose
extends RefCounted
## 人の画面から判定する側へ渡す、位置・向き・姿勢。life は何回目の命か。

var x: float = 0.0
var y: float = 0.0
var z: float = 0.0
var yaw: float = 0.0
var pitch: float = 0.0
var crouch: float = 0.0
var sliding: bool = false
var step_offset: float = 0.0
var on_ground: bool = true
## スコープを覗いているか。見た目だけに使う
var scoping: bool = false
var life: int = 0
## グラップルのワイヤーの先。撃ち込んでいなければ空
var hook: PackedFloat64Array = PackedFloat64Array()
## 入れ替えで場所が飛んだ回数。判定する側の数と違えば、飛ぶ前の古い位置
var warp: int = 0


static func of(body: Body, p_yaw: float, p_pitch: float, p_life: int) -> Pose:
	var pose: Pose = Pose.new()
	pose.x = body.x
	pose.y = body.y
	pose.z = body.z
	pose.crouch = body.crouch
	pose.sliding = body.sliding
	pose.step_offset = body.step_offset
	pose.on_ground = body.on_ground
	pose.hook = body.hook
	pose.warp = body.warp
	pose.yaw = p_yaw
	pose.pitch = p_pitch
	pose.life = p_life
	return pose

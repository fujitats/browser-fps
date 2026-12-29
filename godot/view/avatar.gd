class_name Avatar
extends Node3D
## ほかの人(ボット)の見た目。当たり判定と同じだけ体を下げて描く。名前は出さない。

var _upper: Node3D = Node3D.new() # 胴から上。しゃがむと丸ごと下がる
var _torso: Node3D = Node3D.new() # 滑るときに反るのは胴だけ。頭は当たり判定と同じ、足元の真上に置く
var _legs: Node3D = Node3D.new() # 付け根を軸に、しゃがむと前へ折れる
var _head: Node3D = Node3D.new()
var _materials: Array[StandardMaterial3D] = []
var _guarded: bool = false
## ふだんの濃さ。分身は透ける
var _opacity: float = 1.0


func _init(p: Snapshot.PlayerView) -> void:
	var dark: StandardMaterial3D = Shapes.lit(0x2b3345)
	_torso.add_child(Shapes.box(Vector3(0.7, 0.75, 0.45), Shapes.lit(p.color), Vector3(0.0, 1.02, 0.0)))
	_legs.add_child(Shapes.box(Vector3(0.24, 0.65, 0.3), dark, Vector3(-0.18, -0.33, 0.0)))
	_legs.add_child(Shapes.box(Vector3(0.24, 0.65, 0.3), dark, Vector3(0.18, -0.33, 0.0)))
	_head.position.y = Rules.EYE
	_head.add_child(Shapes.box(Vector3(0.45, 0.4, 0.45), Shapes.lit(0xf0c7a0), Vector3.ZERO))
	_head.add_child(Shapes.box(Vector3(0.36, 0.1, 0.05), Shapes.lit(0x1b2030), Vector3(0.0, 0.03, -0.24)))
	_head.add_child(Shapes.box(Vector3(0.12, 0.14, 0.7), Shapes.lit(0x222831), Vector3(0.3, -0.3, -0.35)))
	_upper.add_child(_torso)
	_upper.add_child(_head)
	add_child(_upper)
	add_child(_legs)
	for part: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		_materials.append(part.material_override as StandardMaterial3D)
	if p.owner != 0:
		_opacity = Clone.OPACITY
		for material: StandardMaterial3D in _materials:
			material.albedo_color = material.albedo_color.lerp(Shapes.color(Clone.TINT), Clone.TINT_SHARE)
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.albedo_color.a = _opacity


func show_state(p: Snapshot.PlayerView) -> void:
	visible = p.alive
	position = Vector3(p.x, p.y, p.z)
	rotation.y = p.yaw
	_upper.position.y = -Rules.CROUCH_DROP * p.crouch
	_torso.rotation.x = 0.15 * p.crouch if p.sliding else 0.0
	_legs.position.y = 0.66 - 0.5 * p.crouch
	_legs.rotation.x = PI / 2.0 * p.crouch
	_legs.scale.y = 1.3 if p.sliding else 1.0 - 0.35 * p.crouch
	_head.rotation.x = p.pitch
	_show_guard(p.guard > 0.0, Time.get_ticks_msec() / 1000.0)


## 復活後の無敵。体を水色に光らせ、1秒に1回ほどの速さで透け方を変える。now は秒。
func _show_guard(on: bool, now: float) -> void:
	if not on and not _guarded:
		return
	_guarded = on
	var wave: float = 0.5 + 0.5 * sin(now * TAU)
	for material: StandardMaterial3D in _materials:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if on or _opacity < 1.0 else BaseMaterial3D.TRANSPARENCY_DISABLED
		material.albedo_color.a = 0.35 + 0.3 * wave if on else _opacity
		material.emission_enabled = on
		material.emission = Shapes.color(Shapes.GUARD_COLOR)
		material.emission_energy_multiplier = 0.45 + 0.4 * wave

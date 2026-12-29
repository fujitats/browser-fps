class_name Avatar
extends Node3D
## ほかの人(ボット)の見た目。当たり判定と同じだけ体を下げて描く。

var _upper: Node3D = Node3D.new() # 胴から上。しゃがむと丸ごと下がる
var _torso: Node3D = Node3D.new() # 滑るときに反るのは胴だけ。頭は当たり判定と同じ、足元の真上に置く
var _legs: Node3D = Node3D.new() # 付け根を軸に、しゃがむと前へ折れる
var _head: Node3D = Node3D.new()


func _init(p: Snapshot.PlayerView) -> void:
	var dark: StandardMaterial3D = Shapes.lit(0x2b3345)
	_torso.add_child(Shapes.box(Vector3(0.7, 0.75, 0.45), Shapes.lit(p.color), Vector3(0.0, 1.02, 0.0)))
	_legs.add_child(Shapes.box(Vector3(0.24, 0.65, 0.3), dark, Vector3(-0.18, -0.33, 0.0)))
	_legs.add_child(Shapes.box(Vector3(0.24, 0.65, 0.3), dark, Vector3(0.18, -0.33, 0.0)))
	_head.position.y = Rules.EYE
	_head.add_child(Shapes.box(Vector3(0.45, 0.4, 0.45), Shapes.lit(0xf0c7a0), Vector3.ZERO))
	_head.add_child(Shapes.box(Vector3(0.36, 0.1, 0.05), Shapes.lit(0x1b2030), Vector3(0.0, 0.03, -0.24)))
	_head.add_child(Shapes.box(Vector3(0.12, 0.14, 0.7), Shapes.lit(0x222831), Vector3(0.3, -0.3, -0.35)))
	var label: Label3D = Label3D.new()
	label.text = p.name
	label.font_size = 34
	label.outline_size = 6
	label.pixel_size = 0.00625
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = Rules.HEIGHT + 0.45
	_upper.add_child(_torso)
	_upper.add_child(_head)
	_upper.add_child(label)
	add_child(_upper)
	add_child(_legs)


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

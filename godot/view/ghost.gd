class_name Ghost
extends Node3D
## 壁にも霧にも隠れない影。当たり判定と同じ大きさの箱と輪郭で描く。サーチで見つけた相手と、自分の分身に使う。

var _body: Node3D = Node3D.new()
var _head: Node3D = Node3D.new()


func _init(fill: Material, edge: Material) -> void:
	for part: Node3D in [_body, _head]: # 1m の箱を作り、姿勢に合わせて伸び縮みさせる
		part.add_child(Shapes.box(Vector3.ONE, fill, Vector3.ZERO))
		part.add_child(Shapes.lines(Shapes.box_edges(Vector3.ONE * -0.5, Vector3.ONE * 0.5), edge))
		add_child(part)


func place(at: Vector3, crouch: float) -> void:
	position = at
	var neck: float = Body.neck_of(crouch)
	_fit(_body, Rules.RADIUS, 0.0, neck)
	_fit(_head, Rules.HEAD_RADIUS, neck, Body.top_of(crouch) + 0.1)


static func _fit(part: Node3D, r: float, bottom: float, top: float) -> void:
	part.position.y = (bottom + top) / 2.0
	part.scale = Vector3(r * 2.0, top - bottom, r * 2.0)


## 塗りか輪郭の素材。
static func material(rgb: int) -> StandardMaterial3D:
	var made: StandardMaterial3D = Shapes.flat(rgb, 0.99)
	made.no_depth_test = true
	made.disable_fog = true
	return made

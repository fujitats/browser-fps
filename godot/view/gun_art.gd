class_name GunArt
extends RefCounted
## スキンごとの銃の形。見た目だけで、性能(core/weapon.gd・rules.gd)は銃口の位置も含めてどれも同じ。形はすべてここで組み立てる。
## 自分の画面で持つ銃と、ほかの人が持つ銃に、同じ形を使う。銃口は MUZZLE で、前は -z。

const MUZZLE: Vector3 = Vector3(0.0, 0.02, -0.43)
## 形が収まる範囲。照準をふさがず、ほかの人の体からも大きくはみ出さない
const BOUNDS: AABB = AABB(Vector3(-0.1, -0.24, -0.44), Vector3(0.2, 0.38, 0.72))
## ほかの人が持つときの、頭から見た位置。銃口の先が、いつもの銃と同じ所に来る
const CARRIED_AT: Vector3 = Vector3(0.3, -0.3, -0.27)
## いつもの銃を、ほかの人が持つときの大きさと、頭から見た位置
const PLAIN_CARRIED: Vector3 = Vector3(0.12, 0.14, 0.7)
const PLAIN_CARRIED_AT: Vector3 = Vector3(0.3, -0.3, -0.35)
const DARK: int = 0x2a303c


## 形を1つの立体にまとめる。色は頂点に入れるので、描く回数は銃1丁につき1回。
class Builder extends RefCounted:
	var _points: PackedVector3Array = PackedVector3Array()
	var _normals: PackedVector3Array = PackedVector3Array()
	var _colors: PackedColorArray = PackedColorArray()
	var _indices: PackedInt32Array = PackedInt32Array()

	func put(shape: PrimitiveMesh, rgb: int, at: Transform3D) -> void:
		var arrays: Array = shape.get_mesh_arrays()
		var first: int = _points.size()
		var turn: Basis = at.basis.inverse().transposed()
		for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			_points.append(at * point)
			_colors.append(Shapes.color(rgb))
		for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
			_normals.append((turn * normal).normalized())
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			_indices.append(first + index)

	## turn は度。
	func box(size: Vector3, rgb: int, at: Vector3, turn: Vector3 = Vector3.ZERO) -> void:
		var shape: BoxMesh = BoxMesh.new()
		shape.size = size
		put(shape, rgb, _place(at, turn))

	## 前後に長い筒。front と back は、前と後ろの半径。0 なら尖る。
	func tube(front: float, back: float, length: float, rgb: int, at: Vector3, turn: Vector3 = Vector3.ZERO) -> void:
		var shape: CylinderMesh = CylinderMesh.new()
		shape.top_radius = front
		shape.bottom_radius = back
		shape.height = length
		shape.radial_segments = 12
		shape.rings = 0
		put(shape, rgb, _place(at, turn) * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3.ZERO))

	func ball(size: Vector3, rgb: int, at: Vector3) -> void:
		var shape: SphereMesh = SphereMesh.new()
		shape.radius = 0.5
		shape.height = 1.0
		shape.radial_segments = 12
		shape.rings = 6
		put(shape, rgb, Transform3D(Basis.from_scale(size), at))

	## 横から見て三角の板。下の辺が前後に延び、上が尖る。
	func fin(size: Vector3, rgb: int, at: Vector3, turn: Vector3 = Vector3.ZERO) -> void:
		var shape: PrismMesh = PrismMesh.new()
		shape.size = Vector3(size.z, size.y, size.x)
		put(shape, rgb, _place(at, turn) * Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3.ZERO))

	func grip(rgb: int) -> void:
		box(Vector3(0.065, 0.19, 0.085), rgb, Vector3(0.0, -0.13, 0.12), Vector3(-12.0, 0.0, 0.0))

	func mesh() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _points
		arrays[Mesh.ARRAY_NORMAL] = _normals
		arrays[Mesh.ARRAY_COLOR] = _colors
		arrays[Mesh.ARRAY_INDEX] = _indices
		var made: ArrayMesh = ArrayMesh.new()
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return made

	static func _place(at: Vector3, turn: Vector3) -> Transform3D:
		return Transform3D(Basis.from_euler(turn * PI / 180.0), at)


static var _meshes: Dictionary[int, ArrayMesh] = {}
## 色違いの銃。スキンと色違いの番号ごと
static var _tinted: Dictionary[Vector2i, ArrayMesh] = {}


## 自分の画面で持つ銃。
static func held(skin: int, tint: int = 0) -> Node3D:
	if skin != Skins.PLAIN:
		return _node(skin, tint)
	var gun: Node3D = Node3D.new()
	gun.add_child(Shapes.box(Vector3(0.09, 0.12, 0.5), SkinArt.paint(DARK, tint), Vector3.ZERO))
	gun.add_child(Shapes.box(Vector3(0.07, 0.18, 0.09), SkinArt.paint(0x3b4252, tint), Vector3(0.0, -0.13, 0.12)))
	gun.add_child(Shapes.box(Vector3(0.04, 0.04, 0.2), SkinArt.paint(0xc2602a, tint), Vector3(0.0, 0.02, -0.33)))
	return gun


## ほかの人が持つ銃。頭に付ける。
static func carried(skin: int, tint: int = 0) -> MeshInstance3D:
	if skin == Skins.PLAIN:
		return Shapes.box(PLAIN_CARRIED, SkinArt.paint(0x222831, tint), PLAIN_CARRIED_AT)
	var gun: MeshInstance3D = _node(skin, tint)
	gun.position = CARRIED_AT
	return gun


## ほかの人が持つ銃の銃口。銃から見た位置。
static func carried_muzzle(skin: int) -> Vector3:
	return Vector3(0.0, 0.0, -PLAIN_CARRIED.z / 2.0) if skin == Skins.PLAIN else MUZZLE


## 試合の途中で初めて組み立てて止まらないよう、先に作っておく。
static func load_all() -> void:
	for skin: int in range(Skins.PLAIN + 1, Skins.KEYS.size()):
		mesh(skin)


static func material() -> StandardMaterial3D:
	var made: StandardMaterial3D = Shapes.lit(0xffffff)
	made.vertex_color_use_as_albedo = true
	made.vertex_color_is_srgb = true
	return made


static func _node(skin: int, tint: int) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh(skin, tint)
	node.material_override = material()
	return node


static func mesh(skin: int, tint: int = 0) -> ArrayMesh:
	if tint != 0:
		var key: Vector2i = Vector2i(skin, tint)
		if not _tinted.has(key):
			_tinted[key] = SkinTint.mesh(mesh(skin), tint)
		return _tinted[key]
	if not _meshes.has(skin):
		var b: Builder = Builder.new()
		match Skins.KEYS[skin]:
			"black_cat":
				_black_cat(b)
			"panda":
				_panda(b)
			"shark":
				_shark(b)
			"owl":
				_owl(b)
			"one_eye":
				_one_eye(b)
			"skeleton":
				_skeleton(b)
			"mummy":
				_mummy(b)
			"ninja":
				_ninja(b)
			"astronaut":
				_astronaut(b)
			"explorer":
				_explorer(b)
		_meshes[skin] = b.mesh()
	return _meshes[skin]


## 前足の形の銃口と、鈴と、立てたしっぽ。
static func _black_cat(b: Builder) -> void:
	b.box(Vector3(0.1, 0.12, 0.34), 0x34323f, Vector3(0.0, 0.0, 0.04))
	b.tube(0.045, 0.05, 0.22, 0x4b4859, Vector3(0.0, 0.02, -0.22))
	b.ball(Vector3(0.15, 0.13, 0.15), 0xf3efe6, Vector3(0.0, 0.02, -0.355))
	for x: float in [-0.045, 0.0, 0.045]:
		b.ball(Vector3(0.05, 0.05, 0.05), 0xf0a6b8, Vector3(x, 0.085 - absf(x) * 0.4, -0.375))
	b.tube(0.053, 0.053, 0.03, 0x3f74c9, Vector3(0.0, 0.02, -0.15))
	b.ball(Vector3(0.05, 0.05, 0.05), 0xffe169, Vector3(0.0, -0.05, -0.15))
	for x: float in [-0.03, 0.03]:
		b.fin(Vector3(0.03, 0.05, 0.05), 0x4b4859, Vector3(x, 0.085, 0.02))
	b.box(Vector3(0.035, 0.035, 0.07), 0x34323f, Vector3(0.0, 0.03, 0.235))
	b.box(Vector3(0.035, 0.1, 0.035), 0x34323f, Vector3(0.0, 0.07, 0.255))
	b.grip(0x25232e)


## 節のある竹の筒と、笹の葉。
static func _panda(b: Builder) -> void:
	b.tube(0.05, 0.05, 0.66, 0x86a860, Vector3(0.0, 0.02, -0.1))
	for z: float in [-0.415, -0.25, -0.08, 0.09, 0.22]:
		b.tube(0.058, 0.058, 0.025, 0x5f7f42, Vector3(0.0, 0.02, z))
	b.tube(0.032, 0.032, 0.01, 0x1f2a18, Vector3(0.0, 0.02, -0.431))
	b.fin(Vector3(0.012, 0.12, 0.05), 0x6f9a4b, Vector3(0.03, 0.09, -0.08), Vector3(50.0, 0.0, -15.0))
	b.fin(Vector3(0.012, 0.1, 0.045), 0x9dbd72, Vector3(-0.03, 0.085, -0.06), Vector3(65.0, 0.0, 15.0))
	b.box(Vector3(0.08, 0.05, 0.2), 0x2c2d35, Vector3(0.0, -0.045, 0.07))
	b.grip(0xf4f2ec)


## 口を開けたサメ。背びれと尾びれがある。
static func _shark(b: Builder) -> void:
	b.tube(0.07, 0.085, 0.3, 0x5f86a8, Vector3(0.0, 0.0, -0.13))
	b.tube(0.085, 0.03, 0.3, 0x5f86a8, Vector3(0.0, 0.0, 0.11))
	b.box(Vector3(0.1, 0.04, 0.36), 0xeef3f4, Vector3(0.0, -0.058, -0.06))
	b.box(Vector3(0.12, 0.035, 0.17), 0x456a8b, Vector3(0.0, 0.07, -0.335))
	b.box(Vector3(0.11, 0.03, 0.14), 0xeef3f4, Vector3(0.0, -0.05, -0.33))
	b.box(Vector3(0.08, 0.08, 0.1), 0x7c2f48, Vector3(0.0, 0.01, -0.3))
	b.tube(0.03, 0.03, 0.1, DARK, Vector3(0.0, 0.02, -0.375))
	for x: float in [-0.04, 0.0, 0.04]:
		b.box(Vector3(0.018, 0.025, 0.014), 0xffffff, Vector3(x, 0.045, -0.405))
		b.box(Vector3(0.018, 0.025, 0.014), 0xffffff, Vector3(x, -0.027, -0.39))
	for x: float in [-0.066, 0.066]:
		b.ball(Vector3(0.02, 0.035, 0.035), 0xffffff, Vector3(x, 0.045, -0.2))
		b.ball(Vector3(0.02, 0.02, 0.02), 0x1d2731, Vector3(x * 1.12, 0.045, -0.205))
	b.fin(Vector3(0.018, 0.07, 0.12), 0x456a8b, Vector3(0.0, 0.1, 0.0), Vector3(-15.0, 0.0, 0.0))
	b.fin(Vector3(0.018, 0.1, 0.07), 0x456a8b, Vector3(0.0, 0.05, 0.22), Vector3(-20.0, 0.0, 0.0))
	b.grip(0x456a8b)


## 木の胴に、羽の飾りと、目玉のような2つの筒。
static func _owl(b: Builder) -> void:
	b.box(Vector3(0.1, 0.11, 0.36), 0x8a6547, Vector3(0.0, 0.0, 0.03))
	b.tube(0.035, 0.042, 0.3, 0x66462f, Vector3(0.0, 0.02, -0.28))
	b.tube(0.045, 0.04, 0.04, 0xc8a23d, Vector3(0.0, 0.02, -0.41))
	for x: float in [-0.042, 0.042]:
		b.tube(0.04, 0.04, 0.07, 0xf0dfbd, Vector3(x, 0.075, 0.1))
		b.tube(0.03, 0.03, 0.074, 0xffd84a, Vector3(x, 0.075, 0.1))
		b.tube(0.016, 0.016, 0.078, 0x241a14, Vector3(x, 0.075, 0.1))
		for i: int in 3:
			b.box(Vector3(0.012, 0.05 - i * 0.008, 0.14), [0x66462f, 0xb08e62, 0xf0dfbd][i], Vector3(signf(x) * (0.056 + i * 0.008), 0.0 - i * 0.02, -0.04 + i * 0.05), Vector3(-14.0, 0.0, 0.0))
	b.fin(Vector3(0.05, 0.07, 0.06), 0x4b4038, Vector3(0.0, 0.05, 0.03), Vector3(-90.0, 0.0, 0.0))
	b.box(Vector3(0.07, 0.09, 0.06), 0x66462f, Vector3(0.0, -0.01, 0.235))
	b.grip(0x66462f)


## 角の銃口と、上を向いた大きな目玉。
static func _one_eye(b: Builder) -> void:
	b.ball(Vector3(0.17, 0.16, 0.36), 0x8b63d6, Vector3(0.0, -0.01, 0.06))
	b.tube(0.03, 0.065, 0.3, 0xf3e3b0, Vector3(0.0, 0.02, -0.28))
	for row: Array in [[-0.2, 0.058], [-0.28, 0.049], [-0.36, 0.041]]:
		b.tube(row[1], row[1], 0.016, 0xc7b278, Vector3(0.0, 0.02, row[0]))
	b.ball(Vector3(0.1, 0.1, 0.1), 0xfbfaff, Vector3(0.0, 0.07, 0.1))
	b.ball(Vector3(0.055, 0.055, 0.03), 0x4fa3e0, Vector3(0.0, 0.08, 0.142))
	b.ball(Vector3(0.028, 0.028, 0.02), 0x21153a, Vector3(0.0, 0.081, 0.153))
	for z: float in [-0.04, 0.03]:
		for x: float in [-0.07, 0.07]:
			b.ball(Vector3(0.035, 0.045, 0.045), 0x6b46b3, Vector3(x, 0.01, z))
	b.tube(0.03, 0.0, 0.1, 0x6b46b3, Vector3(0.0, 0.0, 0.225))
	b.grip(0x6b46b3)


## 太い骨を組んだ銃。
static func _skeleton(b: Builder) -> void:
	b.tube(0.032, 0.032, 0.5, 0xefeada, Vector3(0.0, 0.02, -0.16))
	for z: float in [-0.385, 0.1]:
		for x: float in [-0.035, 0.035]:
			b.ball(Vector3(0.085, 0.08, 0.085), 0xefeada, Vector3(x, 0.02, z))
	b.tube(0.02, 0.02, 0.01, 0x23252e, Vector3(0.0, 0.02, -0.427))
	b.box(Vector3(0.085, 0.1, 0.2), 0x23252e, Vector3(0.0, -0.005, 0.06))
	for z: float in [-0.24, -0.17, -0.1]:
		b.tube(0.056, 0.056, 0.022, 0xc9c2ab, Vector3(0.0, 0.005, z))
	b.box(Vector3(0.04, 0.035, 0.1), 0xefeada, Vector3(0.0, 0.0, 0.2))
	b.ball(Vector3(0.1, 0.1, 0.06), 0xefeada, Vector3(0.0, 0.0, 0.245))
	b.box(Vector3(0.05, 0.17, 0.05), 0xefeada, Vector3(0.0, -0.12, 0.12), Vector3(-12.0, 0.0, 0.0))
	for x: float in [-0.025, 0.025]:
		b.ball(Vector3(0.055, 0.055, 0.07), 0xefeada, Vector3(x, -0.205, 0.138))


## 包帯を巻いた筒と、青い石の飾り。
static func _mummy(b: Builder) -> void:
	b.box(Vector3(0.09, 0.11, 0.36), 0x6d5a86, Vector3(0.0, 0.0, 0.05))
	b.tube(0.04, 0.045, 0.28, 0xe6d8b4, Vector3(0.0, 0.02, -0.27))
	for i: int in 6:
		b.box(Vector3(0.1, 0.122, 0.034), 0xe6d8b4 if i % 2 else 0xf4ead0, Vector3(0.0, 0.0, -0.1 + i * 0.058), Vector3(0.0, 0.0, 3.0 if i % 2 else -3.0))
	for z: float in [-0.35, -0.27, -0.19]:
		b.tube(0.049, 0.049, 0.02, 0xb9a67a, Vector3(0.0, 0.02, z), Vector3(8.0, 0.0, 0.0))
	b.tube(0.052, 0.046, 0.03, 0xd9b646, Vector3(0.0, 0.02, -0.415))
	b.ball(Vector3(0.07, 0.05, 0.1), 0x3a78b8, Vector3(0.0, 0.07, 0.04))
	b.box(Vector3(0.076, 0.03, 0.02), 0xd9b646, Vector3(0.0, 0.07, 0.04))
	b.box(Vector3(0.02, 0.1, 0.008), 0xf4ead0, Vector3(0.045, -0.07, 0.24), Vector3(20.0, 0.0, 10.0))
	b.grip(0xe6d8b4)


## 縄を巻いた黒い筒と、横に付けた十字の手裏剣。
static func _ninja(b: Builder) -> void:
	b.tube(0.042, 0.042, 0.56, 0x1b1d28, Vector3(0.0, 0.02, -0.15))
	b.tube(0.05, 0.05, 0.03, 0xc9ced8, Vector3(0.0, 0.02, -0.415))
	b.tube(0.026, 0.026, 0.01, 0x0b0c12, Vector3(0.0, 0.02, -0.431))
	for z: float in [-0.3, -0.275, -0.25, 0.02, 0.045, 0.07]:
		b.tube(0.05, 0.05, 0.016, 0xd8c48a, Vector3(0.0, 0.02, z))
	b.box(Vector3(0.085, 0.09, 0.2), 0x33467c, Vector3(0.0, -0.01, 0.12))
	for side: float in [-1.0, 1.0]:
		for turn: float in [20.0, 110.0]:
			b.box(Vector3(0.01, 0.026, 0.13), 0xc9ced8, Vector3(side * 0.05, 0.02, -0.12), Vector3(turn, 0.0, 0.0))
		b.tube(0.014, 0.014, 0.014, 0x6b7388, Vector3(side * 0.053, 0.02, -0.12), Vector3(0.0, 90.0, 0.0))
	b.box(Vector3(0.05, 0.05, 0.06), 0x22315c, Vector3(0.0, 0.0, 0.245))
	b.grip(0x33467c)
	b.box(Vector3(0.072, 0.03, 0.092), 0xd8c48a, Vector3(0.0, -0.13, 0.12), Vector3(-12.0, 0.0, 0.0))


## 白い機体に、青い輪と丸いタンクと短いアンテナ。
static func _astronaut(b: Builder) -> void:
	b.box(Vector3(0.1, 0.12, 0.26), 0xedf0f4, Vector3(0.0, 0.0, 0.06))
	b.tube(0.05, 0.065, 0.1, 0xb6bfcc, Vector3(0.0, 0.02, -0.11))
	b.tube(0.026, 0.03, 0.27, 0xedf0f4, Vector3(0.0, 0.02, -0.28))
	for row: Array in [[-0.2, 0.065], [-0.27, 0.056], [-0.34, 0.047]]:
		b.tube(row[1], row[1], 0.02, 0x3b6fc4, Vector3(0.0, 0.02, row[0]))
	b.ball(Vector3(0.05, 0.05, 0.05), 0xe8c45a, Vector3(0.0, 0.02, -0.405))
	b.ball(Vector3(0.11, 0.1, 0.13), 0x3b6fc4, Vector3(0.0, 0.05, 0.1))
	b.box(Vector3(0.114, 0.03, 0.02), 0xe8c45a, Vector3(0.0, 0.05, 0.1))
	b.tube(0.005, 0.005, 0.05, 0x6e7a90, Vector3(0.035, 0.085, 0.0), Vector3(90.0, 0.0, 0.0))
	b.ball(Vector3(0.022, 0.022, 0.022), 0xe8c45a, Vector3(0.035, 0.115, 0.0))
	b.box(Vector3(0.07, 0.07, 0.07), 0x6e7a90, Vector3(0.0, 0.0, 0.22))
	b.grip(0x6e7a90)


## 木の銃床に、先の開いた真ちゅうの筒と、方位磁石。
static func _explorer(b: Builder) -> void:
	b.box(Vector3(0.08, 0.09, 0.4), 0x7a5236, Vector3(0.0, -0.015, 0.02))
	b.tube(0.034, 0.04, 0.34, 0xc9a24a, Vector3(0.0, 0.025, -0.2))
	b.tube(0.072, 0.034, 0.1, 0xd9b75e, Vector3(0.0, 0.02, -0.38))
	b.tube(0.056, 0.056, 0.006, 0x3a2b1c, Vector3(0.0, 0.02, -0.43))
	for z: float in [-0.26, -0.1]:
		b.tube(0.045, 0.045, 0.02, 0x8b6b2c, Vector3(0.0, 0.025, z))
	b.tube(0.045, 0.045, 0.025, 0xd9b75e, Vector3(0.0, 0.045, 0.1), Vector3(90.0, 0.0, 0.0))
	b.tube(0.037, 0.037, 0.028, 0xf4efe2, Vector3(0.0, 0.045, 0.1), Vector3(90.0, 0.0, 0.0))
	b.box(Vector3(0.01, 0.006, 0.055), 0x3a5a8c, Vector3(0.0, 0.061, 0.1), Vector3(0.0, 30.0, 0.0))
	b.box(Vector3(0.07, 0.12, 0.06), 0x6b4a30, Vector3(0.0, -0.03, 0.24))
	b.grip(0x6b4a30)

class_name Shapes
extends RefCounted
## 立体を組み立てる小道具。素材はすべてコードで作る。

## 復活後の無敵の水色。相手の体と、自分の画面の縁に使う
const GUARD_COLOR: int = 0x35d6ff


static func color(rgb: int, alpha: float = 1.0) -> Color:
	return Color(Color.hex((rgb << 8) | 0xff), alpha)


static func lit(rgb: int) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color(rgb)
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	material.roughness = 1.0
	return material


static func flat(rgb: int, alpha: float = 1.0) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color(rgb, alpha)
	if alpha < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


static func box(size: Vector3, material: Material, at: Vector3) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	return node


## points を2つずつ結んだ線。
static func lines(points: PackedVector3Array, material: Material) -> MeshInstance3D:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	return node


## 直方体の12本の辺。
static func box_edges(low: Vector3, high: Vector3) -> PackedVector3Array:
	var points: PackedVector3Array = PackedVector3Array()
	for i: int in 8:
		var a: Vector3 = Vector3(high.x if i & 1 else low.x, high.y if i & 2 else low.y, high.z if i & 4 else low.z)
		if not i & 1:
			points.append_array(PackedVector3Array([a, Vector3(high.x, a.y, a.z)]))
		if not i & 2:
			points.append_array(PackedVector3Array([a, Vector3(a.x, high.y, a.z)]))
		if not i & 4:
			points.append_array(PackedVector3Array([a, Vector3(a.x, a.y, high.z)]))
	return points

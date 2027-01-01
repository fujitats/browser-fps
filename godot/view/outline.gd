class_name Outline
extends RefCounted
## 敵の体を縁取る赤い線。体の箱を画面の上で少し広げ、裏側の面だけを塗る。体に重なる所は体に隠れ、縁だけが残る。
## 奥行きは広げる前のままで、ほかの物に隠れるので、壁の向こうは見えない。

const COLOR: int = 0xff1414

## 線の太さは、遠くでも細くならないように画面の上で一定にする(高さ 720 の画面で PIXELS)。近くでは METERS より細くしない。
const CODE: String = "
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_front, depth_draw_never, skip_vertex_transform;
const float PIXELS = 1.5;
const float METERS = 0.02;
uniform vec3 color : source_color;

void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// NORMAL は箱の角の向き(どの軸も 1 か -1)。体の部品の伸び縮みで太さが変わらないよう、軸の長さをそろえる
	mat3 axes = mat3(normalize(MODELVIEW_MATRIX[0].xyz), normalize(MODELVIEW_MATRIX[1].xyz), normalize(MODELVIEW_MATRIX[2].xyz));
	vec3 outward = axes * sign(NORMAL);
	// 縦の倍率は、画面を上下逆さに描く所(Compatibility)では負になる
	float wide = max(METERS, PIXELS / 720.0 * 2.0 * -at.z / abs(PROJECTION_MATRIX[1][1]));
	VERTEX = vec3(at.xy + outward.xy * wide, at.z);
}

void fragment() {
	ALBEDO = color;
	ALPHA = 1.0; // 半透明の順番で描く。無敵で透けた体の後になり、体に重ならない
}
"

## どの敵にも同じ素材を使う。素材の違いから、分身か本人かが分かることはない
static var _shared: ShaderMaterial = null


static func material() -> ShaderMaterial:
	if _shared == null:
		_shared = ShaderMaterial.new()
		_shared.shader = Shader.new()
		_shared.shader.code = CODE
		_shared.set_shader_parameter("color", Shapes.color(COLOR))
	return _shared


## 箱の並びを1つの立体にまとめた線。描く回数を減らすため。boxes は、付ける部品から見た箱。
static func around(boxes: Array[AABB]) -> MeshInstance3D:
	var points: PackedVector3Array = PackedVector3Array()
	var corners: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	for box: AABB in boxes:
		var first: int = points.size()
		for i: int in 8:
			var side: Vector3 = Vector3(i & 1, i >> 1 & 1, i >> 2 & 1)
			points.append(box.position + box.size * side)
			corners.append((side * 2.0 - Vector3.ONE).normalized())
		for corner: int in [0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3]:
			indices.append(first + corner)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = corners
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 1.0 # 線が体より広がる分
	return node

class_name Outline
extends RefCounted
## 敵の体を縁取る線。本人は赤(懸賞金がかかった1位はピンク寄りの赤)、分身はオレンジ。体の箱の表面のうち、画面で見た輪郭のすぐ内側だけを塗る。
## 線は体より外へ広がらない。広げると、体が壁の角に隠れていても線だけが見え、敵の位置が分かってしまう。

const COLOR: int = 0xff1414
## 懸賞金がかかった1位(Bounty)の本人の線
const WANTED_COLOR: int = 0xff3a86
## 敵の分身の線。遠くの細い線でも赤と見分けられるよう、色合いだけでなく明るさも離す
const CLONE_COLOR: int = 0xff9a00

## 線の太さは、遠くでも細くならないように画面の上で一定にする(高さ 720 の画面で PIXELS)。近くでは METERS より細くしない。
const CODE: String = "
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_draw_never, skip_vertex_transform;
const float PIXELS = 1.5;
const float METERS = 0.025;
uniform vec3 color : source_color;
uniform float opacity = 1.0;
// 箱の中心を原点、箱の辺を軸にして測った、塗る点・目の位置・箱の大きさの半分(m)
varying vec3 point;
varying flat vec3 eye;
varying flat vec3 size;
varying float pixel; // 塗る点での、高さ 720 の画面の1画素の幅(m)

void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// NORMAL は箱の角の向き(どの軸も 1 か -1)、UV と UV2.x は箱の大きさの半分。
	// 体の部品の伸び縮みで太さが変わらないよう、軸の長さをそろえる
	vec3 stretch = vec3(length(MODELVIEW_MATRIX[0].xyz), length(MODELVIEW_MATRIX[1].xyz), length(MODELVIEW_MATRIX[2].xyz));
	mat3 axes = mat3(MODELVIEW_MATRIX[0].xyz / stretch.x, MODELVIEW_MATRIX[1].xyz / stretch.y, MODELVIEW_MATRIX[2].xyz / stretch.z);
	size = vec3(UV, UV2.x) * stretch;
	point = sign(NORMAL) * size;
	eye = point - at * axes;
	// 縦の倍率は、画面を上下逆さに描く所(Compatibility)では負になる
	pixel = 2.0 / 720.0 * -at.z / abs(PROJECTION_MATRIX[1][1]);
	// 体の表面と重なってちらつかないよう、目の方へわずかに(2cm まで)寄せる。画面の上の位置は変わらない
	VERTEX = at * (1.0 - min(0.001, 0.02 / length(at)));
}

void fragment() {
	// 輪郭は、目から見える面と見えない面の境目の辺。目と辺を通る平面までの近さが、画面で見た輪郭までの近さになる
	float near = 1e6;
	for (int k = 0; k < 3; k++) {
		int i = (k + 1) % 3;
		int j = (k + 2) % 3;
		vec3 along = vec3(0.0);
		along[k] = 1.0;
		for (int n = 0; n < 4; n++) {
			vec3 edge = vec3(0.0);
			edge[i] = (n & 1) == 0 ? size[i] : -size[i];
			edge[j] = (n & 2) == 0 ? size[j] : -size[j];
			bool i_seen = eye[i] * sign(edge[i]) > size[i];
			bool j_seen = eye[j] * sign(edge[j]) > size[j];
			if (i_seen != j_seen) {
				near = min(near, abs(dot(normalize(cross(edge - eye, along)), point - eye)));
			}
		}
	}
	ALBEDO = color;
	// 半透明の順番で描く。無敵で透けた体の後になる。線の内側の縁は、1画素でなめらかに消す
	ALPHA = clamp((max(METERS, PIXELS * pixel) - near) / pixel + 0.5, 0.0, 1.0) * opacity;
}
"

## 本人用・懸賞金がかかった本人用・分身用の素材。本人が無敵の間は _guarded か _wanted_guarded を使う(分身は無敵にならない)。違うのは色と濃さだけで、描くためのプログラム(Shader)は1つを使い回す
static var _original: ShaderMaterial = null
static var _wanted: ShaderMaterial = null
static var _clone: ShaderMaterial = null
static var _guarded: ShaderMaterial = null
static var _wanted_guarded: ShaderMaterial = null


## wanted は、懸賞金がかかった本人か。分身の線は変わらない。
static func material(clone: bool = false, wanted: bool = false) -> ShaderMaterial:
	if _original == null:
		var shader: Shader = Shader.new()
		shader.code = CODE
		_original = _colored(shader, COLOR)
		_wanted = _colored(shader, WANTED_COLOR)
		_clone = _colored(shader, CLONE_COLOR)
		_guarded = _colored(shader, COLOR)
		_wanted_guarded = _colored(shader, WANTED_COLOR)
	return _clone if clone else _wanted if wanted else _original


## 無敵の本人の薄い線。光り方は全員が同じ波なので、素材も色ごとに使い回す。
static func guarded_material(opacity: float, wanted: bool = false) -> ShaderMaterial:
	material() # まだなら作る
	var made: ShaderMaterial = _wanted_guarded if wanted else _guarded
	made.set_shader_parameter("opacity", opacity)
	return made


## 敵の線ではない、別の色の線の素材。濃さ(opacity)を別々に変えられるよう、毎回新しく作る。
static func colored(rgb: int) -> ShaderMaterial:
	return _colored(material().shader, rgb)


static func _colored(shader: Shader, rgb: int) -> ShaderMaterial:
	var made: ShaderMaterial = ShaderMaterial.new()
	made.shader = shader
	made.set_shader_parameter("color", Shapes.color(rgb))
	return made


## 箱の並びを1つの立体にまとめた線。描く回数を減らすため。boxes は、付ける部品から見た箱。clone は、分身の線か。
static func around(boxes: Array[AABB], clone: bool = false) -> MeshInstance3D:
	var points: PackedVector3Array = PackedVector3Array()
	var corners: PackedVector3Array = PackedVector3Array()
	var halves: PackedVector2Array = PackedVector2Array()
	var depths: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()
	for box: AABB in boxes:
		var first: int = points.size()
		for i: int in 8:
			var side: Vector3 = Vector3(i & 1, i >> 1 & 1, i >> 2 & 1)
			points.append(box.position + box.size * side)
			corners.append((side * 2.0 - Vector3.ONE).normalized())
			halves.append(Vector2(box.size.x, box.size.y) / 2.0)
			depths.append(Vector2(box.size.z, 0.0) / 2.0)
		for corner: int in [0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3]:
			indices.append(first + corner)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = corners
	arrays[Mesh.ARRAY_TEX_UV] = halves
	arrays[Mesh.ARRAY_TEX_UV2] = depths
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material(clone)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node

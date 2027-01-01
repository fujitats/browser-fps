class_name Outline
extends RefCounted
## 敵の体を縁取る赤い線。体の箱を画面の上で少し広げ、裏側の面だけを塗る。体に重なる所は体に隠れ、縁だけが残る。
## 奥行きは広げる前のままで、ほかの物に隠れるので、壁の向こうは見えない。
## 線は体より外へ広がるので、それだけでは、体が壁の角に隠れていても線が先に見える。箱が画面に見えているときだけ描く。

const COLOR: int = 0xff1414

## 線の太さは、遠くでも細くならないように画面の上で一定にする(高さ 720 の画面で PIXELS)。近くでは METERS より細くしない。
const CODE: String = "
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_front, depth_draw_never, skip_vertex_transform;
const float PIXELS = 1.5;
const float METERS = 0.02;
// 箱が見えているかを調べる点の数。縁のすぐ内側から、箱の中心まで
const int LOOKS = 4;
uniform vec3 color : source_color;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
// どれも目から見た位置。on_box は広げる前の箱の上の点、middle は箱の中心、size は箱の大きさの半分
varying vec3 on_box;
varying flat vec3 middle;
varying flat vec3 size;
varying flat vec3 axis_x;
varying flat vec3 axis_y;
varying flat vec3 axis_z;

void vertex() {
	on_box = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// NORMAL は箱の角の向き(どの軸も 1 か -1)、UV と UV2.x は箱の大きさの半分。
	// 体の部品の伸び縮みで太さが変わらないよう、軸の長さをそろえる
	vec3 corner = sign(NORMAL);
	vec3 stretch = vec3(length(MODELVIEW_MATRIX[0].xyz), length(MODELVIEW_MATRIX[1].xyz), length(MODELVIEW_MATRIX[2].xyz));
	mat3 axes = mat3(MODELVIEW_MATRIX[0].xyz / stretch.x, MODELVIEW_MATRIX[1].xyz / stretch.y, MODELVIEW_MATRIX[2].xyz / stretch.z);
	size = vec3(UV, UV2.x) * stretch;
	middle = on_box - axes * (corner * size);
	axis_x = axes[0];
	axis_y = axes[1];
	axis_z = axes[2];
	// 縦の倍率は、画面を上下逆さに描く所(Compatibility)では負になる
	float wide = max(METERS, PIXELS / 720.0 * 2.0 * -on_box.z / abs(PROJECTION_MATRIX[1][1]));
	VERTEX = vec3(on_box.xy + (axes * corner).xy * wide, on_box.z);
}

// 画面の点 pixel に、この箱が見えているか。画面の外と、箱より手前に物がある所は、見えていない
bool shows_box(vec2 pixel, vec2 screen, mat4 projection, mat4 from_screen) {
	if (any(lessThan(pixel, vec2(0.0))) || any(greaterThanEqual(pixel, screen))) {
		return false;
	}
	vec2 at = (floor(pixel) + 0.5) / screen * 2.0 - 1.0;
	// 目からその点へ向かう線が、箱に入る所の奥行き
	vec3 ray = vec3((at.x + projection[2][0]) / projection[0][0], (at.y + projection[2][1]) / projection[1][1], -1.0);
	mat3 axes = mat3(axis_x, axis_y, axis_z);
	vec3 along = ray * axes;
	along = mix(along, vec3(1e-6), lessThan(abs(along), vec3(1e-6)));
	vec3 center = middle * axes;
	vec3 a = (center - size) / along;
	vec3 b = (center + size) / along;
	vec3 enter = min(a, b);
	vec3 leave = max(a, b);
	float front = max(enter.x, max(enter.y, enter.z));
	if (front > min(leave.x, min(leave.y, leave.z))) {
		return false;
	}
	float raw = texelFetch(scene_depth, ivec2(pixel), 0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	raw = raw * 2.0 - 1.0;
#endif
	vec4 seen = from_screen * vec4(at, raw, 1.0);
	return -seen.z / seen.w > front - 0.01 - front * 0.001; // 引くのは、奥行きの記録の粗さの分
}

void fragment() {
	// 縁から 1.5 画素だけ内側の点から、箱の中心へ向かって調べる
	vec4 edge = PROJECTION_MATRIX * vec4(on_box, 1.0);
	vec4 core = PROJECTION_MATRIX * vec4(middle, 1.0);
	vec2 from = (edge.xy / edge.w * 0.5 + 0.5) * VIEWPORT_SIZE;
	vec2 to = (core.xy / core.w * 0.5 + 0.5) * VIEWPORT_SIZE;
	float first = min(1.0, 1.5 / max(distance(from, to), 0.001));
	bool shown = false;
	for (int i = 0; i < LOOKS && !shown; i++) {
		shown = shows_box(mix(from, to, mix(first, 1.0, float(i) / float(LOOKS - 1))), VIEWPORT_SIZE, PROJECTION_MATRIX, INV_PROJECTION_MATRIX);
	}
	if (!shown) {
		discard;
	}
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
	node.material_override = material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 1.0 # 線が体より広がる分
	return node

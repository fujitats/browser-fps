class_name KillBurst
extends Node3D
## 倒した相手の所で起きる爆発と、飛び散る血の粒。動きはシェーダーが計算するので、粒が増えても描くのは2回で済む。

const SECONDS: float = 1.0
const BLOOD: int = 0xd0000e

## 血の粒。1粒が1枚の板で、飛ぶ向きへ伸びる。CUSTOM0 は初めの速さ(xyz)と大きさ
const DROPS: String = "
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled, depth_draw_never, skip_vertex_transform;
uniform vec3 color : source_color;
uniform float age;
uniform float seconds;
varying float seen;

void vertex() {
	vec3 speed = CUSTOM0.xyz;
	vec3 at = VERTEX + speed * (1.0 - exp(-1.6 * age)) / 1.6 - vec3(0.0, 5.5 * age * age, 0.0);
	vec3 now = speed * exp(-1.6 * age) - vec3(0.0, 11.0 * age, 0.0);
	vec3 middle = (MODELVIEW_MATRIX * vec4(at, 1.0)).xyz;
	vec2 way = (mat3(MODELVIEW_MATRIX) * now).xy;
	float pace = length(way);
	way = pace > 0.01 ? way / pace : vec2(0.0, 1.0);
	float size = CUSTOM0.w * (1.0 - 0.55 * age / seconds);
	vec2 corner = UV * size * vec2(1.0, 1.0 + min(2.6, pace * 0.34));
	VERTEX = middle + vec3(vec2(way.y, -way.x) * corner.x + way * corner.y, 0.0);
	// 目の前を横切る粒は消し、視界をふさがない
	seen = smoothstep(0.7, 1.6, -middle.z) * (1.0 - smoothstep(0.7 * seconds, seconds, age));
}

void fragment() {
	float off = length(UV);
	float shine = 1.0 - smoothstep(0.1, 0.4, length(UV - vec2(-0.3, 0.35)));
	ALBEDO = color * (1.0 - 0.45 * off) + vec3(0.45, 0.2, 0.2) * shine;
	ALPHA = (1.0 - smoothstep(0.75, 1.0, off)) * seen;
}
"

## 爆発。いつも画面を向く1枚の板に、光る芯・広がる輪・血の霧を描く
const BLAST: String = "
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled, depth_draw_never, skip_vertex_transform;
uniform vec3 color : source_color;
uniform vec3 blood : source_color;
uniform float age;
uniform float radius;
uniform float turn;

void vertex() {
	vec3 middle = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	// 近くで倒しても、画面をおおわない大きさまでにする
	VERTEX = middle + vec3(UV * min(radius, 0.42 * length(middle)), 0.0);
	// 床や後ろの壁に切られないよう、見た目の大きさのまま目の方へ寄せる
	VERTEX *= 1.0 - min(0.35, 1.5 / length(middle));
}

float ragged(float angle, float seed) {
	return 0.5 + 0.2 * sin(angle * 5.0 + seed) + 0.17 * sin(angle * 9.0 - seed * 2.3) + 0.13 * sin(angle * 17.0 + seed * 4.1);
}

void fragment() {
	float off = length(UV);
	float angle = atan(UV.y, UV.x);
	float grow = 1.0 - exp(-age * 13.0);
	// 芯: とがった光。すぐ消える
	float spikes = mix(0.16, 0.34 + 0.5 * pow(ragged(angle, turn), 2.0), min(1.0, age * 18.0 + 0.35));
	float core = (1.0 - smoothstep(spikes * 0.55, spikes, off)) * (1.0 - smoothstep(0.03, 0.17, age));
	// 輪: 外へ広がりながら細くなる
	float ring = (1.0 - smoothstep(0.0, 0.07 * (1.2 - grow) + 0.012, abs(off - 0.94 * grow))) * (1.0 - smoothstep(0.08, 0.3, age));
	// 霧: ふちのぎざぎざな血の色。薄いまま消える
	float edge = grow * (0.42 + 0.42 * ragged(angle, turn + 1.7));
	float mist = (1.0 - smoothstep(edge * 0.35, edge, off)) * 0.62 * (1.0 - smoothstep(0.08, 0.5, age));
	vec3 light = mix(color, vec3(1.0, 0.97, 0.88), clamp(1.0 - off / max(spikes, 0.01) * 1.5, 0.0, 1.0));
	float bright = max(core, ring * 0.9);
	ALBEDO = mix(blood, light, clamp(bright / max(bright + mist, 0.001), 0.0, 1.0));
	ALPHA = clamp(max(bright, mist), 0.0, 1.0) * (1.0 - smoothstep(0.96, 1.0, off));
}
"

static var _drops_shader: Shader = make_shader(DROPS)
static var _blast_shader: Shader = make_shader(BLAST)

var age: float = 0.0
var _materials: Array[ShaderMaterial] = []


static func make_shader(code: String) -> Shader:
	var shader: Shader = Shader.new()
	shader.code = code
	return shader


## 描き方の見本。始める前に一度描いておくため。
static func samples() -> Array[Material]:
	var made: Array[Material] = []
	for shader: Shader in [_drops_shader, _blast_shader]:
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = shader
		made.append(material)
	return made


## 原点を、爆ぜる所(胸の高さ)に置いて使う。
func _init(style: KillStyle) -> void:
	_add(_drops(style), _drops_shader, 1)
	_add(_board(style.blast), _blast_shader, 2)
	_materials[0].set_shader_parameter("color", Shapes.color(BLOOD))
	_materials[0].set_shader_parameter("seconds", SECONDS)
	_materials[1].set_shader_parameter("color", Shapes.color(style.color))
	_materials[1].set_shader_parameter("blood", Shapes.color(BLOOD))
	_materials[1].set_shader_parameter("radius", style.blast)
	_materials[1].set_shader_parameter("turn", randf() * TAU)
	advance(0.0)


func _add(mesh: ArrayMesh, shader: Shader, order: int) -> void:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = shader
	material.render_priority = order
	_materials.append(material)
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## dt 秒進める。終わったら false。
func advance(dt: float) -> bool:
	age += dt
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter("age", maxf(0.0, age - KillStyle.HOLD))
	return age < SECONDS + KillStyle.HOLD


static func _drops(style: KillStyle) -> ArrayMesh:
	var starts: PackedVector3Array = PackedVector3Array()
	var speeds: PackedFloat32Array = PackedFloat32Array()
	for i: int in style.drops:
		var way: Vector3 = Vector3(randfn(0.0, 1.0), randfn(0.35, 0.8), randfn(0.0, 1.0)).normalized()
		var speed: Vector3 = way * style.speed * randf_range(0.35, 1.25)
		# 大きな粒は少なく、細かい粒を多くする
		var size: float = lerpf(0.022, 0.085, randf() ** 3.0)
		for corner: int in 4:
			starts.append(way * randf_range(0.05, 0.25))
			speeds.append_array(PackedFloat32Array([speed.x, speed.y, speed.z, size]))
		for corner: int in range(starts.size() - 3, starts.size()):
			starts[corner] = starts[starts.size() - 4] # 1粒の4つの角は、同じ所から飛ぶ
	return boards(starts, speeds, style.speed * 1.5 + 4.0)


static func _board(radius: float) -> ArrayMesh:
	var starts: PackedVector3Array = PackedVector3Array()
	starts.resize(4)
	return boards(starts, PackedFloat32Array(), radius)


## 板の並び。starts は4つで1枚。reach は、動いても届く範囲(m)で、画面の外かどうかを決めるのに使う。
static func boards(starts: PackedVector3Array, custom: PackedFloat32Array, reach: float) -> ArrayMesh:
	var corners: PackedVector2Array = PackedVector2Array()
	for i: int in starts.size() >> 2:
		corners.append_array(PackedVector2Array([Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]))
	var mesh: ArrayMesh = flat_boards(starts, corners, custom)
	mesh.custom_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2.0)
	return mesh


static func flat_boards(points: PackedVector3Array, corners: PackedVector2Array, custom: PackedFloat32Array) -> ArrayMesh:
	var indices: PackedInt32Array = PackedInt32Array()
	for first: int in range(0, points.size(), 4):
		indices.append_array(PackedInt32Array([first, first + 1, first + 2, first, first + 2, first + 3]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = corners
	arrays[Mesh.ARRAY_INDEX] = indices
	var format: int = 0
	if not custom.is_empty():
		arrays[Mesh.ARRAY_CUSTOM0] = custom
		format = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	return mesh

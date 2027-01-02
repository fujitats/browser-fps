class_name CorpseGore
extends RefCounted
## 残った体の血と、頭を撃たれて倒された体の首の切り口。体の素材は変えず、上に1枚重ねて描くので、どのスキンや色の体にもそのまま付く。

## 倒されてから、血が体に広がりきるまでの秒
const SOAK_SECONDS: float = 1.1
## 血の濃い所。体の足元から見た位置で、前は -z
const CHEST: Vector3 = Vector3(0.05, 1.16, -0.2)
const NECK: Vector3 = Vector3(0.0, 1.4, 0.0)
## 首の残り。血の付いた首の上に、赤い肉と白い骨が見える。まわりの血と見分けられるように、明るさを変える
const STUB_COLOR: int = 0x7a1218
const FLESH_COLOR: int = 0xd24a50
const BONE_COLOR: int = 0xf2e8d0
const STUB: Vector3 = Vector3(0.28, 0.1, 0.28)
const STUB_AT: Vector3 = Vector3(0.0, 1.44, 0.0)
## 肉の箱 [大きさ, 位置]。高さをそろえず、ちぎれたように見せる
const FLESH: Array[Array] = [
	[Vector3(0.22, 0.03, 0.22), Vector3(0.0, 1.495, 0.0)],
	[Vector3(0.09, 0.07, 0.1), Vector3(-0.09, 1.52, 0.07)],
	[Vector3(0.1, 0.05, 0.07), Vector3(0.07, 1.515, 0.09)],
	[Vector3(0.08, 0.04, 0.09), Vector3(0.09, 1.51, -0.07)],
]
const BONE: Vector3 = Vector3(0.09, 0.1, 0.09)
const BONE_AT: Vector3 = Vector3(0.0, 1.53, 0.0)

## 血のしみ・飛んだ粒・垂れた筋。模様は体の足元から見た位置で決めるので、胴と脚の継ぎ目でつながる。
## 濃い所は乾いて暗く、ぬれた所は光る。
const CODE: String = "
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;
uniform vec3 color : source_color;
uniform vec3 light_color : source_color;
uniform vec3 part; // 部品の真ん中
uniform vec3 wound; // 血の濃い所
uniform float seed;
uniform float soak = 1.0;
uniform float opacity = 1.0;
uniform float light = 0.0;
varying vec3 point;
varying vec3 face;

void vertex() {
	point = VERTEX + part;
	face = NORMAL;
}

float chance(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(chance(i), chance(i + vec3(1.0, 0.0, 0.0)), f.x), mix(chance(i + vec3(0.0, 1.0, 0.0)), chance(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(chance(i + vec3(0.0, 0.0, 1.0)), chance(i + vec3(1.0, 0.0, 1.0)), f.x), mix(chance(i + vec3(0.0, 1.0, 1.0)), chance(i + vec3(1.0)), f.x), f.y), f.z);
}

void fragment() {
	vec3 at = point + seed * vec3(17.0, 31.0, 23.0);
	float far = length((point - wound) * vec3(1.0, 0.75, 1.0));
	// しみ: 濃い所から離れるほど、まばらになる
	float blot = noise(at * 5.0) * 0.55 + noise(at * 12.0) * 0.3 + noise(at * 29.0) * 0.15;
	float inside = blot - mix(0.24, 0.6, smoothstep(0.05, 0.75, far / mix(0.3, 1.0, soak)));
	// 垂れた筋: 仰向けの体の横を、背中の方へ流れる
	float run = noise(vec3(at.x * 3.0, at.y * 21.0, at.z * 2.0)) - 0.58 - 0.12 * smoothstep(0.3, 1.2, far);
	inside = max(inside, mix(-1.0, run, step(0.5, abs(face.x))));
	// 飛んだ粒
	vec3 cell = floor(at * 9.0);
	vec3 middle = vec3(chance(cell), chance(cell + 41.0), chance(cell + 83.0)) * 0.5 + 0.25;
	float drop = mix(0.02, 0.26, pow(chance(cell + 127.0), 2.0)) - length(fract(at * 9.0) - middle);
	inside = max(inside, drop * 0.5);
	float soft = fwidth(inside) + 0.004;
	float wet = smoothstep(0.02, 0.2, inside);
	// 表面のでこぼこで、ぬれた所に細かい照りが出る
	vec3 bump = vec3(noise(at * 15.0), noise(at * 15.0 + 7.3), noise(at * 15.0 + 13.9)) - 0.5;
	NORMAL = normalize(NORMAL + bump * 1.3 * wet);
	ALBEDO = color * mix(1.0, 0.6, wet);
	ROUGHNESS = mix(0.5, 0.2, wet);
	SPECULAR = 0.9;
	EMISSION = light_color * light;
	ALPHA = smoothstep(-soft, soft, inside) * 0.95 * smoothstep(0.0, 0.15, soak) * opacity;
}
"

static var _shader: Shader = KillBurst.make_shader(CODE)

var _layers: Array[ShaderMaterial] = []


## 描き方の見本。始める前に一度描いておくため。
static func sample() -> ShaderMaterial:
	var made: ShaderMaterial = ShaderMaterial.new()
	made.shader = _shader
	made.render_priority = -1 # 体の後、輪郭の線の前に描く。線の色は血で変わらない
	made.set_shader_parameter("color", Shapes.color(BloodStain.COLOR))
	return made


## avatar の体の部品 parts に血を付ける。同じ体(id)には、どの画面でも同じ模様が付く。
func _init(avatar: Avatar, parts: Array[MeshInstance3D], id: int, headless: bool) -> void:
	for part: MeshInstance3D in parts:
		var layer: ShaderMaterial = sample()
		layer.set_shader_parameter("part", _middle_of(part, avatar))
		layer.set_shader_parameter("wound", NECK if headless else CHEST)
		layer.set_shader_parameter("seed", fmod(id * 0.618, 1.0))
		layer.set_shader_parameter("light_color", Shapes.color(CorpseFigure.COLOR))
		part.material_overlay = layer
		_layers.append(layer)


func paint(soak: float, opacity: float, light: float) -> void:
	for layer: ShaderMaterial in _layers:
		layer.set_shader_parameter("soak", soak)
		layer.set_shader_parameter("opacity", opacity)
		layer.set_shader_parameter("light", light)


## 首の切り口。血を重ねるのは、初めの1つ(首の残り)だけ。
static func stump() -> Array[MeshInstance3D]:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row: Array in FLESH:
		var box: BoxMesh = BoxMesh.new()
		box.size = row[0]
		tool.append_from(box, 0, Transform3D(Basis.IDENTITY, row[1] as Vector3))
	var flesh: MeshInstance3D = MeshInstance3D.new()
	flesh.mesh = tool.commit()
	flesh.material_override = Shapes.lit(FLESH_COLOR)
	return [Shapes.box(STUB, Shapes.lit(STUB_COLOR), STUB_AT), flesh, Shapes.box(BONE, Shapes.lit(BONE_COLOR), BONE_AT)]


static func _middle_of(part: Node3D, avatar: Avatar) -> Vector3:
	var at: Vector3 = Vector3.ZERO
	while part != avatar:
		at = part.transform * at
		part = part.get_parent_node_3d()
	return at

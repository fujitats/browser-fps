class_name BloodStain
extends MeshInstance3D
## 倒した相手のまわりの床と壁に付く、血の跡。1回倒した分を1つの立体にまとめ、時間がたつと消える。

const SECONDS: float = 10.0
const FADE: float = 2.5
## いちどに残す跡の数。超えたら、古いほうから消す
const MOST: int = 96
## 血が飛んで付く距離(m)。届く所に壁がなければ、そこから床へ落ちる
const REACH: float = 3.2
const FALL: float = 9.0
## 面とちらつかないように浮かせる高さ(m)
const LIFT: float = 0.012
const COLOR: int = 0xb8000c

## 跡の形。まわりのぎざぎざ・飛んだ粒・壁を垂れる筋。CUSTOM0 は、形の種・付くまでの秒・壁か
const CODE: String = "
shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_never;
uniform vec3 color : source_color;
uniform float age;
uniform float fade;
varying flat vec3 kind;

void vertex() {
	kind = CUSTOM0.xyz;
}

float chance(float n) {
	return fract(sin(n * 91.7 + kind.x * 37.3) * 4375.85);
}

void fragment() {
	float since = age - kind.y;
	vec2 at = UV / mix(0.45, 1.0, clamp(since * 9.0, 0.0, 1.0)); // 当たった瞬間に広がる
	float angle = atan(at.y, at.x);
	float s = kind.x * 6.283;
	float rim = 0.37 + 0.06 * sin(angle * 2.0 + s) + 0.035 * sin(angle * 5.0 - s * 3.0) + 0.015 * sin(angle * 13.0 + s * 7.0) + 0.16 * pow(max(0.0, sin(angle * 9.0 + s * 5.0) * sin(angle * 2.0 + s * 2.0)), 3.0);
	float inside = rim - length(at);
	for (int i = 0; i < 12; i++) { // まわりに飛んだ粒
		float n = float(i);
		float way = chance(n) * 6.283;
		vec2 spot = vec2(cos(way), sin(way)) * mix(0.45, 0.88, chance(n + 20.0));
		inside = max(inside, mix(0.02, 0.085, pow(chance(n + 40.0), 2.0)) - length(at - spot));
	}
	if (kind.z > 0.5) { // 壁では、ゆっくり垂れる
		for (int i = 0; i < 4; i++) {
			float n = float(i) + 60.0;
			float x = mix(-0.28, 0.28, chance(n));
			float low = -0.15 - (0.25 + 0.5 * chance(n + 10.0)) * (1.0 - exp(-max(0.0, since) * 1.3));
			vec2 near = vec2(x, clamp(at.y, low, 0.0));
			inside = max(inside, mix(0.018, 0.034, chance(n + 20.0)) - length(at - near));
		}
	}
	float soft = fwidth(inside) + 0.004;
	float wet = smoothstep(0.0, 0.12, inside);
	ALBEDO = color * mix(0.72, 1.12, wet); // ふちは暗く、中は明るい
	ALPHA = smoothstep(-soft, soft, inside) * 0.94 * fade * step(0.0, since);
}
"

static var _shader: Shader = KillBurst.make_shader(CODE)

var age: float = 0.0
## 跡の数
var count: int = 0


## 描き方の見本。始める前に一度描いておくため。
static func sample() -> Material:
	var made: ShaderMaterial = ShaderMaterial.new()
	made.shader = _shader
	return made


## at は、爆ぜた所。いまのマップ(Arena)の面に付ける。
func _init(at: Vector3, style: KillStyle) -> void:
	var points: PackedVector3Array = PackedVector3Array()
	var corners: PackedVector2Array = PackedVector2Array()
	var kinds: PackedFloat32Array = PackedFloat32Array()
	for i: int in style.stains:
		var way: Vector3 = Vector3.DOWN
		if i > 0: # 1つめは真下。残りは、まわりへ均等に散らす
			var turn: float = (i + randf()) / (style.stains - 1) * TAU
			way = Vector3(cos(turn), randf_range(-0.9, 0.2), sin(turn)).normalized()
		_splash(at, way, style.stain_size * (1.25 if i == 0 else randf_range(0.5, 1.0)), points, corners, kinds)
	count = points.size() >> 2
	if count > 0:
		mesh = KillBurst.flat_boards(points, corners, kinds)
	var material: ShaderMaterial = sample()
	material.set_shader_parameter("color", Shapes.color(COLOR))
	material.render_priority = -1 # 影や輪郭の線より先に描く
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	advance(0.0)


## dt 秒進める。消え終わったら false。
func advance(dt: float) -> bool:
	age += dt
	var material: ShaderMaterial = material_override as ShaderMaterial
	material.set_shader_parameter("age", maxf(0.0, age - KillStyle.HOLD))
	material.set_shader_parameter("fade", clampf((SECONDS - age) / FADE, 0.0, 1.0))
	return age < SECONDS


## at から way へ飛んだ血が当たる面に、跡を1つ足す。
static func _splash(at: Vector3, way: Vector3, size: float, points: PackedVector3Array, corners: PackedVector2Array, kinds: PackedFloat32Array) -> void:
	var limit: float = FALL if way == Vector3.DOWN else REACH * randf_range(0.35, 1.0)
	var far: float = _ray(at, way, limit)
	var flown: float = far
	if far >= limit: # 壁に届かなければ、そこから床へ落ちる
		at += way * limit
		way = Vector3.DOWN
		far = _ray(at, way, FALL)
		flown += far
		if far >= FALL:
			return
	var hit: Vector3 = at + way * far
	var face: AABB = AABB(Vector3(-Arena.HALF, 0.0, -Arena.HALF), Vector3(Arena.HALF * 2.0, 0.0, Arena.HALF * 2.0)) # 地面
	var axis: int = Vector3.AXIS_Y
	var side: float = 1.0
	if hit.y > 1e-3:
		var box: MapBox = _box_at(hit + way * 2e-3)
		if box == null:
			return
		face = AABB(Vector3(box.x0, box.y0, box.z0), Vector3(box.x1 - box.x0, box.y1 - box.y0, box.z1 - box.z0))
		var nearest: float = INF
		for i: int in 3:
			if absf(way[i]) < 1e-6:
				continue
			var gap: float = absf(hit[i] - (face.position[i] if way[i] > 0.0 else face.end[i]))
			if gap < nearest:
				nearest = gap
				axis = i
				side = -signf(way[i])
	var across: int = Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X
	var up: int = Vector3.AXIS_Z if axis == Vector3.AXIS_Y else Vector3.AXIS_Y
	# 面からはみ出す分は切り落とす。角の外に浮いて見えるのを防ぐ
	var low: Vector2 = Vector2(maxf(hit[across] - size, face.position[across]), maxf(hit[up] - size, face.position[up]))
	var high: Vector2 = Vector2(minf(hit[across] + size, face.end[across]), minf(hit[up] + size, face.end[up]))
	var kind: PackedFloat32Array = PackedFloat32Array([randf(), flown / 14.0, float(axis != Vector3.AXIS_Y), 0.0])
	for corner: Vector2 in [low, Vector2(high.x, low.y), high, Vector2(low.x, high.y)]:
		var point: Vector3 = Vector3.ZERO
		point[axis] = hit[axis] + side * LIFT
		point[across] = corner.x
		point[up] = corner.y
		points.append(point)
		corners.append((corner - Vector2(hit[across], hit[up])) / size)
		kinds.append_array(kind)


static func _ray(at: Vector3, way: Vector3, limit: float) -> float:
	return BodyPhysics.ray_map(PackedFloat64Array([at.x, at.y, at.z]), PackedFloat64Array([way.x, way.y, way.z]), limit)


static func _box_at(at: Vector3) -> MapBox:
	for b: MapBox in Arena.on_ray(Arena.ray_cell_of(at.x), Arena.ray_cell_of(at.z)):
		if at.x >= b.x0 and at.x <= b.x1 and at.y >= b.y0 and at.y <= b.y1 and at.z >= b.z0 and at.z <= b.z1:
			return b
	return null

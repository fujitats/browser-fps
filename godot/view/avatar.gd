class_name Avatar
extends Node3D
## ほかの人(ボット)の見た目。当たり判定と同じだけ体を下げて描く。名前は出さない。

## 体の箱の大きさ(m)。どのスキンでも同じ
const HEAD: Vector3 = Vector3(0.45, 0.4, 0.45)
const EYES: Vector3 = Vector3(0.36, 0.1, 0.05)
const EYES_AT: Vector3 = Vector3(0.0, 0.03, -0.24)
const TORSO: Vector3 = Vector3(0.7, 0.75, 0.45)
const LEG: Vector3 = Vector3(0.24, 0.65, 0.3)
## いつもの姿の色。胴は人ごとに違う
const SKIN_COLOR: int = 0xf0c7a0
const EYES_COLOR: int = 0x1b2030
const LEG_COLOR: int = 0x2b3345

var _upper: Node3D = Node3D.new() # 胴から上。しゃがむと丸ごと下がる
var _torso: Node3D = Node3D.new() # 滑るときに反るのは胴だけ。頭は当たり判定と同じ、足元の真上に置く
var _legs: Node3D = Node3D.new() # 付け根を軸に、しゃがむと前へ折れる
var _head: Node3D = Node3D.new()
var _gun: MeshInstance3D
var _materials: Array[StandardMaterial3D] = []
var _lines: Array[MeshInstance3D] = [] # 敵の本人の輪郭の線。無敵の間は薄くする
var _guarded: bool = false


## enemy は、見ている人の敵か。敵なら、本人は赤、分身はオレンジの線で縁取る。
func _init(p: Snapshot.PlayerView, enemy: bool = false) -> void:
	var legs: StandardMaterial3D = _paint(p, SkinArt.Part.LEGS, LEG_COLOR)
	_torso.add_child(Shapes.box(TORSO, _paint(p, SkinArt.Part.TORSO, p.color), Vector3(0.0, 1.02, 0.0)))
	_legs.add_child(Shapes.box(LEG, legs, Vector3(-0.18, -0.33, 0.0)))
	_legs.add_child(Shapes.box(LEG, legs, Vector3(0.18, -0.33, 0.0)))
	_head.position.y = Rules.EYE
	_head.add_child(Shapes.box(HEAD, _paint(p, SkinArt.Part.HEAD, SKIN_COLOR), Vector3.ZERO))
	_head.add_child(Shapes.box(EYES, Shapes.lit(EYES_COLOR), EYES_AT) if p.skin == Skins.PLAIN else SkinArt.eyes(p.skin))
	_gun = GunArt.carried(p.skin)
	_head.add_child(_gun)
	_upper.add_child(_torso)
	_upper.add_child(_head)
	add_child(_upper)
	add_child(_legs)
	for part: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		_materials.append(part.material_override as StandardMaterial3D)
	if enemy:
		var clone: bool = p.owner != 0
		var lines: Array[MeshInstance3D] = [_outline(_torso, 1, clone), _outline(_legs, 2, clone), _outline(_head, 1, clone)] # 目の線と銃は縁取らない。体の前に重なって、輪郭が読みにくくなる
		_torso.add_child(lines[0])
		_legs.add_child(lines[1])
		_head.add_child(lines[2])
		if not clone:
			_lines = lines


## 体の部品の素材。いつもの姿は単色(rgb)で、ほかのスキンは絵を貼る。
static func _paint(p: Snapshot.PlayerView, part: SkinArt.Part, rgb: int) -> StandardMaterial3D:
	return Shapes.lit(rgb) if p.skin == Skins.PLAIN else SkinArt.material(p.skin, part)


## 体の部品 part の、初めの count 個の箱を縁取る線。部品の動きに付いていく。
static func _outline(part: Node3D, count: int, clone: bool) -> MeshInstance3D:
	var boxes: Array[AABB] = []
	for i: int in count:
		var box: MeshInstance3D = part.get_child(i) as MeshInstance3D
		boxes.append(box.transform * box.get_aabb())
	return Outline.around(boxes, clone)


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
	_show_guard(p.guard > 0.0, Time.get_ticks_msec() / 1000.0)


## 無敵の間の、体と輪郭の線の濃さ。wave は 0 から 1。
static func guard_opacity(wave: float) -> float:
	return 0.35 + 0.3 * wave


## 復活後の無敵。体を水色に光らせ、1秒に1回ほどの速さで透け方を変える。輪郭の線も同じだけ透けさせる。now は秒。
func _show_guard(on: bool, now: float) -> void:
	if not on and not _guarded:
		return
	_guarded = on
	var wave: float = 0.5 + 0.5 * sin(now * TAU)
	for line: MeshInstance3D in _lines:
		line.material_override = Outline.guarded_material(guard_opacity(wave)) if on else Outline.material()
	for material: StandardMaterial3D in _materials:
		glow(material, on, wave)


## 素材を、無敵の水色に光らせるか、元に戻す。wave は透け方と明るさの波で、0 から 1。
static func glow(material: StandardMaterial3D, on: bool, wave: float) -> void:
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if on else BaseMaterial3D.TRANSPARENCY_DISABLED
	# 透けていても奥行きを残し、輪郭の線より先に描いて、線が体の中に透けないようにする
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS if on else BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	material.render_priority = -1 if on else 0
	material.albedo_color.a = guard_opacity(wave) if on else 1.0
	material.emission_enabled = on
	material.emission = Shapes.color(Shapes.GUARD_COLOR)
	material.emission_energy_multiplier = 0.45 + 0.4 * wave

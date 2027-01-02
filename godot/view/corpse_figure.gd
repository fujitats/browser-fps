class_name CorpseFigure
extends Node3D
## その場に残った体の1つの見た目。倒れ、横たわり、消える前に薄くなり、吸収されると吸った人へ吸い込まれる。いつ消えるかは試合(Corpses)が決める。

## 体の線と、触れられる範囲の輪の色。敵の赤や分身のオレンジと違い、取りに行くものだと分かる淡い緑。分身の体も同じ色
const COLOR: int = 0x8dffd0
const BLOOD: int = 0xb8000c
## 立った姿から倒れきるまでの秒
const FALL_SECONDS: float = 0.5
## 吸い込まれる秒と、先に飛ぶ粒の数
const SUCK_SECONDS: float = 0.45
const BITS: int = 22
## 薄くなる間の、1秒の点滅の回数
const BLINKS: float = 2.0

var _body: Node3D = Node3D.new()
var _ring: MeshInstance3D
var _ring_material: StandardMaterial3D = Shapes.flat(COLOR, 0.99)
var _line: ShaderMaterial = Outline.colored(COLOR)
var _materials: Array[StandardMaterial3D] = []
## 首の切り口の素材。胴より後に描き、薄くなるときに胴の中の根元が透けないようにする
var _cut: Array[StandardMaterial3D] = []
var _gore: CorpseGore
## 体の上の端の高さ(m)
var _top: float = 1.7
## 頭が向く向き
var _way: float
## 吸い込まれ始めてからの秒。負なら、まだ吸収されていない
var _sucked: float = -1.0
var _from: Vector3
var _bits: Array[MeshInstance3D] = []
var _starts: PackedVector3Array = PackedVector3Array()


func _init(c: Snapshot.CorpseView) -> void:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.skin = c.skin
	p.tint = c.tint
	p.color = c.color
	p.alive = true
	var avatar: Avatar = Avatar.new(p, true)
	avatar.show_state(p)
	avatar._gun.visible = false # 仰向けになると、銃が真上へ突き出る
	if c.headless:
		avatar._head.visible = false
		_top = CorpseGore.NECK.y
		for part: MeshInstance3D in CorpseGore.stump():
			avatar.add_child(part)
			_cut.append(part.material_override)
	_body.add_child(avatar)
	add_child(_body)
	var flesh: Array[MeshInstance3D] = []
	for part: MeshInstance3D in avatar.find_children("*", "MeshInstance3D", true, false):
		if part.material_override is ShaderMaterial: # 敵の輪郭の線
			part.material_override = _line
		elif _is_shown(part, avatar):
			_materials.append(part.material_override)
			if _cut.find(part.material_override) < 1: # 切り口の肉と骨は、血に紛れないようにする
				flesh.append(part)
	_gore = CorpseGore.new(avatar, flesh, c.id, c.headless)
	var points: PackedVector3Array = PackedVector3Array()
	for i: int in 48:
		for n: int in [i, i + 1]:
			points.append(Vector3(cos(TAU * n / 48.0), 0.0, sin(TAU * n / 48.0)))
	_ring = Shapes.lines(points, _ring_material)
	_ring.position.y = 0.04
	add_child(_ring)
	_way = _clear_way(c)
	show_state(c)


## 隠した部品(銃・弾を込める手・なくなった頭)の中ではないか。
static func _is_shown(part: Node3D, avatar: Avatar) -> bool:
	while part != avatar:
		if not part.visible:
			return false
		part = part.get_parent_node_3d()
	return true


func show_state(c: Snapshot.CorpseView) -> void:
	if _sucked >= 0.0:
		return
	position = Vector3(c.x, c.y, c.z)
	_lay(clampf((Corpse.SECONDS - c.left) / FALL_SECONDS, 0.0, 1.0))
	_ring.visible = Corpses.ABSORBED
	_ring.scale = Vector3.ONE * Corpse.REACH
	var opacity: float = opacity_at(c.left)
	_ring_material.albedo_color.a = opacity * 0.6
	_line.set_shader_parameter("opacity", opacity if Corpses.ABSORBED else 0.0) # 取りに行けない体には、印を付けない
	_paint(opacity, 0.0)
	_gore.paint(clampf((Corpse.SECONDS - c.left) / CorpseGore.SOAK_SECONDS, 0.0, 1.0), opacity, 0.0)


## 残りの秒での濃さ。消える前の Corpse.FADE 秒で、点滅しながら薄くなる。
static func opacity_at(left: float) -> float:
	if left >= Corpse.FADE:
		return 1.0
	var share: float = clampf(left / Corpse.FADE, 0.0, 1.0)
	return lerpf(0.12, 0.85, share) * (0.75 + 0.25 * cos((Corpse.FADE - left) * BLINKS * TAU))


## 倒れ具合。0 は立った姿、1 は仰向けで、体の真ん中が残った所に来る。
func _lay(share: float) -> void:
	var down: float = share * share
	var turn: Basis = Basis(Vector3.UP, _way) * Basis(Vector3.RIGHT, PI / 2.0 * down)
	_body.transform = Transform3D(turn, Basis(Vector3.UP, _way) * Vector3(0.0, Avatar.TORSO.z / 2.0 * down, -Rules.HEIGHT / 2.0 * down))


## 体の濃さと、緑の光の強さ。復活後の無敵と同じ描き方なので、試合中に初めて描いても止まらない。
func _paint(opacity: float, light: float) -> void:
	var on: bool = opacity < 1.0 or light > 0.0
	for material: StandardMaterial3D in _materials:
		Avatar.glow(material, on, 0.0)
		material.render_priority = (-2 if material in _cut else -3) if on else 0 # 血(-1)より先に描く
		material.albedo_color.a = opacity
		material.emission = Shapes.color(COLOR)
		material.emission_energy_multiplier = light


## 壁に埋まらず、床からはみ出さない向きを選ぶ。後ろへ倒れる向きから順に見る。
static func _clear_way(c: Snapshot.CorpseView) -> float:
	var at: PackedFloat64Array = PackedFloat64Array([c.x, c.y + 0.3, c.z])
	at[1] -= maxf(0.0, BodyPhysics.ray_map(at, PackedFloat64Array([0.0, -1.0, 0.0])) - 0.3) # 空中で倒されたら、落ちる先で見る
	var best: float = c.yaw
	var most: float = -1.0
	for step: int in [0, 1, -1, 2, -2, 3, -3, 4]:
		var way: float = c.yaw + step * PI / 4.0
		var room: float = 0.0
		for side: float in [1.0, -1.0]:
			var x: float = sin(way) * side
			var z: float = cos(way) * side
			var reach: float = Rules.HEIGHT / 2.0 + 0.1
			var free: float = BodyPhysics.ray_map(at, PackedFloat64Array([x, 0.0, z]), reach)
			var end: PackedFloat64Array = PackedFloat64Array([at[0] + x * free * 0.8, at[1], at[2] + z * free * 0.8])
			room += free + float(BodyPhysics.ray_map(end, PackedFloat64Array([0.0, -1.0, 0.0])) < 0.5)
		if room > most + 0.01:
			most = room
			best = way
	return best


## 吸収された。ここから advance で、吸った人へ吸い込まれる。
func suck() -> void:
	_sucked = 0.0
	_from = position
	_lay(1.0)
	_ring.visible = false
	_line.set_shader_parameter("opacity", 1.0)
	for i: int in BITS:
		_bits.append(Shapes.box(Vector3.ONE * randf_range(0.03, 0.09), Shapes.flat(BLOOD if i % 3 else COLOR, 0.99), Vector3.ZERO))
		_bits[-1].top_level = true
		_starts.append(_from + _body.transform * Vector3(randf_range(-0.35, 0.35), randf_range(0.1, _top), randf_range(-0.2, 0.2)))
		add_child(_bits[-1])
		_bits[-1].global_position = _starts[-1]


func is_sucked() -> bool:
	return _sucked >= 0.0


## 吸い込みを dt 秒進める。to は吸った人の体の真ん中。終わったら false。
func advance(dt: float, to: Vector3) -> bool:
	_sucked += dt
	var share: float = minf(1.0, _sucked / SUCK_SECONDS)
	position = _from.lerp(to, share ** 3) + Vector3.UP * sin(share * PI) * 0.25
	rotation.y = share * share * 5.0
	scale = Vector3.ONE * maxf(0.02, 1.0 - share ** 2)
	_paint(1.0 - 0.5 * share, 0.3 + 1.2 * share)
	_gore.paint(1.0, 1.0 - 0.5 * share, 0.3 + 1.2 * share)
	for i: int in BITS: # 体より先に、渦を巻いて飛ぶ
		var late: float = 0.35 * i / BITS
		var own: float = clampf((share - late) / (1.0 - 0.35), 0.0, 1.0)
		var swirl: float = i * 2.4 + own * 7.0
		_bits[i].global_position = _starts[i].lerp(to, own * own) + Vector3(cos(swirl), sin(swirl) * 0.6, sin(swirl)) * 0.3 * sin(own * PI)
		_bits[i].visible = own < 1.0
	return share < 1.0

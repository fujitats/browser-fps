class_name SkillEffects
extends Node3D
## 使っている間のスキルの見た目。グラップルのワイヤー・シールドの盾・スピードの残像。ほかの人の分は、届いた試合のようすだけから描く。

## ワイヤーが先まで伸びきる秒
const SHOOT_TIME: float = 0.1
const WIRE_WIDTH: float = 0.045
## ワイヤーに並ぶ玉の間隔(m)と、手元へ流れる速さ(m/秒)
const BEAD_GAP: float = 1.6
const BEAD_SPEED: float = 9.0
const BEADS: int = 18
## ほかの人の、ワイヤーを持つ所(体に対して)
const HAND: Vector3 = Vector3(0.28, 1.15, -0.35)


## 1人分のワイヤー。
class Wire3D extends Node3D:
	var age: float = 0.0
	var _hook: PackedFloat64Array = PackedFloat64Array()
	var _line: MeshInstance3D
	var _claw: Node3D = Node3D.new()
	var _beads: Array[MeshInstance3D] = []

	func _init(width: float) -> void:
		var bright: StandardMaterial3D = Shapes.flat(SkillArt.WIRE, 0.99)
		_line = Shapes.box(Vector3(width, width, 1.0), bright, Vector3.ZERO)
		add_child(_line)
		for i: int in 3: # 壁をつかむ爪
			var nail: MeshInstance3D = Shapes.box(Vector3(0.07, 0.3, 0.07), bright, Vector3.ZERO)
			nail.rotation = Vector3(0.7, TAU / 3.0 * i, 0.0)
			nail.rotation_order = EULER_ORDER_ZXY
			_claw.add_child(nail)
		add_child(_claw)
		for i: int in BEADS:
			_beads.append(Shapes.box(Vector3.ONE * width * 2.2, Shapes.flat(0xf1e8ff, 0.99), Vector3.ZERO))
			add_child(_beads[-1])

	func place(from: Vector3, hook: PackedFloat64Array, dt: float) -> void:
		if hook != _hook:
			_hook = hook
			age = 0.0
		age += dt
		var end: Vector3 = Vector3(hook[0], hook[1], hook[2])
		var tip: Vector3 = from.lerp(end, minf(1.0, age / SHOOT_TIME))
		var length: float = from.distance_to(tip)
		visible = length > 0.05
		if not visible:
			return
		_line.global_position = (from + tip) / 2.0
		var way: Vector3 = (tip - from) / length
		_line.global_basis = Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT).scaled_local(Vector3(1.0, 1.0, length))
		_claw.global_position = tip
		for i: int in _beads.size():
			var at: float = length - fposmod(age * BEAD_SPEED, BEAD_GAP) - i * BEAD_GAP
			_beads[i].visible = at > 0.3
			_beads[i].global_position = from + way * at


## 1人分のスピードの印。足元の枠は使っている間ずっと、後ろへ流れる帯は動いている間だけ出す。
class Trail3D extends Node3D:
	## 位置は描くたびに変わるとは限らないので、止まったと決めるまで少し待つ(秒)
	const HOLD: float = 0.12
	var _streaks: Node3D = Node3D.new()
	var _waited: float = HOLD

	func _init() -> void:
		var half: Vector3 = Vector3(0.45, 0.03, 0.45)
		var ring: MeshInstance3D = Shapes.lines(Shapes.box_edges(-half, half), Shapes.flat(SkillArt.BOOST, 0.99))
		ring.position.y = 0.06
		add_child(ring)
		for row: Vector3 in [Vector3(-0.28, 0.35, 1.3), Vector3(0.28, 0.6, 1.0), Vector3(-0.3, 1.0, 1.5), Vector3(0.3, 1.25, 1.2), Vector3(0.0, 1.65, 0.9)]:
			_streaks.add_child(Shapes.box(Vector3(0.05, 0.05, row.z), Shapes.flat(SkillArt.BOOST, 0.55), Vector3(row.x, row.y, 0.35 + row.z / 2.0)))
		_streaks.visible = false
		add_child(_streaks)

	func place(feet: Vector3, dt: float) -> void:
		var moved: Vector3 = feet - position
		moved.y = 0.0
		position = feet
		_waited += dt
		if moved.length() > 2.0: # 出し始めと、復活などで飛んだとき
			_waited = HOLD
		elif moved.length() > 0.005:
			_waited = 0.0
			rotation.y = atan2(-moved.x, -moved.z)
		_streaks.visible = _waited < HOLD


## 入れ替わった人が現れた所に立つ光。すぐに消える。
class Puff extends Node3D:
	const TIME: float = 0.5
	var _left: float = TIME
	var _beam: StandardMaterial3D = Shapes.flat(SkillArt.SWAP, 0.6)
	var _edge: StandardMaterial3D = Shapes.flat(SkillArt.SWAP, 0.99)
	var _column: MeshInstance3D = Shapes.box(Vector3(0.7, 3.2, 0.7), _beam, Vector3(0.0, 1.6, 0.0))
	var _rings: Array[MeshInstance3D] = []

	func _init(at: Vector3) -> void:
		position = at
		add_child(_column)
		var half: Vector3 = Vector3(0.5, 0.02, 0.5)
		for i: int in 3:
			_rings.append(Shapes.lines(Shapes.box_edges(-half, half), _edge))
			add_child(_rings[-1])

	func _process(dt: float) -> void:
		_left -= dt
		if _left <= 0.0:
			queue_free()
			return
		var gone: float = 1.0 - _left / TIME
		_beam.albedo_color.a = 0.6 * (1.0 - gone)
		_edge.albedo_color.a = 1.0 - gone
		_column.scale = Vector3(1.0 - gone, 1.0, 1.0 - gone)
		for i: int in _rings.size():
			_rings[i].position.y = 0.1 + i * 0.8
			_rings[i].scale = Vector3.ONE * (1.0 + gone * 1.6)


## 入れ替わる相手の印。壁越しにも見える枠と、頭の上の下向きの矢印。
class Target extends Node3D:
	func _init() -> void:
		var bright: StandardMaterial3D = Ghost.material(SkillArt.SWAP)
		bright.render_priority = 2 # 自分の分身の影より上に描く
		for grow: float in [0.0, 0.03]:
			var half: Vector3 = Vector3(0.48 + grow, 0.0, 0.48 + grow)
			add_child(Shapes.lines(Shapes.box_edges(-half, half + Vector3(0.0, 1.0, 0.0)), bright))
		for i: int in 4:
			var wide: float = 0.1 + 0.16 * i
			add_child(Shapes.box(Vector3(wide, 0.09, wide), bright, Vector3.ZERO))

	func place(p: Snapshot.PlayerView) -> void:
		position = Vector3(p.x, p.y, p.z)
		var top: float = Body.top_of(p.crouch) + 0.15
		for i: int in get_child_count():
			if i < 2:
				get_child(i).scale.y = top
			else:
				get_child(i).position.y = top + 0.2 + 0.1 * (i - 2)


var _wires: Dictionary[int, Wire3D] = {}
var _shields: Dictionary[int, Node3D] = {}
var _trails: Dictionary[int, Trail3D] = {}
## 人ごとの、命の番号と、入れ替えで飛んだ回数
var _warps: Dictionary[int, Vector2i] = {}
var _target: Target = Target.new()
var _own_wire: Wire3D = Wire3D.new(0.02)
var _own_shield: Node3D = _make_shield(0.13)


func _init() -> void:
	add_child(_own_wire)
	add_child(_own_shield)
	add_child(_target)
	_own_wire.visible = false
	_own_shield.visible = false
	_target.visible = false


## 盾。正面と、少し開いた左右の3枚。守る範囲(Shield.HALF_ANGLE)と同じだけ、体の前を囲む。
static func _make_shield(opacity: float) -> Node3D:
	var made: Node3D = Node3D.new()
	var face: StandardMaterial3D = Shapes.flat(SkillArt.SHIELD, opacity)
	var edge: StandardMaterial3D = Shapes.flat(SkillArt.SHIELD, 0.99)
	var half: Vector3 = Vector3(Shield.DISTANCE * tan(Shield.HALF_ANGLE / 3.0), 0.85, 0.015)
	for i: int in 3:
		var turn: Node3D = Node3D.new()
		turn.rotation.y = (i - 1) * Shield.HALF_ANGLE * 2.0 / 3.0
		turn.add_child(Shapes.box(half * 2.0, face, Vector3(0.0, 1.0, -Shield.DISTANCE)))
		var lines: MeshInstance3D = Shapes.lines(Shapes.box_edges(-half, half), edge)
		lines.position = Vector3(0.0, 1.0, -Shield.DISTANCE)
		turn.add_child(lines)
		made.add_child(turn)
	return made


func show_others(players: Array[Snapshot.PlayerView], my_id: int, dt: float) -> void:
	var gone: Array[int] = []
	gone.assign(_wires.keys() + _shields.keys() + _trails.keys())
	for p: Snapshot.PlayerView in players:
		if p.id == my_id or not p.alive:
			continue
		gone = gone.filter(func(id: int) -> bool: return id != p.id)
		var feet: Vector3 = Vector3(p.x, p.y, p.z)
		var warp: Vector2i = Vector2i(p.life, p.warp)
		var before: Vector2i = _warps.get(p.id, warp)
		if before.x == warp.x and before.y != warp.y:
			add_child(Puff.new(feet))
		_warps[p.id] = warp
		_keep(_wires, p.id, not p.hook.is_empty(), func() -> Node3D: return Wire3D.new(WIRE_WIDTH))
		if _wires.has(p.id):
			_wires[p.id].place(feet + HAND.rotated(Vector3.UP, p.yaw), p.hook, dt)
		_keep(_shields, p.id, p.shield > 0.0, _make_shield.bind(0.55))
		if _shields.has(p.id):
			_put_shield(_shields[p.id], feet, p.yaw, p.crouch)
		_keep(_trails, p.id, p.boost, func() -> Node3D: return Trail3D.new())
		if _trails.has(p.id):
			_trails[p.id].place(feet, dt)
	for id: int in gone:
		for kept: Dictionary in [_wires, _shields, _trails]:
			_keep(kept, id, false, Callable())


## wanted の間だけ、その人の分があるようにする。
func _keep(kept: Dictionary, id: int, wanted: bool, make: Callable) -> void:
	if wanted and not kept.has(id):
		kept[id] = make.call()
		add_child(kept[id])
	elif not wanted and kept.has(id):
		kept[id].queue_free()
		kept.erase(id)


static func _put_shield(shield: Node3D, feet: Vector3, yaw: float, crouch: float) -> void:
	shield.position = feet
	shield.rotation.y = yaw
	shield.scale.y = Body.top_of(crouch) / Rules.HEIGHT


## 自分の分。ワイヤーは銃の横(hand)から出す。
func show_own(play: Play, feet: Vector3, hand: Vector3, dt: float) -> void:
	_own_wire.visible = play.alive and not play.body.hook.is_empty()
	if _own_wire.visible:
		_own_wire.place(hand, play.body.hook, dt)
	else:
		_own_wire.age = 0.0
	_own_shield.visible = play.alive and play.shield_left > 0.0
	if _own_shield.visible:
		_put_shield(_own_shield, feet, play.yaw, play.body.crouch)
	var target: Snapshot.PlayerView = play.swap_target()
	_target.visible = target != null
	if target != null:
		_target.place(target)


func clear() -> void:
	show_others([], 0, 0.0)
	_warps.clear()
	_target.visible = false
	_own_wire.visible = false
	_own_shield.visible = false

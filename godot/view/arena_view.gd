class_name ArenaView
extends Node3D
## 試合の3D表示。マップ・ほかの人・弾の線・サーチの影・自分の分身の影・自分の銃を描く。

## 設定した視野に対する、画面の端の広がりの倍率。上下の視野が75度のとき、スコープは25度、ブリンクは87度になる。横の角度にも同じ倍率で効く
const SCOPE_SPREAD: float = tan(deg_to_rad(25.0) / 2.0) / tan(deg_to_rad(75.0) / 2.0)
const BLINK_SPREAD: float = tan(deg_to_rad(87.0) / 2.0) / tan(deg_to_rad(75.0) / 2.0)
## スピードの間と、ワイヤーに引かれている間
const FAST_SPREAD: float = 1.07
## ショットガンの反動の強さ(通常の射撃が 1)、発射の光の筋の長さ、着弾の印の大きさ(m)
const SHOTGUN_KICK: float = 3.2
const SHOTGUN_FLASH: float = 0.36
const PELLET_MARK: float = 0.07
const MARK_COLOR: int = 0xff4d2e
## 影の塗りの濃さ。輪郭は透けさせない
const GHOST_FILL: float = 0.3
## 倒した相手が爆ぜる高さ(足元から m)
const BURST_HEIGHT: float = 1.0
## 倒した瞬間の揺れの速さと、収まる速さ。0.2秒ほどで止まる
const ROLL_PACE: float = 48.0
const ROLL_FADE: float = 16.0


class Tracer extends RefCounted:
	var node: MeshInstance3D
	var material: StandardMaterial3D
	var left: float
	var total: float


## 設定した横の視野の角度(度)
var fov: float = Settings.DEFAULT_FOV
var _environment: Environment = Environment.new()
var _sun: DirectionalLight3D = DirectionalLight3D.new()
## 作ってあるマップの立体。番号ごとで、見せるのはいまのマップだけ
var _maps: Dictionary[int, Node3D] = {}
var _shown_map: int = 0
var _camera: Camera3D = Camera3D.new()
var _gun: Node3D = Node3D.new()
var _flash: MeshInstance3D
## ショットガンの発射の光。放射状の筋
var _blast: Node3D = Node3D.new()
var _held_gun: Node3D = null
var _held_skin: int = -1
var _held_tint: int = 0
var _avatars: Dictionary[int, Avatar] = {}
var _tracers: Array[Tracer] = []
## 倒されて、その場に残っている体
var _corpses: CorpseFigures = CorpseFigures.new()
## まだ描いていない、ほかの人の射撃。体を動かした後に描く
var _shots: Array[GameEvent] = []
var _marks: Array[GameEvent.Mark] = []
var _ghosts: Node3D = Node3D.new()
var _ghost_fill: StandardMaterial3D = Ghost.material(MARK_COLOR)
var _ghost_edge: StandardMaterial3D = Ghost.material(MARK_COLOR)
## 使っている間のスキルの見た目
var _skills: SkillEffects = SkillEffects.new()
var _shown_at: int = 0
## 自分の分身の影。分身の番号ごと
var _own_clones: Dictionary[int, CloneGhost] = {}
## 描き方の違う素材の見本。同じ描き方の素材が1つもなくなると、描くためのプログラムが捨てられ、次に使うときに作り直して画面が止まるので、持ち続ける
var _samples: Array[Material] = _make_samples()
var _skin_textures: Array[Texture2D] = []
var _kick: float = 0.0
var _bursts: Array[KillBurst] = []
var _stains: Array[BloodStain] = []
## 倒した瞬間の画面の傾き(ラジアン)と、そこからの秒
var _roll: float = 0.0
var _rolled_for: float = 0.0
## 体を進めた前と後の目の位置。体は1秒に60回しか進まないので、描くときはこの間をなめらかにつなぐ
var _eye_from: Vector3 = Vector3.ZERO
var _eye_to: Vector3 = Vector3.ZERO
var _eye_body: PlayerBody = null
var _eye_warp: int = 0


## 覗いている間も、画面上で同じだけ視点が動いて見えるようにする倍率。
static func scope_sensitivity() -> float:
	return SCOPE_SPREAD


func _spread_fov(spread: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(fov) / 2.0) * spread))


func _ready() -> void:
	_build_light()
	show_map()
	_camera.keep_aspect = Camera3D.KEEP_WIDTH # 画面の縦横比が変わっても、横の角度を保つ
	_camera.fov = fov
	_camera.near = 0.05
	_camera.far = 200.0
	add_child(_camera)
	_build_gun()
	add_child(_ghosts)
	add_child(_corpses)
	add_child(_skills)


func _build_light() -> void:
	_environment.background_mode = Environment.BG_COLOR
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.fog_enabled = true
	_environment.fog_mode = Environment.FOG_MODE_DEPTH
	_environment.fog_density = 1.0
	_environment.fog_sky_affect = 0.0
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = _environment
	add_child(world)
	add_child(_sun)


## いまのマップ(Arena)を描き直す。マップが変わったら呼ぶ。前のマップでの弾の線とサーチの影は消す。
func show_map() -> void:
	clear()
	if _shown_map == Arena.number:
		return
	_shown_map = Arena.number
	var look: MapLook = MapLook.of(Arena.number)
	_environment.background_color = Shapes.color(look.sky)
	_environment.ambient_light_color = Shapes.color(look.ambient)
	_environment.ambient_light_energy = look.ambient_energy
	_environment.fog_light_color = Shapes.color(look.sky)
	_environment.fog_depth_begin = look.fog_begin
	_environment.fog_depth_end = look.fog_end
	_sun.light_color = Shapes.color(look.sun)
	_sun.light_energy = look.sun_energy
	_sun.look_at_from_position(look.sun_at, Vector3.ZERO)
	_build_map(Arena.number)
	for number: int in _maps:
		_maps[number].visible = number == Arena.number


## どのマップにもすぐ切り替えられるよう、形と立体をすべて作っておく。
func prepare_maps() -> void:
	var playing: int = Arena.number
	for i: int in Arena.COUNT:
		Arena.use(Arena.FIRST + i)
		_build_map(Arena.number)
	Arena.use(playing)


## 試合の途中で初めて出る見た目(復活後の無敵・弾の線・影・敵の輪郭の線)を、先に一度だけ、見えない大きさで描いておく。
## 描くためのプログラムは最初に描いたときに作られ、ブラウザーでは1秒ほど止まるため。描き終わってから返る。更新の途中で呼ぶ。
func warm_up() -> void:
	_skin_textures = SkinArt.all_textures()
	GunArt.load_all()
	var nodes: Array[MeshInstance3D] = []
	for material: Material in _samples:
		nodes.append(Shapes.box(Vector3.ONE * 1e-4, material, Vector3(0.0, 0.0, -1.0)))
		_camera.add_child(nodes[-1])
	await get_tree().process_frame # 次の更新が始まるまでに、いまの画面が描き終わる
	for node: MeshInstance3D in nodes:
		node.queue_free()


static func _make_samples() -> Array[Material]:
	var guarded: StandardMaterial3D = Shapes.lit(Shapes.GUARD_COLOR)
	Avatar.glow(guarded, true, 1.0)
	var made: Array[Material] = [guarded]
	for painted: Callable in [SkinArt.material.bind(Skins.PLAIN + 1, SkinArt.Part.HEAD), GunArt.material]:
		for glowing: bool in [false, true]:
			var material: StandardMaterial3D = painted.call()
			if glowing:
				Avatar.glow(material, true, 1.0)
			made.append(material)
	for material: Material in [_tracer_material(false), Ghost.material(MARK_COLOR), Outline.material(), BloodStain.sample(), CorpseGore.sample()] + KillBurst.samples():
		made.append(material)
	return made


static func _tracer_material(heavy: bool) -> StandardMaterial3D:
	return Shapes.flat(0x7ae8ff if heavy else 0xfff1a8, 0.99)


## いまのマップ(number)の立体を、まだなければ作る。
## 箱は色ごとに1つにまとめ、描く回数を減らす。
func _build_map(number: int) -> void:
	if _maps.has(number):
		return
	var look: MapLook = MapLook.of(number)
	var map: Node3D = Node3D.new()
	map.visible = false
	add_child(map)
	_maps[number] = map
	var tools: Dictionary[int, SurfaceTool] = {}
	var edges: PackedVector3Array = PackedVector3Array()
	for b: MapBox in Arena.boxes:
		var low: Vector3 = Vector3(b.x0, b.y0, b.z0)
		var high: Vector3 = Vector3(b.x1, b.y1, b.z1)
		if not tools.has(b.color):
			tools[b.color] = SurfaceTool.new()
			tools[b.color].begin(Mesh.PRIMITIVE_TRIANGLES)
		var mesh: BoxMesh = BoxMesh.new()
		mesh.size = high - low
		tools[b.color].append_from(mesh, 0, Transform3D(Basis.IDENTITY, (low + high) / 2.0))
		edges.append_array(Shapes.box_edges(low, high))
	for color: int in tools:
		var node: MeshInstance3D = MeshInstance3D.new()
		node.mesh = tools[color].commit()
		node.material_override = Shapes.lit(color)
		map.add_child(node)
	map.add_child(Shapes.lines(edges, Shapes.flat(look.edge)))
	var floor_mesh: PlaneMesh = PlaneMesh.new()
	floor_mesh.size = Vector2.ONE * Arena.HALF * 2.0
	var floor_node: MeshInstance3D = MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	floor_node.material_override = Shapes.lit(look.ground)
	map.add_child(floor_node)
	var grid: PackedVector3Array = PackedVector3Array()
	for i: int in range(-int(Arena.HALF), int(Arena.HALF) + 1, 2):
		grid.append_array(PackedVector3Array([Vector3(i, 0.005, -Arena.HALF), Vector3(i, 0.005, Arena.HALF),
			Vector3(-Arena.HALF, 0.005, i), Vector3(Arena.HALF, 0.005, i)]))
	map.add_child(Shapes.lines(grid, Shapes.flat(look.grid)))


func _build_gun() -> void:
	_hold(Skins.PLAIN, 0)
	_flash = Shapes.box(Vector3(0.12, 0.12, 0.05), Shapes.flat(0xffe27a), Vector3(0.0, 0.02, -0.46))
	_flash.visible = false
	_gun.add_child(_flash)
	_blast.position = _flash.position
	_blast.visible = false
	for i: int in 4:
		var ray: MeshInstance3D = Shapes.box(Vector3(SHOTGUN_FLASH * (1.0 if i % 2 == 0 else 0.6), 0.035, 0.035), Shapes.flat(0xffe27a), Vector3.ZERO)
		ray.rotation.z = PI / 4.0 * i
		_blast.add_child(ray)
	_gun.add_child(_blast)
	_gun.scale = Vector3.ONE * 0.6
	_camera.add_child(_gun)


## 自分の銃を、スキンに合うものに持ち替える。発射の光の位置は変えない。
func _hold(skin: int, tint: int) -> void:
	if skin == _held_skin and tint == _held_tint:
		return
	_held_skin = skin
	_held_tint = tint
	if _held_gun != null:
		_held_gun.free()
	_held_gun = GunArt.held(skin, tint)
	_gun.add_child(_held_gun)


## fallen は、自分が倒れているか。now は、players の位置を読んだ時刻(秒)。省くと、体の動きをつながない。
## wanted は、懸賞金がかかっている人の番号。players の得点は少し古いので、ここでは求めない。
func show_players(players: Array[Snapshot.PlayerView], my_id: int, fallen: bool = false, now: float = -1.0, wanted: int = 0) -> void:
	var drawn_at: int = Time.get_ticks_usec()
	_skills.show_others(players, my_id, (drawn_at - _shown_at) / 1e6)
	_shown_at = drawn_at
	var gone: Array[int] = _avatars.keys()
	for p: Snapshot.PlayerView in players:
		if p.id == my_id:
			_hold(p.skin, p.tint)
			continue
		gone.erase(p.id)
		if _avatars.has(p.id) and (_avatars[p.id].look.skin != p.skin or _avatars[p.id].look.tint != p.tint): # 途中でボットが増えて、色違いになった
			_avatars[p.id].queue_free()
			_avatars.erase(p.id)
		if not _avatars.has(p.id):
			_avatars[p.id] = Avatar.new(p, p.owner != my_id)
			add_child(_avatars[p.id])
		_avatars[p.id].show_state(p, now, p.id == wanted)
		var nearest: Vector3 = Vector3(p.x, clampf(_camera.position.y, p.y, p.y + Body.top_of(p.crouch)), p.z)
		if fallen and p.owner == my_id and nearest.distance_to(_camera.position) < Clone.HIDE_WITHIN:
			_avatars[p.id].visible = false
		if p.owner == my_id:
			_show_own_clone(p, _avatars[p.id].visible)
	for id: int in gone:
		_avatars[id].queue_free()
		_avatars.erase(id)
		if _own_clones.has(id):
			_own_clones[id].queue_free()
			_own_clones.erase(id)


## 自分の分身は、サーチと同じ作りの影をいつも重ね、残り体力を色で見せる。壁越しにも見える。出すのは持ち主の画面だけ。
func _show_own_clone(p: Snapshot.PlayerView, shown: bool) -> void:
	if not _own_clones.has(p.id):
		_own_clones[p.id] = CloneGhost.new()
		add_child(_own_clones[p.id])
	_own_clones[p.id].visible = shown
	_own_clones[p.id].show_hp(p.hp)
	_own_clones[p.id].place(Vector3(p.x, p.y, p.z), p.crouch)


func show_corpses(corpses: Array[Snapshot.CorpseView], fallen: bool) -> void:
	_corpses.show_all(corpses, _camera.position, fallen)


## 体が吸収された。吸った人へ吸い込ませる。
func absorb(e: GameEvent) -> void:
	_corpses.absorb(e)


## 番号の人の体の真ん中。自分は映っていないので、視点の少し下。だれも映っていなければ null。
func _middle_of(id: int, my_id: int) -> Variant:
	if id == my_id:
		return _camera.position + Vector3.DOWN * 0.5
	return _avatars[id].position + Vector3.UP * BURST_HEIGHT if _avatars.has(id) else null


## サーチで見つけた位置の影。
## opacity は 1 = はっきり 〜 0 = 消える。
func show_marks(marks: Array[GameEvent.Mark], opacity: float) -> void:
	_ghost_fill.albedo_color.a = GHOST_FILL * opacity
	_ghost_edge.albedo_color.a = opacity
	if marks == _marks:
		return
	_marks = marks
	for ghost: Node in _ghosts.get_children():
		ghost.queue_free()
	for m: GameEvent.Mark in marks:
		var ghost: Ghost = Ghost.new(_ghost_fill, _ghost_edge)
		ghost.place(Vector3(m.x, m.y, m.z), m.crouch)
		_ghosts.add_child(ghost)


func kick(heavy: bool) -> void:
	_kick = 2.5 if heavy else 1.0


## ショットガンを撃った反動。
func kick_shotgun() -> void:
	_kick = SHOTGUN_KICK


## 1回の射撃の弾道の線。撃った位置(from)は目なので、そのまま描くと自分の弾は照準に重なって見えず、ほかの人の弾は顔から出て見える。どちらも、持っている銃の銃口から描く。
## ほかの人の体はこの後の描画で動くので、線と光がずれないよう、体を動かした後の show_shots まで待つ。
func add_tracer(shot: GameEvent, own: bool) -> void:
	if own:
		_draw_tracer(shot, _flash.global_position)
	else:
		_shots.append(shot)


## 待たせていたほかの人の射撃を、いまの体の銃口から描く。show_players と、線の時間を進めた後に呼ぶ。描画の間隔が長くても、線と光が一度は映る。
func show_shots() -> void:
	for shot: GameEvent in _shots:
		_draw_tracer(shot, _muzzle_of(shot))
	_shots.clear()


## 弾の数だけ、start から線を引く。着弾点は判定したまま。
func _draw_tracer(shot: GameEvent, start: Vector3) -> void:
	var tracer: Tracer = Tracer.new()
	tracer.material = _tracer_material(shot.scoped)
	var points: PackedVector3Array = PackedVector3Array([start, Vector3(shot.to[0], shot.to[1], shot.to[2])])
	for at: PackedFloat64Array in shot.more:
		points.append_array(PackedVector3Array([start, Vector3(at[0], at[1], at[2])]))
	if shot.shotgun: # どこに散ったか分かるように、着弾点に小さな印を付ける
		for i: int in range(1, points.size(), 2):
			var at: Vector3 = points[i]
			for way: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				points.append_array(PackedVector3Array([at - way * PELLET_MARK, at + way * PELLET_MARK]))
	tracer.node = Shapes.lines(points, tracer.material)
	tracer.total = 0.4 if shot.scoped else 0.25 if shot.shotgun else 0.1
	tracer.left = tracer.total
	add_child(tracer.node)
	_tracers.append(tracer)


## ほかの人の銃口を光らせて、その位置を返す。歩きや構えで動いた、いま映っている銃から読む。体が映っていなければ、撃った目の位置。
func _muzzle_of(shot: GameEvent) -> Vector3:
	if not _avatars.has(shot.by) or not _avatars[shot.by].visible:
		return Vector3(shot.from[0], shot.from[1], shot.from[2])
	_avatars[shot.by].flash(shot.bullets > 1)
	return _avatars[shot.by].muzzle()


func clear() -> void:
	show_players([], 0)
	show_marks([], 0.0)
	_corpses.clear()
	_skills.clear()
	for t: Tracer in _tracers:
		t.node.queue_free()
	_tracers.clear()
	_shots.clear()
	for node: Node3D in _bursts + _stains:
		node.queue_free()
	_bursts.clear()
	_stains.clear()
	_roll = 0.0


## 自分が倒した相手の所で、爆発と血しぶきを起こし、まわりに血の跡を付ける。相手がもう映っていなければ何もしない。
func burst(target: int, style: KillStyle) -> void:
	if not _avatars.has(target):
		return
	var at: Vector3 = _avatars[target].position + Vector3.UP * BURST_HEIGHT
	_bursts.append(KillBurst.new(style))
	_bursts[-1].position = at
	_stains.append(BloodStain.new(at, style))
	add_child(_bursts[-1])
	add_child(_stains[-1])
	var total: int = 0
	for i: int in range(_stains.size() - 1, -1, -1): # 新しいほうから数え、多すぎる分の古い跡を消す
		total += _stains[i].count
		if total > BloodStain.MOST:
			_stains[i].queue_free()
			_stains.remove_at(i)
	_roll = style.roll * (1.0 if randf() < 0.5 else -1.0)
	_rolled_for = 0.0
	_camera.fov *= 1.0 - style.zoom # 元の視野へは _place_camera が戻す


func _advance_bursts(dt: float) -> void:
	for i: int in range(_bursts.size() - 1, -1, -1):
		if not _bursts[i].advance(dt):
			_bursts[i].queue_free()
			_bursts.remove_at(i)
	for i: int in range(_stains.size() - 1, -1, -1):
		if not _stains[i].advance(dt):
			_stains[i].queue_free()
			_stains.remove_at(i)
	# 画面の中心を軸に傾けるので、照準の指す所は動かない
	_rolled_for += dt
	_camera.rotation.z = _roll * cos(_rolled_for * ROLL_PACE) * exp(-_rolled_for * ROLL_FADE)


## タイトル画面の背景。マップのまわりをゆっくり回る。
func show_title(time: float, dt: float) -> void:
	_place_camera(Vector3(sin(time * 0.1) * 34.0, 17.0, cos(time * 0.1) * 34.0), time * 0.1, -0.45, fov, dt)
	_gun.visible = false


## 体を1回進めるたびに呼ぶ。復活と入れ替えで別の場所に移ったときは、間をつながない。
func follow(play: Play) -> void:
	var eye: float = play.body.eye_height() if play.alive else play.body.y + 0.4
	_eye_from = _eye_to
	_eye_to = Vector3(play.body.x, eye, play.body.z)
	if _is_moved(play):
		_eye_body = play.body
		_eye_warp = play.body.warp
		_eye_from = _eye_to


func _is_moved(play: Play) -> bool:
	return play.body != _eye_body or play.body.warp != _eye_warp


func show_play(play: Play, dt: float) -> void:
	if _is_moved(play):
		follow(play)
	var scoped: bool = play.alive and play.controls.scoping
	var angle: float = _spread_fov(SCOPE_SPREAD) if scoped else _spread_fov(BLINK_SPREAD) if play.body.blink_left > 0.0 \
			else _spread_fov(FAST_SPREAD) if play.body.boost_left > 0.0 or play.body.grapple.pulling else fov
	var eye: Vector3 = _eye_from.lerp(_eye_to, Engine.get_physics_interpolation_fraction())
	_place_camera(eye, play.yaw, play.pitch, angle, dt)
	_advance_bursts(dt)
	_corpses.advance(dt, _middle_of.bind(play.session.my_id))
	_skills.show_own(play, eye - Vector3.UP * (play.body.eye_height() - play.body.y), _camera.global_transform * Vector3(-0.24, -0.2, -0.5), dt)
	_kick = maxf(0.0, _kick - dt * 9.0)
	var reloading: bool = play.weapon.reloading and _kick < 1.0 # ショットガンは撃つとすぐリロードに入るので、反動と光を見せてから銃を下げる
	_gun.visible = play.alive and not scoped
	_gun.position = Vector3(0.22, -0.32 if reloading else -0.2, -0.45 + _kick * 0.06)
	_gun.rotation.x = -0.7 if reloading else _kick * 0.12
	_blast.visible = _kick > 2.5 # 通常の射撃より強い反動は、スコープの一発(2.5)のほかはショットガンだけ。約0.08秒出る
	_flash.visible = _kick > 0.6 and _kick <= 2.5
	for i: int in range(_tracers.size() - 1, -1, -1):
		var t: Tracer = _tracers[i]
		t.left -= dt
		t.material.albedo_color.a = maxf(0.0, t.left / t.total)
		if t.left <= 0.0:
			t.node.queue_free()
			_tracers.remove_at(i)
	show_shots()


func _place_camera(at: Vector3, yaw: float, pitch: float, angle: float, dt: float) -> void:
	_camera.position = at
	_camera.rotation = Vector3(pitch, yaw, 0.0)
	_camera.fov = lerpf(_camera.fov, angle, 1.0 - exp(-dt * 25.0))


## 画面の端までの広さ。奥行き 1 に対する、中心からの横と縦。
func sight(window: Vector2) -> Vector2:
	var wide: float = tan(deg_to_rad(_camera.fov) / 2.0)
	return Vector2(wide, wide * window.y / maxf(1.0, window.x))


## 視線からの角度(ラジアン)が、幅 width の画面の中心からどれだけ離れるか。
func angle_to_pixels(angle: float, width: float) -> float:
	return tan(angle) / tan(deg_to_rad(_camera.fov) / 2.0) * width / 2.0

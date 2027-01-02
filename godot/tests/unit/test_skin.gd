extends GutTest
## スキン。色違いは test_skin_tint.gd。10個あり、変わるのは体の絵と銃の形だけ。保存でき、オンラインでは全員に同じものが見え、分身は持ち主と同じになる。

const DT: float = 1.0 / 60.0
const ME: int = 1
## 敵の線の色。本人の赤、分身のオレンジ。どちらも、絵に埋もれてはいけない
const LINES: Array[int] = [Outline.COLOR, Outline.CLONE_COLOR]

## 北の端まで見通せる所(x)
const LANE: float = 28.0

var _settings_before: Settings


func before_each() -> void:
	_settings_before = Settings.read()
	Settings.new().save()


func after_each() -> void:
	_settings_before.save()
	Arena.use(Arena.FIRST)


func _all() -> Array:
	return range(Skins.KEYS.size())


func _painted() -> Array:
	return _all().slice(1)


func _view(id: int, skin: int, owner: int = 0) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.skin = skin
	p.owner = owner
	p.color = GameWorld.COLORS[0]
	p.alive = true
	return p


func _avatar(skin: int) -> Avatar:
	return autofree(Avatar.new(_view(2, skin), true))


func test_いつもの姿のほかに_10個ある() -> void:
	assert_eq(_painted().size(), 10)
	var names: Dictionary[String, bool] = {}
	var pictures: Dictionary[PackedByteArray, bool] = {}
	for skin: int in _all():
		names[SkinArt.name_of(skin)] = true
		if skin != Skins.PLAIN:
			pictures[SkinArt.texture(skin).get_image().get_data()] = true
	assert_eq([names.size(), pictures.size()], [11, 10], "名前も絵も、どれも違う")


## 銃とその光を除く体の箱と、赤い線の形。
func _body(avatar: Avatar) -> Array:
	var shapes: Array = []
	for part: MeshInstance3D in avatar.find_children("*", "MeshInstance3D", true, false):
		if part != avatar._gun and not avatar._gun.is_ancestor_of(part):
			var at: Transform3D = part.transform
			var node: Node = part.get_parent()
			while node != avatar:
				at = (node as Node3D).transform * at
				node = node.get_parent()
			shapes.append([at, part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]])
	return shapes


func test_どのスキンでも_体の形と線は同じ() -> void:
	for pose: Array in [[0.0, false], [1.0, false], [1.0, true]]:
		var usual: Array = []
		for skin: int in _all():
			var avatar: Avatar = _avatar(skin)
			var p: Snapshot.PlayerView = _view(2, skin)
			p.crouch = pose[0]
			p.sliding = pose[1]
			avatar.show_state(p)
			if skin == Skins.PLAIN:
				usual = _body(avatar)
				assert_eq(usual.size(), 5 + 2 + 4, "箱5つと、リロードの左手と弾倉と、線4つ")
			assert_eq(_body(avatar), usual, SkinArt.name_of(skin))


## 絵は、BoxMesh の面の並びに合わせて描いてある。並びが変わると、顔が後ろに付く。
func test_顔の絵は_前の面に貼られる() -> void:
	var arrays: Array = (autofree(Shapes.box(Avatar.HEAD, null, Vector3.ZERO)) as MeshInstance3D).mesh.surface_get_arrays(0)
	var face: Rect2 = Rect2()
	for i: int in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		if (arrays[Mesh.ARRAY_NORMAL][i] as Vector3).z < -0.9:
			var uv: Vector2 = arrays[Mesh.ARRAY_TEX_UV][i] * Vector2(1.0, 1.0 / SkinArt.PARTS)
			face = Rect2(uv, Vector2.ZERO) if face == Rect2() else face.expand(uv)
	assert_true(face.is_equal_approx(SkinArt.FACE), str(face))


## 線は体の輪郭のすぐ内側に出るので、面の縁の色が線に近いと見えにくい。
func test_面の縁の色は_敵の線の色と離れている() -> void:
	for skin: int in _painted():
		var picture: Image = SkinArt.texture(skin).get_image()
		for rgb: int in LINES:
			var line: Color = Shapes.color(rgb)
			var close: int = 0
			var total: int = 0
			for y: int in picture.get_height():
				for x: int in picture.get_width():
					if mini(x % 96, 95 - x % 96) < 5 or mini(y % 96, 95 - y % 96) < 5:
						var c: Color = picture.get_pixel(x, y)
						total += 1
						close += int(Vector3(c.r - line.r, c.g - line.g, c.b - line.b).length() < 0.4)
			assert_lt(close / float(total), 0.02, "%s と %06x" % [SkinArt.name_of(skin), rgb])


# ---- 銃 ----

func test_銃の形はスキンごとに違い_決まった範囲に収まり_銃口の位置は同じ() -> void:
	var sizes: Dictionary[AABB, bool] = {}
	for skin: int in _painted():
		var box: AABB = GunArt.mesh(skin).get_aabb()
		sizes[box] = true
		assert_true(GunArt.BOUNDS.encloses(box), "%s %s" % [SkinArt.name_of(skin), box])
		assert_almost_eq(box.position.z, GunArt.MUZZLE.z, 0.012, SkinArt.name_of(skin))
	assert_eq(sizes.size(), 10)


func test_自分の銃も_スキンに合わせて替わり_弾の線が出る所は変わらない() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	var from: Vector3 = arena._flash.position
	var parts: int = arena._gun.get_child_count() # 銃と、発射の光
	for skin: int in _all():
		arena.show_players([_view(ME, skin)], ME)
		assert_eq(arena._held_skin, skin)
		if skin != Skins.PLAIN:
			assert_same((arena._held_gun as MeshInstance3D).mesh, GunArt.mesh(skin))
			assert_same(_avatar(skin)._gun.mesh, GunArt.mesh(skin), "ほかの人から見ても同じ形")
		assert_eq(arena._flash.position, from)
		assert_eq(arena._gun.get_child_count(), parts, "前の銃は残らない")


## 同じ操作をして、撃てた時刻・弾の向き・命中・ダメージ・弾の数・リロードの残りを並べる。
func _shoot_out(skin: int, far: float) -> Array:
	var world: GameWorld = GameWorld.new(SeededRandom.new(7))
	var shooter: Fighter = world.add("撃つ人")
	var target: Fighter = world.add("的")
	world.wear(shooter.id, skin)
	var log: Array = []
	for frame: int in 400:
		for row: Array in [[shooter, 0.0], [target, -far]]:
			(row[0] as Fighter).x = LANE
			(row[0] as Fighter).z = 29.0 + row[1]
		target.hp = Rules.MAX_HP
		target.guard_until = 0.0
		world.update(DT)
		if frame % 20 < 8: # 2発ずつ続けて撃ち、4組目は残りをまとめて撃つ
			world.fire(shooter, 0.0, -0.01, world.time, frame / 20 == 3)
		log.append([shooter.weapon.ammo, shooter.weapon.reload_left, shooter.weapon.heat])
		if shooter.weapon.ammo == 0:
			shooter.weapon.start_reload()
		for event: GameEvent in world.take_events():
			log.append(Wire.from_event(event))
	return log


func test_スキンが変わっても_銃の性能は同じ() -> void:
	for far: float in [4.0, 20.0, 45.0]:
		var usual: Array = _shoot_out(Skins.PLAIN, far)
		var hits: Array = usual.filter(func(e: Variant) -> bool: return e is Dictionary and e.type == "hit")
		assert_gt(hits.size(), 2, "%d m で当たっている" % far)
		assert_true(usual.any(func(e: Variant) -> bool: return e is Dictionary and e.type == "shot" and e.scoped), "全弾の一発も撃っている")
		for skin: int in _painted():
			assert_true(_shoot_out(skin, far) == usual, "%s %d m" % [SkinArt.name_of(skin), far])


# ---- 分身とボット ----

func test_分身は_持ち主と同じスキンと銃になる() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var me: Fighter = world.add("自分")
	var bot: Fighter = world.add("ボット1", true)
	world.wear(me.id, 7)
	for fallen: Fighter in [me, bot]:
		world._damage(bot if fallen == me else me, fallen, false, Rules.MAX_HP)
		world.update(DT)
		var clones: Array[Fighter] = world.clones_of(fallen.id)
		assert_gt(clones.size(), 0)
		for clone: Fighter in clones:
			assert_eq(clone.skin, fallen.skin)
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	arena.show_players([_view(2, 7), _view(3, 7, 2)], ME)
	for i: int in arena._avatars[2]._materials.size():
		assert_same(arena._avatars[3]._materials[i].albedo_texture, arena._avatars[2]._materials[i].albedo_texture)
	assert_same(arena._avatars[3]._gun.mesh, arena._avatars[2]._gun.mesh)


func test_ボットは_いつもの姿のもとの色だけ() -> void:
	for skin: int in _all():
		var session: SoloSession = SoloSession.new("自分", 3, SeededRandom.new(1))
		session.wear(skin)
		for p: Fighter in session._world.players.values():
			if p.bot:
				assert_eq([p.skin, p.tint], [Skins.PLAIN, 0])
		var me: Fighter = session._world.players[session.my_id]
		assert_eq([me.skin, me.tint], [skin, int(skin == Skins.PLAIN)], "いつもの姿を選んだ人は、ボットと見分けられるように色違い")


# ---- 保存 ----

func test_保存して_次に開いたときも残る() -> void:
	for skin: int in _all():
		var settings: Settings = Settings.read()
		settings.skin = skin
		settings.save()
		assert_eq(Settings.read().skin, skin)
	var file: ConfigFile = ConfigFile.new()
	for bad: Variant in ["dragon", "", 3, null]:
		file.set_value("player", "skin", bad)
		file.set_value("player", "name", "名前")
		file.save(Settings.path)
		assert_eq([Settings.read().skin, Settings.read().player_name], [Skins.PLAIN, "名前"], "読めなければ、いつもの姿: %s" % bad)


func test_ホーム画面から選ぶと_保存され_試合で着ている() -> void:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	assert_eq(main.menu._skin.text, "いつもの姿")
	main.menu._skin.pressed.emit()
	assert_true(main.skins.visible)
	assert_eq(main.skins._cards.size(), 11)
	main.skins._cards[3].pressed.emit()
	assert_eq(main.skins._model._gun.mesh, GunArt.mesh(3), "見本も替わる")
	assert_eq([main.menu._skin.text, Settings.read().skin], ["サメ", 3])
	main.skins.close()
	main.set_process(false)
	main.set_physics_process(false)
	main.start()
	await wait_process_frames(5)
	for i: int in 10:
		main._physics_process(DT)
	main._process(DT)
	assert_eq(main.play.buffer.latest().find(main.play.session.my_id).skin, 3)
	assert_eq(main.arena._held_skin, 3)


func test_小さい窓でも_選ぶ画面が収まり_全部のスキンに届く() -> void:
	var window: SubViewport = add_child_autofree(SubViewport.new())
	var picker: SkinPicker = SkinPicker.new()
	window.add_child(picker)
	for size: Vector2i in [Vector2i(480, 400), Vector2i(800, 280), Vector2i(1280, 720)]:
		window.size = size
		picker.open(Skins.PLAIN)
		await wait_process_frames(4)
		var frame: Rect2 = Rect2(Vector2.ZERO, size)
		assert_true(frame.encloses(picker._panel.get_global_rect()), "%s の窓 %s" % [size, picker._panel.get_global_rect()])
		var scroll: ScrollContainer = picker._grid.get_parent()
		var last: Button = picker._cards[10]
		scroll.ensure_control_visible(last)
		await wait_process_frames(2)
		assert_true(scroll.get_global_rect().grow(1.0).encloses(last.get_global_rect()), "%s の窓で最後のスキン" % size)


# ---- オンライン ----

func test_オンラインで_全員に同じスキンが見える() -> void:
	var rooms: Dictionary = {}
	var networks: Array[FakeNetwork] = []
	var plays: Array[Play] = []
	for skin: int in [2, 9, 9]: # 同じスキンの人がいてもよい
		var network: FakeNetwork = FakeNetwork.new(rooms)
		networks.append(network)
		var session: Session = HostSession.new("親", 2, network, SeededRandom.new(1)) if plays.is_empty() else GuestSession.new("参加者", FakeNetwork.CODE, network)
		session.wear(skin)
		session.open()
		if plays.is_empty():
			session.wait(DT)
		plays.append(Play.new(session))
	for frame: int in 30:
		for play: Play in plays:
			if play.session.my_id != 0:
				play.tick(DT, frame * DT)
			else:
				play.session.wait(DT)
	var truth: Dictionary[int, int] = {}
	var tints: Dictionary[int, int] = {}
	for p: Fighter in (plays[0].session as SoloSession)._world.players.values():
		truth[p.id] = p.skin
		tints[p.id] = p.tint
	assert_eq(plays.map(func(play: Play) -> int: return truth[play.session.my_id]), [2, 9, 9])
	assert_eq(plays.map(func(play: Play) -> int: return tints[play.session.my_id]), [0, 0, 1], "後から入った人が色違い")
	for play: Play in plays:
		var shown: Dictionary[int, int] = {}
		for p: Snapshot.PlayerView in play.buffer.latest().players:
			shown[p.id] = p.skin
			assert_eq(p.tint, tints[p.id])
		assert_eq(shown, truth)
		for p: Snapshot.PlayerView in play.buffer.sample(0.4):
			assert_eq([p.skin, p.tint], [truth[p.id], tints[p.id]], "間を補った写しでも同じ")
	for network: FakeNetwork in networks:
		network._links.clear() # 互いに持ち合っているので、放すと消える
	rooms.clear()


func test_おかしなスキンの知らせ() -> void:
	var hello: Dictionary = Wire.hello("名前", 4)
	assert_eq(Wire.parse_guest(hello).skin, 4)
	assert_false(Wire.hello("名前").has("skin"))
	for bad: Variant in [0, -1, 11, 1.5, "4", null, NAN]:
		assert_eq(Wire.parse_guest(hello.merged({"skin": bad}, true)).skin, Skins.PLAIN, "入れるが、いつもの姿: %s" % bad)
		var snapshot: Snapshot = Snapshot.new()
		snapshot.players = [_view(1, 4)]
		snapshot.players[0].name = "名前"
		snapshot.players[0].life = 1
		var raw: Dictionary = Wire.from_snapshot(snapshot)
		raw.round.number = 1
		assert_eq(Wire.to_snapshot(raw).players[0].skin, 4)
		raw.players[0].skin = bad
		assert_null(Wire.to_snapshot(raw), "壊れた試合のようすは読まない: %s" % bad)

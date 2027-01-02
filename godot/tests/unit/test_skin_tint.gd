extends GutTest
## 同じスキンの人の色違い。入った順で決まり、全員の画面で同じになり、分身と残った体も持ち主と同じ色になる。

const DT: float = 1.0 / 60.0
const CAT: int = 1


func _view(id: int, skin: int, tint: int, owner: int = 0) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.name = "人%d" % id
	p.skin = skin
	p.tint = tint
	p.owner = owner
	p.color = GameWorld.COLORS[id]
	p.alive = true
	p.life = 1
	return p


func _tints(people: Array[Fighter]) -> Array:
	return people.map(func(p: Fighter) -> int: return p.tint)


func test_同じスキンなら_後から着た人が_それぞれ違う色になる() -> void:
	for skin: int in Skins.KEYS.size():
		var world: GameWorld = GameWorld.new(SeededRandom.new(1))
		var people: Array[Fighter] = []
		for i: int in Rules.MAX_HUMANS:
			people.append(world.add("人%d" % i))
			world.wear(people[i].id, skin)
		assert_eq(_tints(people), range(Rules.MAX_HUMANS), "ボットがいなければ、先に着た人はもとの色")
		world.set_bot_count(3)
		for p: Fighter in world.players.values():
			assert_true(not p.bot or (p.skin == Skins.PLAIN and p.tint == 0))
		var first: int = int(skin == Skins.PLAIN) # もとの色は、ボットのもの
		var now: Array = range(Rules.MAX_HUMANS)
		now[0] = Rules.MAX_HUMANS * first
		assert_eq(_tints(people), now, "%s: もとの色の人だけが、ボットに譲る" % Skins.KEYS[skin])
		world.remove(people[1].id)
		assert_eq(people[2].tint, 2, "ほかの人が抜けても、色は変わらない")
		var late: Fighter = world.add("後の人")
		world.wear(late.id, skin)
		assert_eq(late.tint, 1, "空いた色を使う")
	var apart: GameWorld = GameWorld.new(SeededRandom.new(1))
	var two: Array[Fighter] = [apart.add("人1"), apart.add("人2")]
	apart.wear(two[0].id, 3)
	apart.wear(two[1].id, 4)
	assert_eq(_tints(two), [0, 0], "違うスキンなら、もとの色のまま")


func test_色違いどうしは_色相が離れている() -> void:
	for a: int in Skins.TINTS:
		for b: int in a:
			var apart: float = absf(SkinTint.turn_of(a) - SkinTint.turn_of(b))
			assert_gt(minf(apart, 1.0 - apart), 0.19, "%d と %d" % [a, b])


## 白黒のスキンは色相をずらすだけでは変わらないので、どのスキンでも、絵も顔も銃も違って見えることを確かめる。
func test_どのスキンでも_絵と顔と銃の色が違って見える() -> void:
	for skin: int in Skins.KEYS.size():
		for a: int in Skins.TINTS:
			for b: int in a:
				for kind: Callable in [_face_colors] if skin == Skins.PLAIN else [_picture_colors, _face_colors, _gun_colors]:
					assert_gt(_apart(kind.call(skin, a), kind.call(skin, b)), 0.1, "%s の %d と %d %s" % [SkinArt.name_of(skin), a, b, kind.get_method()])


## 同じ所の色の違いの平均。
func _apart(one: PackedColorArray, other: PackedColorArray) -> float:
	var sum: float = 0.0
	for i: int in one.size():
		sum += Vector3(one[i].r - other[i].r, one[i].g - other[i].g, one[i].b - other[i].b).length()
	return sum / one.size()


func _dots(picture: Image, width: int, height: int) -> PackedColorArray:
	var small: Image = picture.duplicate()
	small.clear_mipmaps()
	small.resize(width, height, Image.INTERPOLATE_BILINEAR)
	var dots: PackedColorArray = PackedColorArray()
	for i: int in width * height:
		dots.append(small.get_pixel(i % width, floori(i / float(width))))
	return dots


func _picture_colors(skin: int, tint: int) -> PackedColorArray:
	return _dots(SkinArt.texture(skin, tint).get_image(), 12, 24)


func _face_colors(skin: int, tint: int) -> PackedColorArray:
	return _dots(SkinArt.icon(SkinLook.new(skin, tint), 13).get_image(), 13, 12)


func _gun_colors(skin: int, tint: int) -> PackedColorArray:
	return GunArt.mesh(skin, tint).surface_get_arrays(0)[Mesh.ARRAY_COLOR]


## もとの色の確かめ(test_skin.gd)と同じ決まりを、色違いでも守る。色ごとの数にしてから見るので、速い。
func test_色違いの面の縁の色も_敵の線の色と離れている() -> void:
	for skin: int in range(1, Skins.KEYS.size()):
		var picture: Image = SkinArt.texture(skin).get_image()
		var counts: Dictionary[Color, int] = {}
		var total: int = 0
		for y: int in picture.get_height():
			for x: int in picture.get_width():
				if mini(x % 96, 95 - x % 96) < 5 or mini(y % 96, 95 - y % 96) < 5:
					var c: Color = picture.get_pixel(x, y)
					counts[c] = counts.get(c, 0) + 1
					total += 1
		for tint: int in range(1, Skins.TINTS):
			for rgb: int in [Outline.COLOR, Outline.CLONE_COLOR]:
				var line: Color = Shapes.color(rgb)
				var close: int = 0
				for from: Color in counts:
					var c: Color = SkinTint.color(from, tint)
					if Vector3(c.r - line.r, c.g - line.g, c.b - line.b).length() < 0.4:
						close += counts[from]
				assert_lt(close / float(total), 0.02, "%s の色違い %d と %06x" % [SkinArt.name_of(skin), tint, rgb])


func test_体の形は変わらず_絵と銃だけが色違いになり_輪郭の線は同じ() -> void:
	for skin: int in [Skins.PLAIN, CAT]:
		var usual: Avatar = autofree(Avatar.new(_view(2, skin, 0), true))
		var other: Avatar = autofree(Avatar.new(_view(2, skin, 1), true))
		var changed: int = 0
		for i: int in usual._materials.size():
			var a: StandardMaterial3D = usual._materials[i]
			var b: StandardMaterial3D = other._materials[i]
			changed += int(a.albedo_texture != b.albedo_texture or a.albedo_color != b.albedo_color)
		assert_gt(changed, 3)
		assert_eq(usual._gun.mesh.get_aabb(), other._gun.mesh.get_aabb())
		for i: int in usual._lines.size():
			assert_same(usual._lines[i].material_override, other._lines[i].material_override, "敵の線の色は変えない")
			assert_eq(usual._lines[i].mesh.get_aabb(), other._lines[i].mesh.get_aabb())
		if skin == Skins.PLAIN:
			assert_eq(other._materials[0].albedo_color, usual._materials[0].albedo_color, "人ごとに違う胴の色は、ずらさない")


func test_分身と残った体と自分の銃も_同じ色違いになる() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var first: Fighter = world.add("先の人")
	var second: Fighter = world.add("後の人")
	world.wear(first.id, CAT)
	world.wear(second.id, CAT)
	world._damage(first, second, false, Rules.MAX_HP)
	world.update(DT)
	assert_gt(world.clones_of(second.id).size(), 0)
	for clone: Fighter in world.clones_of(second.id):
		assert_eq([clone.skin, clone.tint], [CAT, 1])
	var shown: Snapshot = Wire.to_snapshot(Wire.from_snapshot(world.snapshot()))
	assert_eq([shown.corpses[0].skin, shown.corpses[0].tint], [CAT, 1])
	var kill: GameEvent = world.take_events().filter(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.KILL)[0]
	assert_eq([kill.by_look.tint, kill.target_look.tint], [0, 1])
	var figure: CorpseFigure = autofree(CorpseFigure.new(shown.corpses[0]))
	assert_same(figure._materials[0].albedo_texture, SkinArt.texture(CAT, 1))
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	arena.show_players([_view(1, CAT, 1)], 1)
	assert_same((arena._held_gun as MeshInstance3D).mesh, GunArt.mesh(CAT, 1))
	for tint: int in [0, 2]:
		arena.show_players([_view(2, CAT, tint)], 1)
		assert_same(arena._avatars[2]._gun.mesh, GunArt.mesh(CAT, tint), "途中で変わっても、体を作り直す")


func test_血まみれで頭のない体も_持ち主と同じ色違いで_血はその上に重なる() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(1))
	var people: Array[Fighter] = [world.add("先の人"), world.add("後の人")]
	for p: Fighter in people:
		world.wear(p.id, CAT)
		world.corpses.leave(p, true)
	var shown: Snapshot = Wire.to_snapshot(JSON.parse_string(JSON.stringify(Wire.from_snapshot(world.snapshot()))))
	assert_eq(shown.corpses.map(func(c: Snapshot.CorpseView) -> Array: return [c.headless, c.skin, c.tint]), [[true, CAT, 0], [true, CAT, 1]])
	for c: Snapshot.CorpseView in shown.corpses:
		var torso: MeshInstance3D = (autofree(CorpseFigure.new(c)) as CorpseFigure)._body.get_child(0)._torso.get_child(0)
		assert_same(torso.material_override.albedo_texture, SkinArt.texture(CAT, c.tint))
		assert_not_null(torso.material_overlay, "血")


func test_知らせに載って_全員に同じ見た目が届く() -> void:
	for kind: GameEvent.Kind in [GameEvent.Kind.KILL, GameEvent.Kind.JOINED, GameEvent.Kind.LEFT]:
		var event: GameEvent = GameEvent.new(kind)
		event.by = 1
		event.target = 2
		event.by_look = SkinLook.new(CAT, 2)
		event.target_look = SkinLook.new()
		var raw: Dictionary = JSON.parse_string(JSON.stringify(Wire.from_event(event)))
		assert_false(raw.has("targetLook"), "いつもの姿のもとの色なら、送らない")
		var got: GameEvent = Wire.to_event(raw)
		assert_eq([got.by_look.skin, got.by_look.tint], [CAT, 2])
		if kind == GameEvent.Kind.KILL:
			assert_eq([got.target_look.skin, got.target_look.tint], [Skins.PLAIN, 0])
		for bad: Variant in [null, 1, [], [CAT], [Skins.KEYS.size(), 0], [CAT, Skins.TINTS], [CAT, -1], [-1, 0], ["1", 0], [CAT, 0.5]]:
			assert_null(Wire.to_event(raw.merged({"byLook": bad}, true)), "壊れた知らせは読まない: %s" % [bad])
	var snapshot: Snapshot = Snapshot.new()
	snapshot.players = [_view(1, CAT, 2), _view(2, CAT, 0)]
	snapshot.clock.number = 1
	var sent: Dictionary = Wire.from_snapshot(snapshot)
	assert_false(sent.players[1].has("tint"))
	assert_eq(Wire.to_snapshot(sent).players[0].tint, 2)
	for bad: Variant in [-1, Skins.TINTS, 1.5, "1", null]:
		sent.players[0].tint = bad
		assert_null(Wire.to_snapshot(sent), "壊れた試合のようすは読まない: %s" % bad)


## ボットを足すと、もとの色の人は色をボットに譲る。そのときいる分身も一緒に変わらないと、本物がどちらか分かってしまう。
func test_途中でボットを足しても_いまいる分身は本人と同じ色になる() -> void:
	var world: GameWorld = GameWorld.new(SeededRandom.new(5))
	var me: Fighter = world.add("自分")
	world._damage(world.add("相手"), me, false, Rules.MAX_HP)
	world.update(DT)
	assert_eq(_tints(world.clones_of(me.id)), [0])
	world.set_bot_count(3)
	assert_gt(me.tint, 0, "色をボットに譲る")
	var seen: Array = Wire.to_snapshot(JSON.parse_string(JSON.stringify(Wire.from_snapshot(world.snapshot())))).players
	var mine: Array = seen.filter(func(p: Snapshot.PlayerView) -> bool: return me.id in [p.id, p.owner])
	assert_eq(mine.map(func(p: Snapshot.PlayerView) -> Array: return [p.skin, p.tint]), [[Skins.PLAIN, me.tint], [Skins.PLAIN, me.tint]], "ほかの人の画面でも、本人と分身は同じ見た目")


func test_部屋の一覧に_いつもの姿のもとの色の人の顔も出る() -> void:
	var raw: Dictionary = JSON.parse_string(JSON.stringify(Wire.card("ABC234", "親", 1, 1, RoundClock.new(), SkinLook.new())))
	var row: RoomBrowser.Row = add_child_autofree(RoomBrowser.Row.new())
	row.show_card(Wire.to_card(raw))
	assert_eq(row.title.looks().size(), 1, "いつもの姿は欄が省かれて届くが、顔は出す")
	assert_eq(row.title.words(), "親 の部屋")
	assert_null(Wire.to_card(raw.merged({"version": "前の版"}, true)).look, "違う版の人のスキンは分からない")
	assert_null(Wire.to_card(raw.merged({"look": "壊れた値"}, true)).look)


func test_部屋の一覧に_作った人の顔が出る() -> void:
	var raw: Dictionary = Wire.card("ABC234", "親", 1, 1, RoundClock.new(), SkinLook.new(CAT, 0))
	var row: RoomBrowser.Row = add_child_autofree(RoomBrowser.Row.new())
	row.show_card(Wire.to_card(raw))
	assert_eq(row.title.looks()[0].skin, CAT)
	assert_eq(row.title.words(), "親 の部屋")
	assert_null(Wire.to_card(raw.merged({"version": "前の版"}, true)).look, "違う版のスキンは、番号が合わないことがある")
	row.show_card(Wire.to_card(raw.merged({"look": "壊れた値"}, true)))
	assert_eq(row.title.text, "親 の部屋", "顔が読めなくても、部屋は出す")

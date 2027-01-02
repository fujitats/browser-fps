extends GutTest
## 頭を撃たれて倒された体だけ頭がなく、どの体も血が付き、全員の画面でそろうこと。体の決まりそのものは test_corpse.gd で見る。

## 広く空いた所
const Z: float = -18.0

var _world: GameWorld
var _me: Fighter
var _foe: Fighter


func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(1))
	_me = _world.add("自分")
	_foe = _world.add("相手")
	_put(_me, 5.0)
	_put(_foe, 0.0)


func _put(p: Fighter, x: float, y: float = 0.0, aside: float = 0.0) -> void:
	p.x = x
	p.y = y
	p.z = Z + aside
	p.guard_until = 0.0
	_world._history.clear()


## 自分から、高さ height の所を1回撃つ。
func _shoot(height: float, far: float = 5.0, shotgun: bool = false) -> void:
	_me.weapon = Weapon.new()
	assert_true(_world.fire(_me, PI / 2.0, atan2(height - Rules.EYE, far), _world.time, false, shotgun))


func _view(headless: bool, left: float = 10.0, skin: int = Skins.PLAIN) -> Snapshot.CorpseView:
	var c: Snapshot.CorpseView = Snapshot.CorpseView.new()
	c.id = 7
	c.z = Z
	c.skin = skin
	c.headless = headless
	c.left = left
	return c


func _gore(part: MeshInstance3D, key: String) -> Variant:
	return (part.material_overlay as ShaderMaterial).get_shader_parameter(key)


func _bloody(figure: CorpseFigure) -> Array[Node]:
	return figure.find_children("*", "MeshInstance3D", true, false).filter(func(part: MeshInstance3D) -> bool: return part.material_overlay != null)


func test_最後の1発が頭に当たったときだけ_頭がなくなる() -> void:
	for row: Array in [[Rules.EYE, Rules.EYE, true], [0.9, Rules.EYE, true], [Rules.EYE, 0.9, false], [0.9, 0.9, false]]: # [初めの弾, 最後の弾, 頭がなくなるか]
		_world.corpses.clear()
		_foe.alive = true
		_foe.hp = Rules.MAX_HP
		_shoot(row[0])
		assert_true(_foe.alive)
		_foe.hp = 1
		_shoot(row[1])
		assert_eq(_world.corpses.all.map(func(c: Corpse) -> bool: return c.headless), [row[2]], str(row))


func test_分身の体も同じ() -> void:
	_world._damage(_me, _foe, false, Rules.MAX_HP)
	_world.update(1.0 / 60.0)
	_world.corpses.clear()
	for clone: Fighter in _world.clones_of(_foe.id):
		_world._damage(_me, clone, true, Rules.MAX_HP)
	assert_gt(_world.corpses.all.size(), 0)
	assert_true(_world.corpses.all.all(func(c: Corpse) -> bool: return c.headless))


func test_散弾で2人を同時に倒しても_1人ずつ決まる() -> void:
	var high: Fighter = _world.add("高い所の人")
	_put(_me, 3.0)
	_put(_foe, 0.0, 0.0, -0.4)
	_put(high, 0.0, 0.9, 0.4) # 同じ高さに、相手の頭と、この人の胴がある
	for p: Fighter in [_foe, high]:
		p.hp = 1
	_shoot(Rules.EYE, 3.0, true)
	assert_eq([_foe.alive, high.alive], [false, false])
	assert_eq(_world.corpses.all.map(func(c: Corpse) -> Array: return [c.y, c.headless]).filter(func(row: Array) -> bool: return row[1]), [[0.0, true]])


func test_参加者にも届き_おかしな知らせは読まない() -> void:
	_world.corpses.leave(_foe, true)
	_world.corpses.leave(_foe)
	var raw: Dictionary = JSON.parse_string(JSON.stringify(Wire.from_snapshot(_world.snapshot())))
	assert_eq(Wire.to_snapshot(raw).corpses.map(func(c: Snapshot.CorpseView) -> bool: return c.headless), [true, false])
	assert_false((raw.corpses[1] as Dictionary).has("headless"), "頭のある体には、欄を付けない")
	for bad: Variant in [1, "true", null]:
		raw.corpses[0].headless = bad
		assert_null(Wire.to_snapshot(raw), str(bad))
	assert_has(WireVersion.marks(), "headless")


func test_頭を撃たれた体だけ頭がなく_首の切り口が出る() -> void:
	for skin: int in [Skins.PLAIN, Skins.PLAIN + 1]:
		var whole: CorpseFigure = autofree(CorpseFigure.new(_view(false, 10.0, skin)))
		var cut: CorpseFigure = autofree(CorpseFigure.new(_view(true, 10.0, skin)))
		var avatars: Array[Avatar] = [whole._body.get_child(0) as Avatar, cut._body.get_child(0) as Avatar]
		assert_eq(avatars.map(func(a: Avatar) -> bool: return a._head.visible), [true, false])
		assert_gt(cut._cut.size(), 0)
		assert_eq(avatars[1].get_child_count() - avatars[0].get_child_count(), cut._cut.size(), "切り口")


func test_どの体にも血が付き_広がってから_体と一緒に薄くなる() -> void:
	for headless: bool in [false, true]:
		var figure: CorpseFigure = add_child_autofree(CorpseFigure.new(_view(headless, Corpse.SECONDS)))
		var parts: Array[Node] = _bloody(figure)
		assert_gt(parts.size(), 3, "胴・両脚と、頭か首")
		for part: MeshInstance3D in parts:
			assert_eq(_gore(part, "soak"), 0.0)
			assert_false(part.material_override is ShaderMaterial, "輪郭の線には付けない")
			assert_lt(part.material_overlay.render_priority, figure._line.render_priority, "線より先に描き、線の色を変えない")
		figure.show_state(_view(headless, 10.0))
		assert_eq([_gore(parts[0], "soak"), _gore(parts[0], "opacity")], [1.0, 1.0])
		figure.show_state(_view(headless, 1.3))
		assert_eq(_gore(parts[0], "opacity"), CorpseFigure.opacity_at(1.3))
		assert_lt((parts[0] as MeshInstance3D).material_override.render_priority, parts[0].material_overlay.render_priority, "透けても、血は体の上に重なる")
		figure.suck()
		figure.advance(CorpseFigure.SUCK_SECONDS / 2.0, Vector3.UP)
		assert_gt(_gore(parts[0], "light"), 0.0, "吸い込まれる間は、体と同じ緑に光る")


func test_血の模様は_どの画面でも同じ() -> void:
	var seeds: Array = range(2).map(func(_i: int) -> Variant: return _gore(_bloody(autofree(CorpseFigure.new(_view(true))))[0] as MeshInstance3D, "seed"))
	assert_eq(seeds[0], seeds[1])

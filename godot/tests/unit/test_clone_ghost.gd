extends GutTest
## 自分の分身の影の色。残り体力が満タンなら水色、半分なら黄緑、少なければ黄色。影の形と出し方は test_clone.gd にある。

const ME: int = 1

var _arena: ArenaView


func before_each() -> void:
	_arena = add_child_autofree(ArenaView.new())


func after_each() -> void:
	Tuning.apply({})
	_arena.clear()


func _view(id: int, hp: int, owner: int = ME) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.owner = owner
	p.hp = hp
	p.alive = true
	return p


## 影の塗りと輪郭の色(重複なし)。
func _colors_of(id: int) -> Array[String]:
	var colors: Array[String] = []
	for part: MeshInstance3D in _arena._own_clones[id].find_children("*", "MeshInstance3D", true, false):
		var color: String = (part.material_override as StandardMaterial3D).albedo_color.to_html(false)
		if not colors.has(color):
			colors.append(color)
	return colors


func test_満タンは水色_半分で黄緑_少ないと黄色() -> void:
	for row: Array in [[1.0, "1ff2ff"], [0.5, "8cff1e"], [0.2, "ffff2e"], [0.01, "ffff2e"]]:
		assert_eq(CloneGhost.color_of(row[0]).to_html(false), row[1], "残り %s" % row[0])


func test_間の色はなめらかに_水色から黄色へ一方向に変わる() -> void:
	var before: Color = CloneGhost.color_of(1.0)
	for hp: int in range(99, -1, -1):
		var now: Color = CloneGhost.color_of(hp / 100.0)
		assert_lt(maxf(absf(now.r - before.r), maxf(absf(now.g - before.g), absf(now.b - before.b))), 0.03, "体力 %d で急に変わらない" % hp)
		assert_lte(now.h, before.h + 0.0001, "体力 %d で水色の側へ戻らない" % hp)
		before = now


func test_どの体力でも_敵の赤とオレンジから離れ_暗くならない() -> void:
	for hp: int in range(0, 101):
		var now: Color = CloneGhost.color_of(hp / 100.0)
		for foe: int in [Outline.COLOR, Outline.CLONE_COLOR, ArenaView.MARK_COLOR]:
			assert_gt(now.h - Shapes.color(foe).h, 20.0 / 360.0, "体力 %d の色合い" % hp)
			assert_gt(now.get_luminance(), Shapes.color(foe).get_luminance() + 0.1, "体力 %d の明るさ" % hp)
		assert_gt(now.s, 0.5, "体力 %d でも、灰色のマップの上で色が分かる" % hp)


func test_分身ごとに_自分の体力の色になり_減ると変わる() -> void:
	_arena.show_players([_view(5, 100), _view(6, 50), _view(7, 10), _view(8, 100, 2)] as Array[Snapshot.PlayerView], ME)
	assert_eq([_colors_of(5), _colors_of(6), _colors_of(7)], [["1ff2ff"], ["8cff1e"], ["ffff2e"]], "塗りも輪郭も同じ色")
	assert_false(_arena._own_clones.has(8), "敵の分身には付かない")
	_arena.show_players([_view(5, 50), _view(6, 10), _view(7, 100)] as Array[Snapshot.PlayerView], ME)
	assert_eq([_colors_of(5), _colors_of(6), _colors_of(7)], [["8cff1e"], ["ffff2e"], ["1ff2ff"]])


func test_体力の上限を変えても_満タンに対する割合で決まる() -> void:
	Tuning.apply({"Rules.MAX_HP": 200})
	assert_eq(Rules.MAX_HP, 200)
	_arena.show_players([_view(5, 200), _view(6, 100)] as Array[Snapshot.PlayerView], ME)
	assert_eq([_colors_of(5), _colors_of(6)], [["1ff2ff"], ["8cff1e"]])

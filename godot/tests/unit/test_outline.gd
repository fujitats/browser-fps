extends GutTest
## 敵の輪郭の線。敵の本人は赤、敵の分身はオレンジ。自分と自分の分身には付かない。線の形と描き方は、本人と分身で同じ。

const ME: int = 1
const FOE: int = 2

var _arena: ArenaView


func before_each() -> void:
	_arena = add_child_autofree(ArenaView.new())


func after_each() -> void:
	_arena.clear()


func _view(id: int, owner: int = 0) -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = id
	p.owner = owner
	p.color = 0x4c8fe2
	p.alive = true
	return p


func _lines_of(id: int) -> Array[Node]:
	return _arena._avatars[id].find_children("*", "MeshInstance3D", true, false).filter(
		func(part: MeshInstance3D) -> bool: return part.material_override is ShaderMaterial)


## その人に付いている線の色(重複なし)。
func _colors_of(id: int) -> Array[Color]:
	var colors: Array[Color] = []
	for line: MeshInstance3D in _lines_of(id):
		var color: Color = (line.material_override as ShaderMaterial).get_shader_parameter("color")
		if not colors.has(color):
			colors.append(color)
	return colors


func test_敵の本人は赤_敵の分身はオレンジ_自分の分身は線なし() -> void:
	var red: Array[Color] = [Shapes.color(0xff1414)]
	var orange: Array[Color] = [Shapes.color(0xff9a00)]
	var none: Array[Color] = []
	var players: Array[Snapshot.PlayerView] = [_view(ME), _view(FOE), _view(3), _view(4, FOE), _view(5, 3), _view(6, ME)]
	for guard: float in [0.0, 3.0]: # 無敵の間も同じ
		for p: Snapshot.PlayerView in players:
			p.guard = guard if p.owner == 0 else 0.0
		_arena.show_players(players, ME)
		assert_eq([_colors_of(FOE), _colors_of(3)], [red, red], "相手とボット")
		assert_eq([_colors_of(4), _colors_of(5)], [orange, orange], "相手の分身とボットの分身")
		assert_eq(_colors_of(6), none, "自分の分身には付かない")
	assert_true(_arena._own_clones[6].visible, "代わりに影が付く")
	_arena.clear()
	_arena.show_players(players, FOE)
	assert_eq([_colors_of(ME), _colors_of(6), _colors_of(4)], [red, orange, none], "相手の画面では逆になる")


## 懸賞金がかかった1位の本人だけがピンク寄りになり、1位が替わるか差が縮むと、次に描くときに切り替わる。分身の色は変わらない。
func test_懸賞金がかかった1位の本人だけ_線がピンク寄りになる() -> void:
	var red: Array[Color] = [Shapes.color(Outline.COLOR)]
	var pink: Array[Color] = [Shapes.color(Outline.WANTED_COLOR)]
	var orange: Array[Color] = [Shapes.color(Outline.CLONE_COLOR)]
	var me: Snapshot.PlayerView = _view(ME)
	var foe: Snapshot.PlayerView = _view(FOE)
	var bot: Snapshot.PlayerView = _view(3)
	var players: Array[Snapshot.PlayerView] = [me, foe, bot, _view(4, FOE), _view(5, 3)]
	for guard: float in [0.0, 3.0, 0.0]: # 無敵の間も、切れた後も同じ
		foe.guard = guard
		bot.guard = guard
		for row: Array in [[0, 0, 0, red, red], [0, 1, 0, pink, red], [0, 1, 1, red, red], [0, 1, 2, red, pink], [3, 1, 2, red, red]]: # [自分・相手・ボットの撃破, 相手の色, ボットの色]
			me.kills = row[0]
			foe.kills = row[1]
			bot.kills = row[2]
			_arena.show_players(players, ME, false, -1.0, Bounty.shown(players))
			assert_eq([_colors_of(FOE), _colors_of(3)], [row[3], row[4]], "撃破 %s、無敵 %s" % [row.slice(0, 3), guard])
			assert_eq([_colors_of(4), _colors_of(5)], [orange, orange], "分身は変わらない")


## その人の輪郭の線の濃さ。
func _opacities_of(id: int) -> Array:
	return _lines_of(id).map(func(line: MeshInstance3D) -> float:
		var opacity: Variant = (line.material_override as ShaderMaterial).get_shader_parameter("opacity")
		return 1.0 if opacity == null else float(opacity))


## 無敵の人とボットだけが、体と同じだけ薄くなる。無敵でない人と分身は濃いまま。
func test_無敵の間だけ線が薄く_切れたら戻る() -> void:
	var players: Array[Snapshot.PlayerView] = [_view(ME), _view(FOE), _view(3), _view(4, FOE), _view(5, 3)]
	for guarded: Array in [[], [FOE], [3], [FOE, 3], []]:
		for p: Snapshot.PlayerView in players:
			p.guard = 3.0 if guarded.has(p.id) else 0.0
		_arena.show_players(players, ME)
		for p: Snapshot.PlayerView in players.slice(1):
			var body: float = _arena._avatars[p.id]._materials[0].albedo_color.a
			assert_eq(body < 1.0, guarded.has(p.id))
			for opacity: float in _opacities_of(p.id):
				assert_almost_eq(opacity, body, 0.02, "%d の線は体と同じ濃さ" % p.id)


## 明滅のいちばん薄いときでも、線は消えない。
func test_薄くしても_線は消えない() -> void:
	var foe: Snapshot.PlayerView = _view(FOE)
	_arena.show_players([foe], ME)
	for row: Array in [[0.25, 0.65], [0.75, 0.35]]: # [明滅の時刻, 濃さ]
		_arena._avatars[FOE]._show_guard(true, row[0])
		for opacity: float in _opacities_of(FOE):
			assert_almost_eq(opacity, row[1] as float, 0.001)
	assert_true(Outline.CODE.contains("* opacity;"), "濃さを描き方に使う")


## 遠くの細い線でも見分けられるよう、赤とオレンジは明るさも離す。
func test_オレンジは赤よりはっきり明るい() -> void:
	assert_gt(Shapes.color(Outline.CLONE_COLOR).get_luminance(), Shapes.color(Outline.COLOR).get_luminance() + 0.3)


func test_敵とその分身だけに付き_自分と自分の分身には付かない() -> void:
	# 2 は相手、3 はボット。4 は相手の分身、5 はボットの分身、6 は自分の分身
	_arena.show_players([_view(ME), _view(FOE), _view(3), _view(4, FOE), _view(5, 3), _view(6, ME)], ME)
	assert_false(_arena._avatars.has(ME), "自分の体は描かない")
	for id: int in [FOE, 3, 4, 5]:
		assert_eq(_lines_of(id).size(), 4, "%d の胴・左右の脚・頭" % id)
	assert_eq(_lines_of(6).size(), 0)
	assert_eq(_arena._own_clones.keys(), [6], "自分の分身は影だけ")
	_arena.clear()
	_arena.show_players([_view(ME), _view(FOE), _view(4, FOE), _view(6, ME)], FOE)
	assert_eq([_lines_of(ME).size(), _lines_of(6).size(), _lines_of(4).size()], [4, 4, 0], "相手の画面では逆になる")


## どの姿勢でも、線の形・位置・描き方は本人と同じ。違うのは色だけ。
func test_本人と分身の線は_色だけが違う() -> void:
	for state: Array in [[0.0, false], [1.0, false], [1.0, true]]:
		var both: Array[Snapshot.PlayerView] = [_view(FOE), _view(4, FOE)]
		for p: Snapshot.PlayerView in both:
			p.crouch = state[0]
			p.sliding = state[1]
			p.pitch = 0.4
		_arena.show_players(both, ME)
		var original: Array[Node] = _lines_of(FOE)
		var clone: Array[Node] = _lines_of(4)
		for i: int in original.size():
			var a: MeshInstance3D = original[i] as MeshInstance3D
			var b: MeshInstance3D = clone[i] as MeshInstance3D
			assert_eq(b.global_transform, a.global_transform)
			assert_eq(b.mesh.surface_get_arrays(0), a.mesh.surface_get_arrays(0))
			var red: ShaderMaterial = a.material_override as ShaderMaterial
			var orange: ShaderMaterial = b.material_override as ShaderMaterial
			assert_same(orange.shader, red.shader, "描くためのプログラムは1つ")
			assert_eq(orange.render_priority, red.render_priority)
			assert_ne(orange.get_shader_parameter("color"), red.get_shader_parameter("color"))


func test_倒れた敵には出ない() -> void:
	var foe: Snapshot.PlayerView = _view(FOE)
	_arena.show_players([foe], ME)
	assert_true((_lines_of(FOE)[0] as MeshInstance3D).is_visible_in_tree())
	foe.alive = false
	_arena.show_players([foe], ME)
	assert_false((_lines_of(FOE)[0] as MeshInstance3D).is_visible_in_tree())


## 奥行きの判定を外すと、壁の向こうの敵が見えてしまう。サーチの影と取り違えないように見張る。
func test_壁に隠れる描き方のままにする() -> void:
	assert_false(Outline.CODE.contains("depth_test_disabled"))
	assert_false(Outline.CODE.contains("DEPTH ="))
	assert_false(Outline.CODE.contains("POSITION ="))


## 線を体より外へ広げると、壁の角から線だけがはみ出して、隠れた敵の位置が分かる。点を動かすのは、画面の上の位置が変わらない、目の方へだけにする。
## テストは画面を描かないので、その決まりと、渡す箱の大きさを見張る。
func test_線は体より外へ広げない() -> void:
	assert_eq(Outline.CODE.count("VERTEX ="), 1)
	assert_true(Outline.CODE.contains("VERTEX = at * (1.0 - "))
	var box: AABB = AABB(Vector3(-1, 2, -3), Vector3(2, 4, 8))
	var line: MeshInstance3D = autofree(Outline.around([box] as Array[AABB]))
	var arrays: Array = line.mesh.surface_get_arrays(0)
	for i: int in 8:
		var half: Vector2 = arrays[Mesh.ARRAY_TEX_UV][i]
		var size: Vector3 = Vector3(half.x, half.y, arrays[Mesh.ARRAY_TEX_UV2][i].x)
		assert_eq(size, box.size / 2.0)
		assert_almost_eq(arrays[Mesh.ARRAY_VERTEX][i] - (arrays[Mesh.ARRAY_NORMAL][i] as Vector3).sign() * size, box.get_center(), Vector3.ONE * 0.001)


## 無敵で透けた体は、奥行きを残して線より先に描く。そうしないと、体の裏にある線が透けて見える。
func test_無敵で透けた体の中に_線が透けない() -> void:
	var foe: Snapshot.PlayerView = _view(FOE)
	for guard: float in [3.0, 0.0]:
		foe.guard = guard
		_arena.show_players([foe], ME)
		for material: StandardMaterial3D in _arena._avatars[FOE]._materials:
			assert_eq(material.render_priority < Outline.material().render_priority, guard > 0.0)
			assert_eq(material.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_ALWAYS, guard > 0.0)


## 線は体の箱と同じ大きさから広げる。体の大きさを直しても、線がずれない。銃と目の線は縁取らない。
func test_線は_頭と胴と脚を囲む() -> void:
	_arena.show_players([_view(FOE)], ME)
	var avatar: Avatar = _arena._avatars[FOE]
	for row: Array in [[avatar._torso, 1], [avatar._left, 1], [avatar._right, 1], [avatar._head, 1]]:
		var parts: Array[Node] = (row[0] as Node3D).get_children()
		var line: MeshInstance3D = parts[-1] as MeshInstance3D
		assert_eq(line.material_override, Outline.material())
		var around: AABB = (parts[0] as MeshInstance3D).transform * (parts[0] as MeshInstance3D).get_aabb()
		for box: MeshInstance3D in parts.slice(1, row[1]):
			around = around.merge(box.transform * box.get_aabb())
		assert_true(line.get_aabb().is_equal_approx(around))

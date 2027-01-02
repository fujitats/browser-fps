extends GutTest
## マップはグレースケール。色が付くのは、人・弾・スキルの効果と画面の表示だけ。

## 隣り合う役目の明るさの、最低の差(0 から 255)
const APART: int = 24


func after_each() -> void:
	Arena.use(Arena.FIRST)


func _numbers() -> Array:
	return range(Arena.FIRST, Arena.FIRST + Arena.COUNT)


func _is_gray(color: Color) -> bool:
	return color.r8 == color.g8 and color.g8 == color.b8


func _look(rgb: int) -> Color:
	return Shapes.color(rgb)


func test_マップの箱は_どれも無彩色() -> void:
	for number: int in _numbers():
		Arena.use(number)
		var tinted: Dictionary[String, bool] = {}
		for b: MapBox in Arena.boxes:
			if not _is_gray(_look(b.color)):
				tinted["%06x" % b.color] = true
		assert_eq(tinted.keys(), [], "マップ%d" % number)


## 光に色があると、無彩色の箱も色づいて見える。
func test_画面に出す_地形と空と霧と光は_どれも無彩色() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	arena.prepare_maps()
	for number: int in _numbers():
		Arena.use(number)
		arena.show_map()
		var parts: Array[Node] = arena._maps[number].find_children("*", "MeshInstance3D", true, false)
		assert_gt(parts.size(), 3)
		for part: MeshInstance3D in parts:
			var material: StandardMaterial3D = part.material_override as StandardMaterial3D
			assert_true(_is_gray(material.albedo_color), "マップ%d の地形 %s" % [number, material.albedo_color.to_html()])
			assert_null(material.albedo_texture)
			assert_false(material.emission_enabled)
		var environment: Environment = arena._environment
		for color: Color in [environment.background_color, environment.ambient_light_color, environment.fog_light_color, arena._sun.light_color]:
			assert_true(_is_gray(color), "マップ%d の空か光 %s" % [number, color.to_html()])


func test_明るさの差で_役目を見分けられる() -> void:
	var pairs: Dictionary[String, Array] = {
		"屋上の町: 地面と壁": [MapLook.of(1).ground, MapParts.HOUSE],
		"屋上の町: 階段と壁": [MapParts.STAIR, MapParts.HOUSE],
		"屋上の町: 階段と橋": [MapParts.STAIR, MapParts.DECK],
		"屋上の町: 木箱と地面": [MapParts.CRATE, MapLook.of(1).ground],
		"屋上の町: 乗れる木箱と背の高い箱": [MapParts.CRATE, MapParts.BLOCK],
		"屋上の町: 外周の壁と地面": [MapParts.WALL, MapLook.of(1).ground],
		"塩の段丘: 地面と1段目": [MapLook.of(2).ground, TerracesMap.STRATA[0]],
		"塩の段丘: 地面とあぜ": [MapLook.of(2).ground, TerracesMap.DIKE],
		"塩の段丘: 坂道と1段目": [TerracesMap.RAMP, TerracesMap.STRATA[0]],
		"織り路地: 通り抜けられる壁と入れない壁": [WeaveMap.PLUM, WeaveMap.INDIGO],
		"織り路地: 南北と東西の床": [WeaveMap.WARP, WeaveMap.WEFT],
		"織り路地: 南北の床と入れない壁": [WeaveMap.WARP, WeaveMap.INDIGO],
		"織り路地: 南北の床と地面": [WeaveMap.WARP, MapLook.of(3).ground],
		"織り路地: 反物の山と地面": [WeaveMap.BALE, MapLook.of(3).ground],
		"渦巻きの塔: 地面と1段目の回廊": [MapLook.of(4).ground, SpiralMap.GALLERY[0]],
		"渦巻きの塔: 地面と風車の壁": [MapLook.of(4).ground, SpiralMap.FIN],
		"渦巻きの塔: 階段と3段目の回廊": [MapParts.STAIR, SpiralMap.GALLERY[2]],
		"千本柱の庭: 暗い柱と地面": [PillarsMap.DARK, MapLook.of(5).ground],
		"千本柱の庭: 明るい柱と地面": [PillarsMap.PALE, MapLook.of(5).ground],
		"千本柱の庭: 倒れた柱と地面": [PillarsMap.FALLEN, MapLook.of(5).ground],
		"千本柱の庭: 渡り廊下と地面": [PillarsMap.WALKWAY, MapLook.of(5).ground],
		"割れ谷の渡し: 崖と谷底": [RavineMap.CLIFF, MapLook.of(6).ground],
		"割れ谷の渡し: 台地の上と谷底": [RavineMap.CAP_COLOR, MapLook.of(6).ground],
		"割れ谷の渡し: 台地の上と橋": [RavineMap.CAP_COLOR, RavineMap.BRIDGE],
		"割れ谷の渡し: 階段と台地の上": [MapParts.STAIR, RavineMap.CAP_COLOR],
		"割れ谷の渡し: 岩と谷底": [RavineMap.ROCK, MapLook.of(6).ground],
	}
	for what: String in pairs:
		assert_gte(absi(_look(pairs[what][0]).r8 - _look(pairs[what][1]).r8), APART, what)
	for i: int in range(1, TerracesMap.STRATA.size()):
		assert_gte(_look(TerracesMap.STRATA[i]).r8 - _look(TerracesMap.STRATA[i - 1]).r8, APART, "塩の段丘は、上の段ほど明るい")
	for i: int in range(1, SpiralMap.GALLERY.size()):
		assert_gte(_look(SpiralMap.GALLERY[i]).r8 - _look(SpiralMap.GALLERY[i - 1]).r8, APART, "渦巻きの塔は、上の階ほど明るい")


func test_人と弾とスキルと銃の色は_どのマップでも変わらない() -> void:
	var arena: ArenaView = add_child_autofree(ArenaView.new())
	for number: int in _numbers():
		Arena.use(number)
		arena.show_map()
		var players: Array[Snapshot.PlayerView] = []
		for i: int in GameWorld.COLORS.size():
			var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
			p.id = i + 2
			p.color = GameWorld.COLORS[i]
			p.alive = true
			p.hp = Rules.MAX_HP
			players.append(p)
		players[0].owner = 1
		arena.show_players(players, 1)
		for p: Snapshot.PlayerView in players:
			var worn: Array[Color] = _colors(arena._avatars[p.id])
			for rgb: int in [p.color, 0xf0c7a0, 0x2b3345]: # 胴・頭・脚
				assert_has(worn, _look(rgb), "マップ%d の人 %06x" % [number, p.color])
		assert_eq(arena._own_clones[2]._edge.albedo_color.to_html(false), _look(0x1ff2ff).to_html(false), "自分の分身の影")
		assert_eq(Color(arena._ghost_edge.albedo_color, 1.0), _look(0xff4d2e), "サーチの影")
		assert_has(_colors(arena._gun), _look(0xc2602a), "自分の銃")
		for heavy: bool in [false, true]:
			arena.add_tracer(_shot_event(heavy), false)
			arena.show_shots()
			assert_eq(Color(arena._tracers[-1].material.albedo_color, 1.0), _look(0x7ae8ff if heavy else 0xfff1a8), "弾の線")


func _colors(root: Node) -> Array[Color]:
	var all: Array[Color] = []
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if part.material_override is StandardMaterial3D:
			all.append((part.material_override as StandardMaterial3D).albedo_color)
	return all


func _shot_event(heavy: bool) -> GameEvent:
	var shot: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	shot.from = PackedFloat64Array([0, 1, 0])
	shot.to = PackedFloat64Array([0, 1, 9])
	shot.scoped = heavy
	return shot

extends GutTest
## 名前の左に出すスキンの顔。得点の表・結果・左上の記録・撃破の知らせ・倒された表示で、だれの名前にも付く。

const DT: float = 1.0 / 60.0
const SHARK: int = 3


## 顔が、続く名前の初めの文字のすぐ左にあり、文字に重ならず、ラベルの中に収まるか。
func _check(label: FaceLabel, looks: Array) -> void:
	assert_eq(label.looks().map(func(look: SkinLook) -> Array: return [look.skin, look.tint]), looks, label.words())
	var inside: Rect2 = Rect2(Vector2.ZERO, label.size).grow(1.0)
	for at: int in label._looks:
		var face: Rect2 = label.face_rect(at)
		var name: Rect2 = label.get_character_bounds(at + FaceLabel.ROOM.length())
		assert_true(face.has_area() and name.has_area(), label.text)
		assert_lte(face.end.x, name.position.x, "「%s」の文字に重ならない" % label.words())
		assert_lt(name.position.x - face.end.x, name.size.y, "名前のすぐ左")
		assert_between(face.get_center().y, name.position.y, name.end.y, "名前と同じ行")
		assert_true(inside.encloses(face), "%s の中の %s" % [inside, face])


func _players() -> Array[Snapshot.PlayerView]:
	var made: Array[Snapshot.PlayerView] = []
	for i: int in 3:
		var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
		p.id = i + 1
		p.name = "人%d" % p.id
		p.skin = SHARK if i < 2 else Skins.PLAIN
		p.tint = i % 2
		p.bot = i == 2
		p.kills = 3 - i
		p.total_kills = i
		p.alive = true
		made.append(p)
	return made


func test_得点の表と結果の_名前の左に顔が出る() -> void:
	var screen: Control = add_child_autofree(Control.new())
	screen.size = Vector2(1280, 720)
	var hud: Hud = Hud.new()
	screen.add_child(hud)
	var shown: Snapshot = Snapshot.new()
	shown.players = _players()
	hud._show_scores(shown.players, 1)
	hud._result.visible = true
	hud._result.show_result(shown, 1)
	await wait_process_frames(2)
	for i: int in 3:
		var look: Array = [[SHARK, 0], [SHARK, 1], [Skins.PLAIN, 0]][i]
		_check(hud._scores.get_child((2 + i) * Hud.SCORE_COLUMNS), [look])
		_check(hud._result._round_table.get_child((1 + i) * RoundResult.COLUMNS + 1), [look])
		_check(hud._result._total_table.get_child((3 - i) * RoundResult.COLUMNS + 1), [look])
	shown.players[1].tint = 2
	hud._show_scores(shown.players, 1)
	assert_eq((hud._scores.get_child(3 * Hud.SCORE_COLUMNS) as FaceLabel).looks()[0].tint, 2, "見た目だけが変わっても作り直す")


func test_記録と撃破と倒された表示の_名前の左に顔が出る() -> void:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.set_process(false)
	main.set_physics_process(false)
	main.start()
	await wait_process_frames(5)
	for i: int in 10:
		main._physics_process(DT)
	main.hud.size = Vector2(1280, 720)
	main._process(DT)
	var me: int = main.play.session.my_id
	for mine: bool in [true, false]:
		var kill: GameEvent = GameEvent.new(GameEvent.Kind.KILL)
		kill.by = me if mine else 99
		kill.target = 99 if mine else me
		kill.by_name = "倒す人"
		kill.target_name = "倒される人"
		kill.by_look = SkinLook.new(SHARK, 1)
		kill.target_look = SkinLook.new()
		main.play.session.event_happened.emit(kill)
	main.play.buffer.latest().find(me).alive = false
	main._process(DT)
	await wait_process_frames(2)
	_check(main.hud._feed, [[SHARK, 1], [Skins.PLAIN, 0], [SHARK, 1], [Skins.PLAIN, 0]])
	_check(main.hud._kills.get_child(0), [[Skins.PLAIN, 0]])
	_check(main.hud._dead, [[SHARK, 1]])
	assert_eq((main.hud._kills.get_child(0) as FaceLabel).words(), "倒される人 を撃破")


func test_折り返しても_顔は名前の左に残る() -> void:
	var label: FaceLabel = add_child_autofree(FaceLabel.new())
	label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	label.tell([SkinLook.new(1), "ながいなまえの人 が ", SkinLook.new(2), "つぎの人 を倒しました"])
	for width: int in range(90, 300, 7):
		label.size = Vector2(width, 200)
		label.keep_names()
		for at: int in label._looks:
			assert_true(label.face_rect(at).has_area())
			assert_gt(label.get_character_bounds(at).size.x, 8.0, "幅 %d でも、顔の空きが詰まらない" % width)
			assert_eq(label.get_character_bounds(at).position.y, label.get_character_bounds(at + FaceLabel.ROOM.length()).position.y, "幅 %d でも、名前と同じ行" % width)


func test_作った顔は使い回し_スキンを足せば自動で増える() -> void:
	for skin: int in Skins.KEYS.size():
		var icon: Texture2D = SkinArt.icon(SkinLook.new(skin, 1), 13)
		assert_same(SkinArt.icon(SkinLook.new(skin, 1), 13), icon)
		assert_eq(icon.get_size(), SkinArt.icon_size(13))

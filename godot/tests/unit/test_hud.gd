extends GutTest
## 撃たれた向きの弧と、能力のアイコンの形と、ほかの表示に重ならないか。向きと状態の計算は、正解の記録と比べる(test_golden.gd)。

const DT: float = 1.0 / 60.0
const HERE: PackedFloat64Array = [3.0, 1.6, -4.0]


func test_弧は撃たれた方に描かれる() -> void:
	var ways: Dictionary[Vector2, PackedFloat64Array] = {
		Vector2.UP: [3.0, 1.6, -14.0], Vector2.RIGHT: [13.0, 1.6, -4.0], Vector2.DOWN: [3.0, 1.6, 6.0], Vector2.LEFT: [-7.0, 1.6, -4.0]}
	for way: Vector2 in ways: # 向き 0 は -z を向く
		var points: PackedVector2Array = HurtFrom.band(Vector2.ZERO, 50.0, HurtFrom.direction_to(HERE, 0.0, ways[way]), 0.38, 6.0)
		var middle: Vector2 = Vector2.ZERO
		for p: Vector2 in points:
			middle += p / points.size()
			assert_between(p.length(), 46.9, 53.1, "円に沿う")
		assert_almost_eq(middle.normalized().dot(way), 1.0, 0.001, str(way))
		assert_false(Geometry2D.triangulate_polygon(points).is_empty(), "塗れる形")


func test_使えるようになった瞬間だけ光る() -> void:
	var icon: AbilityIcon = autofree(AbilityIcon.new(AbilityIcon.Kind.BLINK))
	icon.show_state(Ability.blink(true, 0.0), DT)
	assert_eq(icon.flash_left, 0.0, "最初の表示では光らない")
	icon.show_state(Ability.blink(true, 0.5), DT)
	assert_eq(icon.seconds.text, "1")
	icon.show_state(Ability.blink(true, 0.0), DT)
	assert_gt(icon.flash_left, 0.0)
	assert_eq(icon.seconds.text, "")
	icon.show_state(Ability.blink(true, 2.0), DT)
	assert_eq(icon.flash_left, 0.0, "光っている途中で使ったら、すぐ止める")
	icon.show_state(Ability.blink(true, 0.0), DT)
	for i: int in 25:
		icon.show_state(Ability.blink(true, 0.0), DT)
	assert_eq(icon.flash_left, 0.0, "しばらくで消える")


func test_縁は上の真ん中から時計回りに塗る() -> void:
	assert_eq(AbilityIcon.rim(0.0).size(), 1)
	assert_eq(AbilityIcon.rim(1.0), AbilityIcon.EDGE)
	var length: float = 0.0
	var half: PackedVector2Array = AbilityIcon.rim(0.5)
	for i: int in half.size() - 1:
		length += half[i].distance_to(half[i + 1])
	var whole: float = 0.0
	for i: int in AbilityIcon.EDGE.size() - 1:
		whole += AbilityIcon.EDGE[i].distance_to(AbilityIcon.EDGE[i + 1])
	assert_almost_eq(length, whole / 2.0, 0.001)
	assert_gt(half[1].x, half[0].x, "右へ進む")


## いちばん場所を取る形(見出しと満員7人分の得点・知らせ・リロード中・スコープ・倒された表示・撃破3行・記録)で、重なりを見る。
func test_低い画面でも_弧とアイコンがほかの表示に重ならない() -> void:
	var screen: Control = Control.new()
	add_child_autofree(screen)
	screen.size = Vector2(1280, 720)
	var hud: Hud = Hud.new()
	screen.add_child(hud)
	var play: Play = Play.new(SoloSession.new("ながいなまえのプレイヤー", Rules.MAX_HUMANS + Rules.ROOM_BOTS - 1, SeededRandom.new(1)))
	for i: int in 3:
		play.tick(DT, i * DT)
	for p: Snapshot.PlayerView in play.buffer.latest().players:
		p.name = "ながいなまえのプレイヤー"
	var clone: Snapshot.PlayerView = play.buffer.latest().players[0].copy()
	clone.owner = clone.id
	clone.id = 99
	play.buffer.latest().players.append(clone)
	play.buffer.latest().find(play.session.my_id).alive = false
	play.weapon.ammo = 10
	play.weapon.start_reload()
	play.controls.scoping = true
	for i: int in KillLog.MOST_LINES:
		play.kill_log.add("ながいなまえのプレイヤーの分身", "ながいなまえのプレイヤーの分身", SkinLook.new(3, 1), SkinLook.new(3, 1))
	hud.set_killer("ながいなまえのプレイヤーの分身", SkinLook.new(3, 1))
	hud.alert_seen()
	for i: int in 3:
		hud.add_kill("ながいなまえのプレイヤーの分身", SkinLook.new(3, 1))
	hud.show_play(play, 0.0, DT)
	assert_eq(hud._scores.get_child_count(), (2 + 7) * 5, "見出し2行と7人。分身の行は出さない")
	for window: Vector2 in [Vector2(800, 240), Vector2(800, 320), Vector2(800, 450), Vector2(1280, 360), Vector2(1280, 720), Vector2(1920, 1080), Vector2(1280, 720)]:
		screen.size = window
		hud.show_play(play, 0.0, 0.0)
		await wait_process_frames(2)
		var icons: Array[Rect2] = [hud._skill.key.get_global_rect(), hud._blink.key.get_global_rect(), hud._skill.get_global_rect(), hud._blink.get_global_rect()]
		for icon: Rect2 in icons:
			assert_true(Rect2(window / 2.0, window / 2.0).encloses(icon), "%s の右下に収まる" % window)
			for other: Control in [hud._ammo_box, hud._health, hud._health_bar, hud._scores, hud._kills, hud._feed, hud._dead, hud._seen]:
				var rect: Rect2 = _ink(other)
				assert_true(rect.has_area())
				assert_false(rect.intersects(icon), "%s で %s が %s に重なる" % [window, icon, rect])
		if window.y >= 360.0:
			var reach: float = HurtFrom.reach(window.y)
			assert_gt(reach, 30.0)
			assert_lte(window.y * Hud.ALERT_TOP + 2.0 * Hud.alert_row(window.y), window.y / 2.0 - reach, "%s の知らせの下" % window)


## 照準の下の文字(長い名前の撃破3行・吸収・スコープ)が、左下の体力と、右下のスキルと弾数に重ならない。
func test_狭い画面でも_撃破と吸収の文字が_下の隅の表示に重ならない() -> void:
	var screen: Control = Control.new()
	add_child_autofree(screen)
	screen.size = Vector2(1280, 720)
	var hud: Hud = Hud.new()
	screen.add_child(hud)
	var play: Play = Play.new(SoloSession.new("自分", 1, SeededRandom.new(1)))
	for i: int in 3:
		play.tick(DT, i * DT)
	play.skill = Skill.Kind.SWAP # 分身がいないと、アイコンの横の文字がいちばん長くなる
	play.controls.scoping = true
	for i: int in 3:
		hud.add_kill("ながいなまえのプレイヤーの分身", SkinLook.new(3, 1))
	hud.show_absorb(Corpse.HEAL)
	for window: Vector2 in [Vector2(480, 270), Vector2(426, 240), Vector2(640, 360), Vector2(800, 240), Vector2(800, 360), Vector2(640, 480), Vector2(960, 480), Vector2(1280, 720)]:
		screen.size = window
		hud.show_play(play, 0.0, 0.0)
		hud._skill_name.text = "入れ替え\n分身が画面にいません"
		await wait_process_frames(2)
		var middle: Array[Control] = [hud.absorb_note._text, hud._scope_text]
		middle.append_array(hud._kills.get_children())
		for text: Control in middle:
			for corner: Control in [hud._skill, hud._blink, hud._skill_name, hud._ammo_box, hud._health, hud._heal, hud._health_bar]:
				assert_true(_ink(text).has_area() and corner.get_global_rect().has_area())
				assert_false(_ink(text).intersects(corner.get_global_rect()), "%s で %s が %s に重なる" % [window, _ink(text), corner.get_global_rect()])
		assert_false(hud._skill_name.get_global_rect().intersects(hud._scores.get_global_rect()), "%s の右上の表" % window)
		assert_eq(hud._right_corner.scale.x == 1.0, window.y >= 480.0, "%s: 重ならない画面では縮めない" % window)


## 画面の幅いっぱいのラベルは、中央の文字の幅だけで測る。
func _ink(node: Control) -> Rect2:
	var rect: Rect2 = node.get_global_rect()
	var width: float = node.get_combined_minimum_size().x * node.get_global_transform().get_scale().x
	return Rect2(rect.get_center().x - width / 2.0, rect.position.y, width, rect.size.y) if width > 0.0 else rect

class_name Hud
extends Control
## 試合中の文字と照準の表示。

## 時間がなくなる警告の色。ほかの文字は無彩色(MenuLook)
const WARM_COLOR: int = 0xffd27a
const KILL_LINES: int = 3
## 画面の高さに対する割合。低い画面では文字を縮める
const SCOPE_TEXT_TOP: float = 0.78
const SCOPE_TEXT_SIZE: float = 0.043
const KILL_SIZE: float = 0.028
## 撃破の行の上端(照準から下への長さ)。「無敵」と、当てたときの数字のすぐ下
const KILL_TOP: float = 48.0
## 下の隅に並ぶもの(左は体力、右は弾数とスキル)の高さと、縮めないときの右の幅。STACKED は、スキルの名前をアイコンの上に置いたときの幅
const CORNER_HEIGHT: float = 80.0
const CORNER_WIDTH: float = 372.0
const CORNER_STACKED: float = 260.0
## これより小さくなるなら、スキルの名前をアイコンの上に置く
const CORNER_LEAST: float = 0.7
## アイコンの上に置いても、右上の表に届かない大きさ
const STACKED_MOST: float = 0.78
## 照準の下の文字の、真ん中から端までの長さ(文字の大きさに対する割合)。名前がいちばん長いとき
const KILL_HALF: float = 10.0
const ABSORB_HALF: float = 7.0
const SCOPE_HALF: float = 3.5
const KILL_SECONDS: float = 2.5
const HEAL_SECONDS: float = 1.5
const ALERT_SECONDS: float = 2.0
const ALERT_TOP: float = 0.27
## ラウンドの残りがこの秒数になったら、色を変える
const HURRY_SECONDS: int = 10
## 右上の表の列の数と、列の間(文字の大きさに対する割合)、画面の上からの位置
const SCORE_COLUMNS: int = 5
const SCORE_GAP: float = 1.0
const SCORE_TOP: float = 12.0
## 残り時間と、右上の表の間に空ける幅
const CLOCK_GAP: float = 8.0
## 右上の表と、左上の記録の文字の大きさ(窓の幅に対する割合)。記録が長くて表に届くときは、記録を折り返す
const TOP_TEXT_WIDTH: float = 0.0154

var aim: AimOverlay = AimOverlay.new()
var hurt_from: HurtFrom = HurtFrom.new()
var kill_mark: KillMark = KillMark.new()
var absorb_note: AbsorbNote = AbsorbNote.new()
var _hit: Label = make_text(24)
var _hit_left: float = 0.0
var _seen: Label = make_text(18, 0xff8a6b)
var _seen_left: float = 0.0
## 左下と右下の隅。中身は隅からの長さで置き、狭い画面では隅ごと縮める
var _left_corner: Control = Control.new()
var _right_corner: Control = Control.new()
var _abilities: BoxContainer = BoxContainer.new()
var _icons: HBoxContainer = HBoxContainer.new()
var _skill: AbilityIcon = AbilityIcon.new(AbilityIcon.Kind.SKILL)
## スキルの名前と、替えるキー
var _skill_name: Label = make_text(12)
## 入れ替えを選んでいて、入れ替わる分身がいない
var _no_target: bool = false
## 入れ替えで飛んだ回数
var _warp: int = 0
## Tab で出る、スキルの選択
var select: SkillSelect = SkillSelect.new()
var _blink: AbilityIcon = AbilityIcon.new(AbilityIcon.Kind.BLINK)
var _health: Label = make_text(30)
var _health_bar: ProgressBar = ProgressBar.new()
## 体を吸収して戻った体力。体力の数字の右に出す
var _heal: Label = make_text(24, 0x7dff9a)
var _heal_left: float = 0.0
var _ammo_box: VBoxContainer = VBoxContainer.new()
var _ammo: Label = make_text(30)
var _reloading: Label = make_text(14)
var _scope_text: Label = make_text(16)
## 復活後の無敵の残り秒
var _guard: Label = make_text(14, Shapes.GUARD_COLOR)
var _dead: FaceLabel = make_text(26, MenuLook.TEXT, FaceLabel.new())
var _killer: String = ""
var _killer_look: SkinLook = null
## 誰が誰を倒したかの記録
var _feed: FaceLabel = make_text(13, MenuLook.TEXT, FaceLabel.new())
## _feed に出している記録。変わったときだけ書き直す
var _told: Array = []
var _room: Label = make_text(14)
## 通信のようす
var _notice: Label = make_text(18)
## マウスが固定されていない間の案内
var _unheld: Label = make_text(20)
var _kills: VBoxContainer = VBoxContainer.new()
## ラウンドの番号と残り時間
var _clock: Label = make_text(18)
## デバッグの画面で、既定から変えた数値で遊んでいる印。部屋の全員に出す
var _tuned: Label = make_text(12, MenuLook.SOFT)
var _result: RoundResult = RoundResult.new()
## 次のマップの投票
var ballot: RoundVote = RoundVote.new()
## 投票で決まったマップの知らせ。次のラウンドの初めに出す
var _news: PanelContainer = PanelContainer.new()
var _news_name: Label = make_text(24)
var _news_reason: Label = make_text(14)
## 結果を見せている間は隠すもの
var _playing: Control = Control.new()
var _scores: GridContainer = GridContainer.new()
var _score_key: String = ""
var _life: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_playing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_playing.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_playing)
	aim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_playing.add_child(aim)
	hurt_from.set_anchors_preset(Control.PRESET_FULL_RECT)
	_playing.add_child(hurt_from)
	kill_mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_playing.add_child(kill_mark)
	absorb_note.set_anchors_preset(Control.PRESET_FULL_RECT)
	_playing.add_child(absorb_note)
	# 場所は画面に対する割合(左, 上, 右, 下)と、そこからのずれ(同じ順)で決める
	_place(_hit, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-100, -24, 100, 40))
	_hit.add_theme_constant_override("line_spacing", -2) # 2行が、撃破の行の上端(KILL_TOP)までに収まるようにする
	_place(_seen, Vector4(0, ALERT_TOP, 1, ALERT_TOP), Vector4.ZERO)
	_place(_scope_text, Vector4(0, SCOPE_TEXT_TOP, 1, SCOPE_TEXT_TOP), Vector4.ZERO)
	_place(_guard, Vector4(0, 0.5, 1, 0.5), Vector4(0, 22, 0, 44)) # 照準の少し下。上は、低い窓で、位置を見られた知らせに重なる
	_place(_dead, Vector4(0, 0.4, 1, 0.4), Vector4(0, 0, 0, 40))
	_place(_left_corner, Vector4(0, 1, 0, 1), Vector4.ZERO)
	_place(_right_corner, Vector4(1, 1, 1, 1), Vector4.ZERO)
	# 能力のアイコンは弾数の左に並べる
	_place(_abilities, Vector4(1, 1, 1, 1), Vector4(-136, -28, -136, -28))
	_abilities.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_abilities.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_abilities.add_theme_constant_override("separation", 10)
	_skill_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skill_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_abilities.add_child(_skill_name)
	_icons.add_theme_constant_override("separation", 10)
	_icons.alignment = BoxContainer.ALIGNMENT_END
	_icons.add_child(_skill)
	_icons.add_child(_blink)
	_abilities.add_child(_icons)
	_place(_ammo_box, Vector4(1, 1, 1, 1), Vector4(-24, -20, -24, -20))
	_ammo_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_ammo_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_ammo_box.add_theme_constant_override("separation", 0)
	_reloading.text = "リロード中…"
	for line: Label in [_ammo, _reloading]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_ammo_box.add_child(line)
	_place(_health, Vector4(0, 1, 0, 1), Vector4(24, -78, 244, -32), HORIZONTAL_ALIGNMENT_LEFT)
	_place(_heal, Vector4(0, 1, 0, 1), Vector4(24, -74, 244, -32), HORIZONTAL_ALIGNMENT_RIGHT)
	_heal.visible = false
	_place(_health_bar, Vector4(0, 1, 0, 1), Vector4(24, -28, 244, -20))
	for node: Control in [_health, _heal, _health_bar]:
		node.reparent(_left_corner, false)
	for node: Control in [_abilities, _ammo_box]:
		node.reparent(_right_corner, false)
	_place(_feed, Vector4(0, 0, 0, 0), Vector4(16, 44, 16, 44), HORIZONTAL_ALIGNMENT_LEFT)
	_place(_room, Vector4.ZERO, Vector4(16, 12, 16, 12), HORIZONTAL_ALIGNMENT_LEFT)
	_place(_notice, Vector4(0, 0.18, 1, 0.18), Vector4.ZERO)
	_place(_unheld, Vector4(0, 0.72, 1, 0.72), Vector4.ZERO)
	_unheld.text = "視点を動かすには、ゲーム画面をクリックしてください。"
	_unheld.visible = false
	_place(_kills, Vector4(0, 0.5, 1, 0.5), Vector4(0, KILL_TOP, 0, KILL_TOP))
	_place(_scores, Vector4(1, 0, 1, 0), Vector4(-16, SCORE_TOP, -16, SCORE_TOP))
	_place(_clock, Vector4(0, 0, 1, 0), Vector4(0, 8, 0, 8))
	_place(_tuned, Vector4(0, 0, 1, 0), Vector4(0, 34, 0, 34))
	_tuned.text = "デバッグの値で遊んでいます"
	_place(_news, Vector4(0.5, 0, 0.5, 0), Vector4(0, 56, 0, 56))
	_news.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_news.visible = false
	_news.add_theme_stylebox_override("panel", RoundVote.news_style())
	var lines: VBoxContainer = VBoxContainer.new()
	lines.add_theme_constant_override("separation", 0)
	_news.add_child(lines)
	for line: Label in [_news_name, _news_reason]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lines.add_child(line)
	_playing.add_child(select)
	add_child(_result)
	ballot.visible = false
	add_child(ballot)
	_unheld.reparent(self, false) # ラウンドの結果を見せている間も、上に重ねて出す
	for number: Label in [_health, _ammo, _clock]:
		Metal.polish(number)
	_health_bar.show_percentage = false
	_health_bar.add_theme_stylebox_override("background", Metal.block(MenuLook.WELL, MenuLook.OFF_TEXT, 1.0))
	_health_bar.add_theme_stylebox_override("fill", Metal.block(MenuLook.LIT, MenuLook.LIT_SIDE, 1.0))
	_kills.add_theme_constant_override("separation", 0)
	resized.connect(_fit_height)
	_scores.columns = SCORE_COLUMNS
	_scores.grow_horizontal = Control.GROW_DIRECTION_BEGIN


func _place(node: Control, anchors: Vector4, offsets: Vector4, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.anchor_left = anchors.x
	node.anchor_top = anchors.y
	node.anchor_right = anchors.z
	node.anchor_bottom = anchors.w
	node.offset_left = offsets.x
	node.offset_top = offsets.y
	node.offset_right = offsets.z
	node.offset_bottom = offsets.w
	if node is Label:
		(node as Label).horizontal_alignment = align
	_playing.add_child(node)


## label を渡すと、新しく作らずにその見た目を整える。
static func make_text(font_size: int, rgb: int = MenuLook.TEXT, label: Label = Label.new()) -> Label:
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.7))
	_tint(label, rgb)
	return label


static func _tint(label: Label, rgb: int) -> void:
	label.add_theme_color_override("font_color", Shapes.color(rgb))


## 表の1マス。自分の行は、明るい帯に暗い文字で見せる。gap はマスの間で、帯がつながるように両側へ半分ずつ広げる。
static func make_cell(font_size: int, mine: bool, label: Label = Label.new()) -> Label:
	var cell: Label = make_text(font_size, MenuLook.DARK_TEXT if mine else MenuLook.TEXT, label)
	if mine:
		cell.add_theme_constant_override("outline_size", 0)
		cell.add_theme_stylebox_override("normal", StyleBoxFlat.new())
	return cell


static func fit_cell(cell: Label, font_size: int, gap: int) -> void:
	cell.add_theme_font_size_override("font_size", font_size)
	if cell.has_theme_stylebox_override("normal"):
		var band: StyleBoxFlat = cell.get_theme_stylebox("normal")
		band.bg_color = Shapes.color(MenuLook.LIT, 0.9)
		band.anti_aliasing = false
		band.expand_margin_left = ceilf(gap / 2.0)
		band.expand_margin_right = floorf(gap / 2.0)


## 知らせの行の高さ。下の hurt_from の弧との間に、もう1行ぶん空ける。
static func alert_row(screen_height: float) -> float:
	return minf(24.0, screen_height * 0.05)


## 低い画面でも、撃破の行・吸収の知らせ・スコープの文字、知らせと撃たれた向き、得点表・倒された表示と能力のアイコンが重ならないようにする。
func _fit_height() -> void:
	var row: float = alert_row(size.y)
	_seen.add_theme_font_size_override("font_size", _scaled(18, 0.0375))
	_seen.offset_top = (row - _seen.get_minimum_size().y) / 2.0 # 行の真ん中に置く
	_seen.offset_bottom = _seen.offset_top
	_fit_scores()
	_scope_text.add_theme_font_size_override("font_size", _scaled(16, SCOPE_TEXT_SIZE))
	_dead.add_theme_font_size_override("font_size", _scaled(26, 0.06))
	_dead.offset_bottom = 0.0
	_kills.offset_bottom = _kills.offset_top # 前の大きさが残らないようにする
	# 照準の下に、撃破の行・吸収の知らせ・スコープの文字の順に積む。撃破の行は、出ていなくても場所を空けておく
	var line_height: float = get_theme_default_font().get_height(_kill_size())
	var absorb_bottom: float = absorb_note.fit(size.y / 2.0 + KILL_TOP + KILL_LINES * ceilf(line_height), size.y)
	_scope_text.offset_top = maxf(0.0, absorb_bottom - size.y * SCOPE_TEXT_TOP)
	_scope_text.offset_bottom = _scope_text.offset_top # 前の大きさが残らないよう、文字の高さまで縮める
	for line: Label in _kills.get_children():
		line.add_theme_font_size_override("font_size", _kill_size())
	_fit_corners(absorb_bottom, size.y * SCOPE_TEXT_TOP + _scope_text.offset_top + _scope_text.get_minimum_size().y)


## 照準の下の文字が下の隅の高さまで届く低い画面では、幅が足りなければ、隅に並ぶものを縮めて横に重ならないようにする。
func _fit_corners(absorb_bottom: float, scope_bottom: float) -> void:
	var room: float = INF
	if absorb_bottom > size.y - CORNER_HEIGHT:
		room = size.x / 2.0 - maxf(KILL_HALF * _kill_size(), ABSORB_HALF * AbsorbNote.font_size(size.y))
	if scope_bottom > size.y - CORNER_HEIGHT:
		room = minf(room, size.x / 2.0 - SCOPE_HALF * _scaled(16, SCOPE_TEXT_SIZE))
	var shrink: float = minf(1.0, room / CORNER_WIDTH)
	_abilities.vertical = shrink < CORNER_LEAST
	if _abilities.vertical:
		shrink = clampf(room / CORNER_STACKED, 0.3, STACKED_MOST)
	_abilities.add_theme_constant_override("separation", 0 if _abilities.vertical else 10)
	_abilities.offset_left = _abilities.offset_right # 前の大きさが残らないようにする
	_abilities.offset_top = _abilities.offset_bottom
	_left_corner.scale = Vector2(shrink, shrink)
	_right_corner.scale = _left_corner.scale


## 画面の高さに対する割合で決めた文字の大きさ。largest より大きくはしない。
func _scaled(largest: int, share: float) -> int:
	return clampi(floori(size.y * share), 1, largest)


## 見出し2行と全員分(満員で7人)が、能力のアイコンの上に収まる大きさにする。残り時間の横に入らない狭い窓では、その下に置く。
func _fit_scores() -> void:
	_size_scores(SCORE_TOP)
	_clock.add_theme_font_size_override("font_size", _scaled(18, 0.045))
	if _clock.get_minimum_size().x > _clock_room():
		_size_scores((_tuned.offset_top + _tuned.get_minimum_size().y) if _tuned.visible else (_clock.offset_top + _clock.get_minimum_size().y))
	_clock.offset_bottom = _clock.offset_top # 前の大きさが残らないようにする
	_fit_feed()


func _size_scores(top: float) -> void:
	_scores.offset_top = top
	var row: float = minf(22.0, (size.y - 88.0 - top) / maxf(9.0, _scores.get_child_count() / float(SCORE_COLUMNS)))
	var font_size: int = clampi(floori(row * 0.65), 1, _top_size())
	_scores.add_theme_constant_override("h_separation", floori(font_size * SCORE_GAP))
	for cell: Label in _scores.get_children():
		fit_cell(cell, font_size, floori(font_size * SCORE_GAP))
	if _scores.get_child_count() > 0:
		_scores.add_theme_constant_override("v_separation", maxi(0, floori(row - (_scores.get_child(0) as Label).get_minimum_size().y)))
	_scores.offset_left = _scores.offset_right # 前の大きさが残らないようにする
	_scores.offset_bottom = _scores.offset_top


## 残り時間は中央に置くので、右上の表に届かずに使える幅は、両側が同じだけ減る。
func _clock_room() -> float:
	return size.x + 2.0 * (_scores.offset_right - _scores_width() - CLOCK_GAP)


## 左上の記録は、長い名前が並んで右上の表に届くときだけ、手前で折り返す。
func _fit_feed() -> void:
	_feed.tell(_told) # 前の幅で入れた改行を除く
	var font_size: int = _top_size()
	_feed.add_theme_font_size_override("font_size", font_size)
	var wide: float = ceilf(_feed.get_theme_font("font").get_multiline_string_size(_feed.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x) + 1.0
	var room: float = size.x + _scores.offset_right - _scores_width() - CLOCK_GAP - _feed.offset_left
	_feed.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY if wide > room else TextServer.AUTOWRAP_OFF
	_feed.offset_right = _feed.offset_left + minf(wide, room)
	if wide > room:
		_feed.keep_names()
	_feed.offset_bottom = _feed.offset_top # 前の大きさが残らないようにする


## 表の幅。結果の間は表が隠れていて、入れ物に聞くと、窓の大きさが変わる前の幅が返るので、欄から求める。
func _scores_width() -> float:
	var widths: PackedFloat64Array = PackedFloat64Array()
	widths.resize(_scores.columns)
	for cell: Label in _scores.get_children():
		var column: int = cell.get_index() % _scores.columns
		widths[column] = maxf(widths[column], cell.get_minimum_size().x)
	var total: float = (_scores.columns - 1) * _scores.get_theme_constant("h_separation")
	for width: float in widths:
		total += width
	return total


func _top_size() -> int:
	return clampi(floori(size.x * TOP_TEXT_WIDTH), 1, 13)


func _kill_size() -> int:
	return _scaled(18, KILL_SIZE)


## 新しい試合の前に、前の試合の表示を消す。
func reset() -> void:
	_hit_left = 0.0
	_heal_left = 0.0
	_seen_left = 0.0
	aim.hurt = 0.0
	hurt_from.clear()
	kill_mark.clear()
	absorb_note.clear()
	_skill.reset()
	select.close()
	_blink.reset()
	_killer = ""
	_told = []
	_feed.tell([])
	_notice.text = ""
	for line: Node in _kills.get_children():
		line.queue_free()


## hits は、同時に出た弾のうち当たった数。2発以上なら、減らした体力の横に出す。下は、撃破の行に重なる。
func flash_hit(head: bool, amount: int, hits: int = 1) -> void:
	_hit_left = 1.0
	_hit.text = "×\n%d" % amount + ("　%d発" % hits if hits > 1 else "")
	_tint(_hit, 0xff7a5c if head else 0xffffff)


## 体を吸収した。healed は、実際に戻った体力。弾はいつも満タンになる。
func show_absorb(healed: int) -> void:
	absorb_note.strike(healed)
	_heal_left = HEAL_SECONDS
	_heal.text = "+%d" % healed if healed > 0 else ""


func flash_hurt() -> void:
	aim.hurt = 1.0


## 位置を見られた警告。自分のサーチの結果は影だけで見せ、文字は出さない。
func alert_seen() -> void:
	_seen_left = ALERT_SECONDS
	_seen.text = "位置を見られました"


## code が空なら、1人遊びなので出さない。
func show_room(code: String) -> void:
	_room.text = "" if code.is_empty() else "招待コード " + code


func show_notice(text: String) -> void:
	_notice.text = text


## マウスが固定されておらず、視点を動かせないことを知らせる。
func show_unheld(shown: bool) -> void:
	_unheld.visible = shown and not ballot.visible # 投票は、固定していなくてもクリックでできる


## 自分が倒した相手。新しいものを下に足し、3人まで積む。
func add_kill(target_name: String, look: SkinLook = null) -> void:
	var line: FaceLabel = make_text(_kill_size(), MenuLook.TEXT, FaceLabel.new())
	line.tell([look, "%s を撃破" % target_name])
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kills.add_child(line)
	while _kills.get_child_count() > KILL_LINES:
		var oldest: Node = _kills.get_child(0)
		_kills.remove_child(oldest)
		oldest.queue_free()
	var fade: Tween = line.create_tween()
	fade.tween_interval(KILL_SECONDS * 0.8)
	fade.tween_property(line, "modulate:a", 0.0, KILL_SECONDS * 0.2)
	fade.tween_callback(line.queue_free)


## 自分を倒した相手。復活を待つ間の表示に出る。
func set_killer(killer_name: String, look: SkinLook = null) -> void:
	_killer = killer_name
	_killer_look = look


## spread は弾が散る範囲の半径(画面の長さ)。
func show_play(play: Play, spread: float, dt: float) -> void:
	var latest: Snapshot = play.buffer.latest()
	var me: Snapshot.PlayerView = latest.find(play.session.my_id)
	_hit_left = maxf(0.0, _hit_left - dt * 5.0)
	_hit.modulate.a = _hit_left
	_seen_left = maxf(0.0, _seen_left - dt)
	_seen.visible = _seen_left > 0.0
	var told: Array = play.kill_log.parts()
	if told != _told:
		_told = told
		_fit_feed()
	_show_skill(play, dt)
	_blink.show_state(Ability.blink(play.alive, play.body.blink_wait), dt)
	if play.life != _life: # 復活したら、前の命で撃たれた向きは消す
		_life = play.life
		hurt_from.clear()
	hurt_from.faint = not me.alive
	kill_mark.update(dt)
	absorb_note.update(dt)
	hurt_from.update(PackedFloat64Array([play.body.x, play.body.eye_height(), play.body.z]), play.yaw, dt)
	_health.text = "体力 %d" % me.hp
	_heal_left = maxf(0.0, _heal_left - dt) if me.alive else 0.0
	_heal.visible = _heal_left > 0.0
	_heal.modulate.a = minf(1.0, _heal_left / 0.5) # 終わりの0.5秒で薄くなる
	_health_bar.max_value = Rules.MAX_HP
	_health_bar.value = me.hp
	if _tuned.visible != Tuning.is_changed():
		_tuned.visible = Tuning.is_changed()
		_fit_scores()
	_ammo.text = "%d / %d" % [play.weapon.ammo, Rules.MAGAZINE]
	_ammo.self_modulate = Shapes.color(CorpseFigure.COLOR) if absorb_note.is_shown() else Color.WHITE # 吸収で満タンになった
	_reloading.visible = play.weapon.reloading
	if not _reloading.visible:
		_ammo_box.offset_top = _ammo_box.offset_bottom # 広げた高さを戻す
	aim.alive = me.alive
	aim.scoped = play.alive and play.controls.scoping
	aim.spread = spread
	aim.hurt = maxf(0.0, aim.hurt - dt * 2.0)
	aim.guarded = me.guard > 0.0
	aim.queue_redraw()
	_scope_text.visible = aim.scoped
	_scope_text.text = "リロード中…" if play.weapon.reloading else "全弾 ×%d" % play.weapon.ammo
	_guard.visible = me.guard > 0.0
	_guard.text = "無敵 %d" % ceili(me.guard)
	_dead.visible = not me.alive
	if me.alive:
		_killer = "" # 次に倒されたとき、前の相手の名前を出さない
	else:
		var way: String = "スペースでリスポーン(%d秒後に自動)" if play.session.can_respawn else "%d秒後にリスポーンします"
		_dead.tell([null if _killer.is_empty() else _killer_look, "%s倒されました\n%s" % ["" if _killer.is_empty() else _killer + " に", way % ceili(me.respawn_in)]])
	_show_round(latest, me.id)


## 選んでいるスキル。体を吸収して待ち時間が消えたら、効果が残っていても、使えることを先に見せる。
func _show_skill(play: Play, dt: float) -> void:
	if _skill.skill != play.skill:
		_skill.skill = play.skill
		_skill.reset() # 替えただけで、使えるようになった光を出さない
	var effect: float = 0.0
	if play.skill_wait > 0.0:
		match play.skill:
			Skill.Kind.SCAN:
				effect = 0.0 if play.shown_marks().is_empty() else play.scan_left # 影がなければ効果中にしない
			Skill.Kind.GRAPPLE:
				effect = play.body.grapple.left if play.body.grapple.pulling else 0.0
			Skill.Kind.SHIELD:
				effect = play.shield_left
			Skill.Kind.BOOST:
				effect = play.body.boost_left
	var now: Ability = Ability.skill(play.alive, play.skill_wait, Skill.interval(play.cooling), effect, Skill.effect_time(play.skill))
	var missing: bool = play.skill == Skill.Kind.SWAP and now.state == Ability.State.READY and play.swap_target() == null
	if missing:
		now.state = Ability.State.OFF
	if missing != _no_target:
		_no_target = missing
		_skill.reset() # 分身が画面に出入りするたびに光らせない
	_skill.show_state(now, dt)
	var note: String = "Tab で変更" if not missing else "分身なしのルールです" if Clone.LIMIT == 0 else "分身が画面にいません" if play.has_clone() else "分身がいません"
	_skill_name.text = "%s\n%s" % [SkillArt.NAMES[play.skill], note]
	aim.warped = 1.0 if play.body.warp > _warp else maxf(0.0, aim.warped - dt * 2.5)
	_warp = play.body.warp
	aim.in_reach = play.skill == Skill.Kind.GRAPPLE and play.skill_wait <= 0.0 and not Grapple.aim(play.body, play.yaw, play.pitch).is_empty()
	if select.visible:
		select.show_state(play.skill, play.skill_wait)


static func time_text(seconds: int) -> String:
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _show_round(latest: Snapshot, my_id: int) -> void:
	var clock: RoundClock = latest.clock
	_playing.visible = not clock.resting
	_result.visible = clock.resting and not clock.voting
	ballot.visible = clock.voting
	_news.visible = clock.news_left > 0.0
	if clock.voting:
		ballot.show_vote(latest, my_id)
		return
	if clock.resting:
		_result.show_result(latest, my_id)
		return
	if _news.visible:
		_news_name.text = "マップ: %s" % Arena.name_of(latest.map)
		_news_reason.text = RoundVote.reason(latest)
	var left: int = ceili(clock.left)
	var text: String = "ラウンド %d　残り %s" % [clock.number, time_text(left)]
	if text != _clock.text:
		_clock.text = text
		_fit_scores()
	_tint(_clock, WARM_COLOR if left <= HURRY_SECONDS else MenuLook.TEXT)
	_show_scores(latest.players, my_id)


## ラウンドの順位で並べ、ラウンドと全体の、ポイントと「撃破 / 被撃破」を出す。懸賞金がかかっている人のポイントには印を付ける。
func _show_scores(players: Array[Snapshot.PlayerView], my_id: int) -> void:
	var sorted: Array[Snapshot.PlayerView] = Ranking.by_round(players)
	var cells: PackedStringArray = PackedStringArray(["", "ラウンド", "", "合計", "", "", "ポイント", "撃破 / 被撃破", "ポイント", "撃破 / 被撃破"])
	for p: Snapshot.PlayerView in sorted:
		cells.append_array(PackedStringArray([p.name, Points.text(p.round_points()), "%d / %d" % [p.kills, p.deaths], Points.text(p.total_points()), "%d / %d" % [p.total_kills, p.total_deaths]]))
	var wanted: int = Bounty.shown(players)
	var key: String = "\n".join(cells) + str(sorted.map(func(p: Snapshot.PlayerView) -> Array: return [p.skin, p.tint, p.id == wanted]))
	if key == _score_key: # 変わったときだけ作り直す
		return
	_score_key = key
	for cell: Node in _scores.get_children():
		_scores.remove_child(cell)
		cell.queue_free()
	for i: int in cells.size():
		var row: int = floori(i / float(SCORE_COLUMNS))
		var named: bool = row > 1 and i % SCORE_COLUMNS == 0
		var cell: Label = make_cell(13, row > 1 and sorted[row - 2].id == my_id, FaceLabel.new() if named else Label.new())
		if named:
			(cell as FaceLabel).tell([SkinLook.seen(sorted[row - 2]), cells[i]])
		else:
			cell.text = cells[i]
		if i % SCORE_COLUMNS != 0:
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if row > 1 and i % SCORE_COLUMNS == 1 and sorted[row - 2].id == wanted:
			cell.add_child(BountyMark.new(wanted == my_id))
		_scores.add_child(cell)
	_fit_scores()

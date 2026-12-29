class_name Hud
extends Control
## 試合中の文字と照準の表示。

const READY_COLOR: int = 0x7ae8ff
const WAITING_COLOR: int = 0x8a97ae
const WARM_COLOR: int = 0xffd27a
const KILL_LINES: int = 3
## 画面の高さに対する割合。低い画面では文字を縮め、スコープの文字の下に撃破の行がすべて収まるようにする
const SCOPE_TEXT_TOP: float = 0.78
const SCOPE_TEXT_SIZE: float = 0.043
const KILL_SIZE: float = 0.028
const KILL_BOTTOM: float = 0.025
const KILL_SECONDS: float = 2.5
const ALERT_SECONDS: float = 2.0

var aim: AimOverlay = AimOverlay.new()
var _hit: Label = _text(24)
var _hit_left: float = 0.0
var _seen: Label = _text(18, 0xff8a6b)
var _seen_left: float = 0.0
var _found: Label = _text(18, READY_COLOR)
var _found_left: float = 0.0
var _scan: Label = _text(14)
var _blink: Label = _text(14)
var _health: Label = _text(30)
var _health_bar: ProgressBar = ProgressBar.new()
var _ammo: Label = _text(30)
var _scope_text: Label = _text(16, READY_COLOR)
## 復活後の無敵の残り秒
var _guard: Label = _text(14, READY_COLOR)
var _dead: Label = _text(26)
var _killer: String = ""
## 誰が誰を倒したかの記録
var _feed: Label = _text(13)
var _room: Label = _text(14)
## 通信のようす
var _notice: Label = _text(18, WARM_COLOR)
var _kills: VBoxContainer = VBoxContainer.new()
var _scores: GridContainer = GridContainer.new()
var _score_key: String = ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	aim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(aim)
	# 場所は画面に対する割合(左, 上, 右, 下)と、そこからのずれ(同じ順)で決める
	_place(_hit, Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-100, -24, 100, 40))
	_place(_seen, Vector4(0, 0.27, 1, 0.27), Vector4(0, 0, 0, 26))
	_place(_found, Vector4(0, 0.27, 1, 0.27), Vector4(0, 26, 0, 52))
	_place(_scope_text, Vector4(0, SCOPE_TEXT_TOP, 1, SCOPE_TEXT_TOP), Vector4.ZERO)
	_place(_guard, Vector4(0, 0.5, 1, 0.5), Vector4(0, 22, 0, 44)) # 照準の少し下。上は、低い窓でサーチの知らせに重なる
	_place(_dead, Vector4(0, 0.4, 1, 0.4), Vector4(0, 0, 0, 40))
	_place(_scan, Vector4(1, 1, 1, 1), Vector4(-224, -134, -24, -112), HORIZONTAL_ALIGNMENT_RIGHT)
	_place(_blink, Vector4(1, 1, 1, 1), Vector4(-224, -110, -24, -88), HORIZONTAL_ALIGNMENT_RIGHT)
	_place(_ammo, Vector4(1, 1, 1, 1), Vector4(-324, -66, -24, -20), HORIZONTAL_ALIGNMENT_RIGHT)
	_place(_health, Vector4(0, 1, 0, 1), Vector4(24, -78, 244, -32), HORIZONTAL_ALIGNMENT_LEFT)
	_place(_health_bar, Vector4(0, 1, 0, 1), Vector4(24, -28, 244, -20))
	_place(_feed, Vector4(0, 0, 0, 0), Vector4(16, 44, 16, 44), HORIZONTAL_ALIGNMENT_LEFT)
	_place(_room, Vector4.ZERO, Vector4(16, 12, 16, 12), HORIZONTAL_ALIGNMENT_LEFT)
	_place(_notice, Vector4(0, 0.18, 1, 0.18), Vector4.ZERO)
	_place(_kills, Vector4(0, 1, 1, 1), Vector4.ZERO)
	_place(_scores, Vector4(1, 0, 1, 0), Vector4(-16, 12, -16, 12))
	_health_bar.show_percentage = false
	_health_bar.max_value = Rules.MAX_HP
	_health_bar.add_theme_stylebox_override("background", _bar_style(Color(0.0, 0.0, 0.0, 0.5)))
	_health_bar.add_theme_stylebox_override("fill", _bar_style(Shapes.color(0x5fd17a)))
	_kills.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_kills.add_theme_constant_override("separation", 0)
	resized.connect(_fit_height)
	_scores.columns = 3
	_scores.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_scores.add_theme_constant_override("h_separation", 16)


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
	add_child(node)


static func _text(font_size: int, rgb: int = 0xeef2f8) -> Label:
	var label: Label = Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.7))
	_tint(label, rgb)
	return label


static func _tint(label: Label, rgb: int) -> void:
	label.add_theme_color_override("font_color", Shapes.color(rgb))


static func _bar_style(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	return style


## 低い画面でも、スコープの文字と撃破の行が重ならないようにする。
func _fit_height() -> void:
	_scope_text.add_theme_font_size_override("font_size", _scaled(16, SCOPE_TEXT_SIZE))
	_scope_text.offset_bottom = 0.0 # 前の大きさが残らないよう、文字の高さまで縮める
	_kills.offset_bottom = -minf(20.0, size.y * KILL_BOTTOM)
	_kills.offset_top = _kills.offset_bottom
	for line: Label in _kills.get_children():
		line.add_theme_font_size_override("font_size", _kill_size())


## 画面の高さに対する割合で決めた文字の大きさ。largest より大きくはしない。
func _scaled(largest: int, share: float) -> int:
	return clampi(floori(size.y * share), 1, largest)


func _kill_size() -> int:
	return _scaled(18, KILL_SIZE)


## 新しい試合の前に、前の試合の表示を消す。
func reset() -> void:
	_hit_left = 0.0
	_seen_left = 0.0
	_found_left = 0.0
	aim.hurt = 0.0
	_killer = ""
	_feed.text = ""
	_notice.text = ""
	for line: Node in _kills.get_children():
		line.queue_free()


func flash_hit(head: bool, amount: int) -> void:
	_hit_left = 1.0
	_hit.text = "×\n%d" % amount
	_tint(_hit, 0xff7a5c if head else 0xffffff)


func flash_hurt() -> void:
	aim.hurt = 1.0


## 見られた警告と自分の結果は別の行なので、同時に届いても両方読める。
func alert_seen() -> void:
	_seen_left = ALERT_SECONDS
	_seen.text = "位置を見られました"


func alert_found(text: String) -> void:
	_found_left = ALERT_SECONDS
	_found.text = text


## code が空なら、1人遊びなので出さない。
func show_room(code: String) -> void:
	_room.text = "" if code.is_empty() else "招待コード " + code


func show_notice(text: String) -> void:
	_notice.text = text


## 自分が倒した相手。新しいものを下に足し、3人まで積む。
func add_kill(target_name: String) -> void:
	var line: Label = _text(_kill_size(), 0xff9a7a)
	line.text = "%s を撃破" % target_name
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
func set_killer(killer_name: String) -> void:
	_killer = killer_name


## spread は弾が散る範囲の半径(画面の長さ)。
func show_play(play: Play, spread: float, dt: float) -> void:
	var latest: Snapshot = play.buffer.latest()
	var me: Snapshot.PlayerView = latest.find(play.session.my_id)
	_hit_left = maxf(0.0, _hit_left - dt * 5.0)
	_hit.modulate.a = _hit_left
	_seen_left = maxf(0.0, _seen_left - dt)
	_seen.visible = _seen_left > 0.0
	_found_left = maxf(0.0, _found_left - dt)
	_found.visible = _found_left > 0.0
	_feed.text = "\n".join(play.kill_log.texts())
	_show_wait(_scan, "サーチ(E)", play.scan_wait)
	_show_wait(_blink, "ブリンク", play.body.blink_wait)
	_health.text = "体力 %d" % me.hp
	_health_bar.value = me.hp
	_ammo.text = "リロード中…" if play.weapon.reloading else "%d / %d" % [play.weapon.ammo, Rules.MAGAZINE]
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
		_dead.text = "%s倒されました。%d秒後に復活します。" % ["" if _killer.is_empty() else _killer + " に", ceili(me.respawn_in)]
	_show_scores(latest.players, me.id)


func _show_wait(label: Label, title: String, wait: float) -> void:
	label.text = "%s %.1f" % [title, wait] if wait > 0.0 else title + " OK"
	_tint(label, WAITING_COLOR if wait > 0.0 else READY_COLOR)


func _show_scores(players: Array[Snapshot.PlayerView], my_id: int) -> void:
	var sorted: Array[Snapshot.PlayerView] = players.duplicate()
	sorted.sort_custom(func(a: Snapshot.PlayerView, b: Snapshot.PlayerView) -> bool:
		if a.kills != b.kills:
			return a.kills > b.kills
		return a.deaths < b.deaths if a.deaths != b.deaths else a.id < b.id)
	var cells: PackedStringArray = PackedStringArray(["名前", "撃破", "被撃破"])
	for p: Snapshot.PlayerView in sorted:
		cells.append_array(PackedStringArray([p.name, str(p.kills), str(p.deaths)]))
	var key: String = "\n".join(cells)
	if key == _score_key: # 変わったときだけ作り直す
		return
	_score_key = key
	for cell: Node in _scores.get_children():
		_scores.remove_child(cell)
		cell.queue_free()
	for i: int in cells.size():
		var row: int = floori(i / 3.0)
		var cell: Label = _text(13, WARM_COLOR if row > 0 and sorted[row - 1].id == my_id else 0xeef2f8)
		cell.text = cells[i]
		if i % 3 != 0:
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_scores.add_child(cell)

class_name RoundResult
extends Control
## ラウンドの後に出す結果。ラウンドの順位と、全体の順位を左右に並べる。

const COLUMNS: int = 5

var _title: Label = Hud.make_text(24)
var _next: Label = Hud.make_text(16)
var _round_name: Label = Hud.make_text(16, MenuLook.SOFT)
var _total_name: Label = Hud.make_text(16, MenuLook.SOFT)
var _round_table: GridContainer = GridContainer.new()
var _total_table: GridContainer = GridContainer.new()
var _box: VBoxContainer = VBoxContainer.new()
var _sides: HBoxContainer = HBoxContainer.new()
## 表に出している文字。変わったときだけ作り直す
var _key: String = ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var shade: ColorRect = ColorRect.new()
	shade.color = Shapes.color(MenuLook.BACK, 0.78)
	var center: CenterContainer = CenterContainer.new()
	for cover: Control in [shade, center]:
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cover.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(cover)
	var plate: PanelContainer = PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wall: StyleBoxTexture = Metal.wall(MenuLook.PANE, 0.96, 1.0, 24.0) # 板は表の外へ広げて描くだけで、表の大きさは変えない
	wall.set_content_margin_all(0.0)
	plate.add_theme_stylebox_override("panel", wall)
	center.add_child(plate)
	plate.add_child(_box)
	Metal.polish(_title, true)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override("separation", 0)
	_box.add_child(_title)
	_box.add_child(_next)
	_box.add_child(_sides)
	_sides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_round_name.text = "ラウンドの順位"
	_total_name.text = "全体の順位"
	for label: Label in [_title, _next, _round_name, _total_name]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for side: Array in [[_round_name, _round_table], [_total_name, _total_table]]:
		var column: VBoxContainer = VBoxContainer.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 0)
		column.add_child(side[0])
		column.add_child(side[1])
		(side[1] as GridContainer).mouse_filter = Control.MOUSE_FILTER_IGNORE
		(side[1] as GridContainer).columns = COLUMNS
		_sides.add_child(column)
	resized.connect(_fit)


func show_result(snapshot: Snapshot, my_id: int) -> void:
	_title.text = "ラウンド %d の結果" % snapshot.clock.number
	_next.text = ("次のマップの投票まで %d秒" if MapVote.FIXED == 0 else "次のラウンドまで %d秒") % ceili(snapshot.clock.left)
	var by_round: PackedStringArray = PackedStringArray()
	var by_total: PackedStringArray = PackedStringArray()
	var round_ids: Array[int] = []
	var total_ids: Array[int] = []
	for p: Snapshot.PlayerView in Ranking.by_round(snapshot.players):
		round_ids.append(p.id)
		by_round.append_array(PackedStringArray([str(round_ids.size()), p.name, Points.text(p.round_points()), str(p.kills), str(p.deaths)]))
	for p: Snapshot.PlayerView in Ranking.by_total(snapshot.players):
		total_ids.append(p.id)
		by_total.append_array(PackedStringArray([str(total_ids.size()), p.name, Points.text(p.total_points()), str(p.total_kills), str(p.total_deaths)]))
	var round_looks: Array = round_ids.map(func(id: int) -> SkinLook: return SkinLook.seen(snapshot.find(id)))
	var total_looks: Array = total_ids.map(func(id: int) -> SkinLook: return SkinLook.seen(snapshot.find(id)))
	var key: String = "\n".join(by_round) + "\n\n" + "\n".join(by_total) + str(round_looks.map(func(look: SkinLook) -> Array: return [look.skin, look.tint]))
	if key == _key:
		return
	_key = key
	_fill(_round_table, by_round, round_ids.find(my_id), round_looks)
	_fill(_total_table, by_total, total_ids.find(my_id), total_looks)
	_fit()


## mine は、自分の行(0 から)。looks は、行ごとの見た目。
static func _fill(table: GridContainer, cells: PackedStringArray, mine: int, looks: Array) -> void:
	for cell: Node in table.get_children():
		table.remove_child(cell)
		cell.queue_free()
	var shown: PackedStringArray = PackedStringArray(["順位", "名前", "ポイント", "撃破", "被撃破"]) + cells
	for i: int in shown.size():
		var row: int = floori(i / float(COLUMNS)) - 1
		var named: bool = row >= 0 and i % COLUMNS == 1
		var cell: Label = Hud.make_cell(16, row == mine, FaceLabel.new() if named else Label.new())
		if named:
			(cell as FaceLabel).tell([looks[row], shown[i]])
		else:
			cell.text = shown[i]
		if i % COLUMNS != 1:
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		table.add_child(cell)


## 満員の7人でも、低い窓と狭い窓の中に収まる大きさにする。
func _fit() -> void:
	var lines: float = maxf(12.0, _round_table.get_child_count() / float(COLUMNS)) + 5.0
	var font_size: int = clampi(floori(minf(size.y / lines / 1.5, size.x / 62.0)), 1, 16)
	_title.add_theme_font_size_override("font_size", floori(font_size * 1.5))
	for label: Label in [_next, _round_name, _total_name]:
		label.add_theme_font_size_override("font_size", font_size)
	for table: GridContainer in [_round_table, _total_table]:
		table.add_theme_constant_override("h_separation", font_size)
		table.add_theme_constant_override("v_separation", 0)
		for cell: Label in table.get_children():
			Hud.fit_cell(cell, font_size, font_size)
	_sides.add_theme_constant_override("separation", font_size * 3)

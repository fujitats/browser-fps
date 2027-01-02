class_name MenuLook
extends RefCounted
## タイトルと一時停止の画面の見た目。土台と見出しは無彩色の磨いた金属、押すものは平らな面にし、選んでいるものには、白と黒の二重の縁を付ける。
## 試合中の文字や表も、色はここから取る。色を付けるのは、敵・危険・回復・無敵のように、試合の中で意味のあるものだけ。光の当たり方は Metal が決める。
## 大きさは 1280×720 の窓での値に倍率を掛けて決めるので、大きな窓でも文字がぼやけない。

const BACK: int = 0x121212
const PANE: int = 0x1f1f1f
## 押すものの平らな面と細い縁、押せないときの面
const BLOCK: int = 0x3d3d3d
const BLOCK_EDGE: int = 0x767676
const BLOCK_SIDE: int = 0x262626
## 主なボタンと、選んでいるもの。明るい面
const LIT: int = 0xececec
const LIT_SIDE: int = 0x9a9a9a
const WELL: int = 0x0b0b0b
const LINE: int = 0x4a4a4a
const TEXT: int = 0xf0f0f0
const SOFT: int = 0xb4b4b4
const DARK_TEXT: int = 0x141414
const OFF_TEXT: int = 0x858585

const TEXT_SIZE: float = 16.0
const SMALL_SIZE: float = 14.0


static func theme(k: float) -> Theme:
	var made: Theme = Theme.new()
	made.default_font_size = roundi(TEXT_SIZE * k)
	_texts(made, k)
	_buttons(made, k)
	_fields(made, k)
	_sliders(made, k)
	_spaces(made, k)
	return made


static func _texts(made: Theme, k: float) -> void:
	made.set_color("font_color", "Label", Shapes.color(TEXT))
	for row: Array in [["Logo", 32.0, LIT], ["Title", 26.0, TEXT], ["Heading", SMALL_SIZE, SOFT], ["Small", SMALL_SIZE, SOFT], ["Code", 30.0, TEXT], ["KeyCap", SMALL_SIZE, TEXT], ["Status", TEXT_SIZE, TEXT]]:
		made.set_type_variation(row[0], "Label")
		made.set_font_size("font_size", row[0], roundi(row[1] * k))
		made.set_color("font_color", row[0], Shapes.color(row[2]))
	for big: String in ["Logo", "Title"]: # 板から浮いて見えるように、下へ影を落とす
		made.set_color("font_shadow_color", big, Color(0.0, 0.0, 0.0, 0.75))
		made.set_constant("shadow_offset_x", big, 0)
		made.set_constant("shadow_offset_y", big, maxi(1, roundi(2.0 * k)))
		made.set_constant("shadow_outline_size", big, roundi(3.0 * k))
	made.set_stylebox("normal", "KeyCap", plate(BLOCK, BLOCK_EDGE, k, Vector2(8, 1)))
	var status: StyleBoxFlat = _flat(BLOCK_SIDE, k, Vector2(12, 6))
	status.border_color = Shapes.color(LIT)
	status.border_width_left = roundi(4.0 * k)
	made.set_stylebox("normal", "Status", status)
	made.set_stylebox("panel", "TooltipPanel", _flat(LIT, k, Vector2(10, 6)))
	made.set_color("font_color", "TooltipLabel", Shapes.color(DARK_TEXT))
	made.set_font_size("font_size", "TooltipLabel", roundi(SMALL_SIZE * k))


static func _buttons(made: Theme, k: float) -> void:
	var pad: Vector2 = Vector2(10, 6)
	made.set_type_variation("Primary", "Button")
	made.set_font_size("font_size", "Primary", roundi(20.0 * k))
	made.set_type_variation("Ready", "Button") # 大きさはふつうのまま、主なボタンと同じ色にする
	for kind: String in ["Button", "Primary", "Ready"]:
		var lit: bool = kind != "Button"
		var inner: Vector2 = Vector2(10, 10) if kind == "Primary" else pad
		var face: int = LIT if lit else BLOCK
		var edge: int = LIT if lit else BLOCK_EDGE
		made.set_stylebox("normal", kind, plate(face, edge, k, inner))
		made.set_stylebox("hover", kind, _picked(face, k, inner))
		made.set_stylebox("pressed", kind, plate(LIT, LIT, k, inner))
		made.set_stylebox("hover_pressed", kind, _picked(LIT, k, inner))
		made.set_stylebox("disabled", kind, plate(BLOCK_SIDE, LINE, k, inner))
		made.set_stylebox("focus", kind, _ring(k))
		for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
			made.set_color(state, kind, Shapes.color(DARK_TEXT if lit else TEXT))
		for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
			made.set_color(state, kind, Shapes.color(DARK_TEXT))
		made.set_color("font_disabled_color", kind, Shapes.color(OFF_TEXT))
	# チェックの欄は、四角だけを描く
	var bare: StyleBoxEmpty = StyleBoxEmpty.new()
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		made.set_stylebox(state, "CheckBox", bare)
	made.set_stylebox("focus", "CheckBox", _ring(k))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		made.set_color(state, "CheckBox", Shapes.color(TEXT))
	made.set_icon("unchecked", "CheckBox", _tile(Vector2(20, 20), k, WELL, SOFT))
	made.set_icon("checked", "CheckBox", _tile(Vector2(20, 20), k, WELL, SOFT, LIT))
	made.set_constant("h_separation", "CheckBox", roundi(8.0 * k))


static func _fields(made: Theme, k: float) -> void:
	var well: StyleBoxFlat = _flat(WELL, k, Vector2(10, 8))
	well.border_color = Shapes.color(OFF_TEXT)
	well.set_border_width_all(maxi(1, roundi(k)))
	made.set_stylebox("normal", "LineEdit", well)
	made.set_stylebox("read_only", "LineEdit", well)
	made.set_stylebox("focus", "LineEdit", _ring(k))
	made.set_color("font_color", "LineEdit", Shapes.color(TEXT))
	made.set_color("font_uneditable_color", "LineEdit", Shapes.color(TEXT))
	made.set_color("font_placeholder_color", "LineEdit", Shapes.color(OFF_TEXT))
	made.set_color("caret_color", "LineEdit", Shapes.color(LIT))
	made.set_color("selection_color", "LineEdit", Shapes.color(0x707070))


static func _sliders(made: Theme, k: float) -> void:
	for part: Array in [["slider", WELL], ["grabber_area", SOFT], ["grabber_area_highlight", LIT]]:
		made.set_stylebox(part[0], "HSlider", _flat(part[1], k, Vector2(0, 3)))
	made.set_stylebox("focus", "HSlider", _ring(k))
	made.set_stylebox("background", "ProgressBar", _flat(WELL, k, Vector2.ZERO))
	made.set_stylebox("fill", "ProgressBar", _pad(Metal.block(LIT, LIT_SIDE, k), k, Vector2.ZERO))
	var size: Vector2 = Vector2(14, 22)
	made.set_icon("grabber", "HSlider", _tile(size, k, LIT, LIT_SIDE))
	made.set_icon("grabber_highlight", "HSlider", _tile(size, k, LIT, WELL))
	made.set_icon("grabber_disabled", "HSlider", _tile(size, k, BLOCK, BLOCK_SIDE))
	for part: Array in [["scroll", WELL], ["grabber", OFF_TEXT], ["grabber_highlight", LIT], ["grabber_pressed", LIT]]:
		made.set_stylebox(part[0], "VScrollBar", _flat(part[1], k, Vector2(4, 4)))


static func _spaces(made: Theme, k: float) -> void:
	for row: Array in [["VBoxContainer", 10.0], ["HBoxContainer", 8.0], ["Columns", 0.0], ["Keys", 4.0], ["Tight", 2.0]]:
		made.set_constant("separation", row[0], roundi(row[1] * k))
	for gap: String in ["h_separation", "v_separation"]:
		made.set_constant(gap, "GridContainer", roundi(8.0 * k))
	made.set_type_variation("Columns", "BoxContainer")
	made.set_type_variation("Keys", "HBoxContainer")
	made.set_type_variation("Tight", "VBoxContainer") # ボタンと、その断り書き
	for row: Array in [["Rail", BACK, 0.97], ["Pane", PANE, 0.97]]:
		var wall: StyleBox = _pad(Metal.wall(row[1], row[2], k, 0.0, false), k, Vector2(28, 22))
		made.set_type_variation(row[0], "PanelContainer")
		made.set_stylebox("panel", row[0], wall)
	made.set_type_variation("Card", "PanelContainer") # 一覧の1行
	made.set_stylebox("panel", "Card", plate(BLOCK_SIDE, LINE, k, Vector2(14, 10)))
	made.set_stylebox("separator", "HSeparator", Metal.groove(k))


static func _flat(rgb: int, k: float, pad: Vector2) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Shapes.color(rgb)
	box.anti_aliasing = false # 角の立ったブロックにする
	_pad(box, k, pad)
	return box


## 中の余白を決める。pad は 1280×720 の窓での値。
static func _pad(box: StyleBox, k: float, pad: Vector2) -> StyleBox:
	box.content_margin_left = roundf(pad.x * k)
	box.content_margin_right = box.content_margin_left
	box.content_margin_top = roundf(pad.y * k)
	box.content_margin_bottom = box.content_margin_top
	return box


## 押すものの、平らな面と細い縁。
static func plate(face: int, edge: int, k: float, pad: Vector2 = Vector2.ZERO) -> StyleBoxFlat:
	var box: StyleBoxFlat = _flat(face, k, pad)
	box.border_color = Shapes.color(edge)
	box.set_border_width_all(maxi(1, roundi(k)))
	return box


## 選んでいる印の付いた面。中の文字は動かさない。
static func _picked(face: int, k: float, pad: Vector2) -> StyleBoxTexture:
	return _pad(Metal.ring(k, face), k, pad)


## キーボードで選んでいるものの輪郭線。
static func _ring(k: float) -> StyleBox:
	return _pad(Metal.ring(k), k, Vector2.ZERO)


## つまみとチェックの四角。inside を渡すと、中に四角を描く。
static func _tile(size: Vector2, k: float, face: int, edge: int, inside: int = -1) -> ImageTexture:
	var whole: Vector2i = Vector2i((size * k).round())
	var image: Image = Image.create_empty(whole.x, whole.y, false, Image.FORMAT_RGBA8)
	image.fill(Shapes.color(edge))
	var thick: int = maxi(1, roundi(2.0 * k))
	image.fill_rect(Rect2i(Vector2i.ZERO, whole).grow(-thick), Shapes.color(face))
	if inside >= 0:
		image.fill_rect(Rect2i(Vector2i.ZERO, whole).grow(-thick * 2), Shapes.color(inside))
	return ImageTexture.create_from_image(image)

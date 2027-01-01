class_name MenuParts
extends RefCounted
## タイトルと一時停止の画面の部品(文字・ボタン・つまみ・並べ方)を作る。どのまとまりからも使う。

const CAPTION_WIDTH: float = 104.0
const NUMBER_WIDTH: float = 58.0 # 「107.5°」まで、つまみの長さが変わらない幅
## 窓の大きさに合わせて変える前の、最小の大きさを覚えておく名前
const BASE_SIZE: StringName = &"base_size"


## 最小の大きさ(1280×720 の窓での値)を決める。窓の大きさに合わせて、fit が変える。
static func keep_size(item: Control, size: Vector2) -> void:
	item.set_meta(BASE_SIZE, size)


## inside の中で keep_size した部品を、すべて倍率 k の大きさにする。
static func fit(inside: Control, k: float) -> void:
	for item: Node in inside.find_children("*", "Control", true, false):
		if item.has_meta(BASE_SIZE):
			(item as Control).custom_minimum_size = ((item.get_meta(BASE_SIZE) as Vector2) * k).round()


## look は MenuLook が決める見た目の名前。空なら、ふつうのボタン。
static func make_button(text: String, pressed: Signal, look: String = "") -> Button:
	var button: Button = Button.new()
	button.text = text
	button.theme_type_variation = look
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func() -> void: pressed.emit())
	return button


## 並べて1つだけ選ぶボタン。どれが選ばれているかは show_… が決める。選ばれているものを押しても、選ばれたままにする。
static func make_choice(text: String, chosen_by_user: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.toggle_mode = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(chosen_by_user)
	return button


static func make_text(text: String, look: String = "") -> Label:
	var label: Label = Label.new()
	label.text = text
	label.theme_type_variation = look
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


static func make_note(text: String) -> Label:
	var label: Label = make_text(text, "Small")
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


static func make_caption(text: String) -> Label:
	var label: Label = make_text(text)
	keep_size(label, Vector2(CAPTION_WIDTH, 0.0))
	return label


static func make_number() -> Label:
	var label: Label = make_text("")
	keep_size(label, Vector2(NUMBER_WIDTH, 0.0))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return label


static func make_bar() -> HSlider:
	var bar: HSlider = HSlider.new()
	bar.scrollable = false
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return bar


## まとまりの見出し。右へ線を引く。
static func make_heading(text: String) -> HBoxContainer:
	var line: HSeparator = HSeparator.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return make_row([make_text(text, "Heading"), line])


## まとまりの間の空き。
static func make_gap() -> Control:
	return Control.new()


static func make_row(items: Array[Control]) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	for item: Control in items:
		row.add_child(item)
	return row


## ひとまとまりに見えるように、間をつめて縦に並べる。
static func make_tight(items: Array[Control]) -> VBoxContainer:
	var column: VBoxContainer = make_column(items)
	column.theme_type_variation = "Tight"
	return column


static func make_column(items: Array[Control]) -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	for item: Control in items:
		column.add_child(item)
	return column

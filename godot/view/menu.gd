class_name Menu
extends Control
## タイトルと一時停止の画面。どちらも、暗くした背景の中央に1枚の板を出す。

signal start_pressed
signal create_pressed
signal join_pressed
signal browse_pressed
signal copy_pressed
signal resume_pressed
signal leave_pressed
signal skin_pressed
signal reticle_pressed
signal fullscreen_pressed
signal volume_changed(kind: Settings.Volume, value: int)
## つまみを離して、音量を決めたとき
signal volume_chosen
signal fov_changed(value: float)
signal max_fps_changed(value: int)
signal bot_level_changed(value: BotStrength.Level)

const TITLE_HELP: String = """WASD: 移動 / マウス: 視点 / 左クリック: 射撃 / R: リロード / E: サーチ / Space: ジャンプ / Esc: メニュー
E: 遠くや壁の向こうも含む相手全員の、押した瞬間の位置を3秒表示(使うと12秒待つ)
右クリックを押している間: スコープ(撃つと残弾をすべて使う強力な一発)
空中で Space: ブリンク(WASD で向きを選び、上を向くと高く上がる)
Shift + 前進: ダッシュ / C か Ctrl: しゃがみ / ダッシュ中に C か Ctrl: スライディング
Ctrl + W はブラウザのタブを閉じる操作と重なります。前に進みながらしゃがむときは C を使ってください。
パソコン用のゲームです。階段から屋上に上がれます。低い通路は、しゃがむかスライディングで通れます。
撃ち続けると弾が散り、照準の輪や十字が広がります。止めると戻り、しゃがむと散りにくくなります。
倒されたら Space ですぐリスポーン。直後の5秒間は無敵です(クリックで終わる)。"""
const BOT_LEVELS: Dictionary[BotStrength.Level, String] = {BotStrength.Level.WEAK: "弱", BotStrength.Level.NORMAL: "中", BotStrength.Level.STRONG: "強"}
const COPY: String = "招待URLをコピー"
## 板の高さの上限。窓の高さに対する割合
const PANEL_HEIGHT: float = 0.97
## 板の幅。1280×720 の窓で、タイトルの説明がスクロールなしで収まる。狭い窓では、窓の幅まで縮める
const PANEL_WIDTH: float = 660.0
const PAUSE_HELP: String = """E: サーチ(壁の向こうも含む、相手全員の位置を見る)
Shift: ダッシュ / C か Ctrl: しゃがみ・スライディング(前進中は C がおすすめ)
撃ち続けると弾が散ります。短く区切るか、しゃがんで撃つと当てやすくなります。"""


## 音量のつまみ1本。タイトルと一時停止の両方にある。
class VolumeSlider extends RefCounted:
	var kind: Settings.Volume
	var bar: HSlider
	var number: Label


var _title: Control
var _pause: Control
var _name: LineEdit = LineEdit.new()
var _skin: Button
var _start: Button
var _create: Button
var _join: Button
var _browse: Button
var _with_bots: CheckBox = CheckBox.new()
var _listed: CheckBox = CheckBox.new()
var _code: LineEdit = LineEdit.new()
var _invite: VBoxContainer = VBoxContainer.new()
var _invite_code: Label = Label.new()
var _invite_url: LineEdit = LineEdit.new()
var _invite_note: Label = Label.new()
## 部屋を作った人に出す、一覧に出ているかの知らせ
var _listing: Label = Label.new()
var _copy: Button
var _status: Label = Label.new()
var _reticle_buttons: Array[Button] = []
var _sliders: Array[VolumeSlider] = []
var _fov_bars: Array[HSlider] = []
var _fov_numbers: Array[Label] = []
var _fps_buttons: Dictionary[Button, int] = {}
var _level_buttons: Dictionary[Button, BotStrength.Level] = {}
## 参加者の一時停止にだけ出す、ボットの強さの断り
var _bot_rule: Label

var player_name: String:
	get:
		return _name.text
	set(value):
		_name.text = value

var with_bots: bool:
	get:
		return _with_bots.button_pressed

## 作る部屋を、開いている部屋の一覧に出すか
var listed: bool:
	get:
		return _listed.button_pressed

## 相手から受け取った招待コード
var code: String:
	get:
		return _code.text
	set(value):
		_code.text = value


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_name.placeholder_text = PlayerName.FALLBACK
	_name.max_length = PlayerName.MAX_LENGTH
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ring: StyleBoxFlat = _name.get_theme_stylebox("focus").duplicate()
	ring.set_expand_margin_all(0.0) # 外にはみ出すと、スクロールの枠で端が欠ける
	_name.add_theme_stylebox_override("focus", ring)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Shapes.color(0xffd27a))
	_start = _button("1人で遊ぶ(ボット戦)", start_pressed)
	var name_label: Label = Label.new()
	name_label.text = "名前"
	_skin = _button("", skin_pressed)
	_skin.size_flags_horizontal = Control.SIZE_FILL
	show_skin(Skins.PLAIN)
	_title = _panel("ブロックアリーナ", [_row([name_label, _name, _skin]), _start, _online(), _status, _options(), _display(), _volumes(), _help(TITLE_HELP)])
	var note: Label = Label.new()
	note.text = "対戦は止まりません。"
	_fill_invite()
	_bot_rule = _help("この部屋のボットは、部屋を作った人が選んだ強さになります。")
	_bot_rule.visible = false
	_pause = _panel("一時停止", [note, _button("ゲームに戻る", resume_pressed), _invite, _options(), _bot_rule, _display(), _volumes(), _help(PAUSE_HELP), _button("退出してタイトルへ", leave_pressed)])
	show_title()


func show_title() -> void:
	visible = true
	_title.visible = true
	_pause.visible = false
	set_busy(false)


func show_pause() -> void:
	visible = true
	_title.visible = false
	_pause.visible = true


## 始める準備をしている間は、もう一度押せないようにする。
func set_busy(busy: bool, message: String = "") -> void:
	for button: Button in [_start, _create, _join, _browse, _skin]:
		button.disabled = busy
	_status.text = message


func show_status(message: String) -> void:
	_status.text = message


## 一時停止の画面に、相手に送るものを出す。code が空なら、1人遊びなので出さない。hosting は、自分が部屋を作ったか。
func show_invite(room_code: String, url: String, hosting: bool = false) -> void:
	_listing.visible = hosting
	_invite.visible = not room_code.is_empty()
	_invite_code.text = "招待コード " + room_code
	_invite_url.text = url


## 作った部屋が一覧に出ているかを知らせる。wanted は、出すと決めて作ったか。
func show_listing(wanted: bool, shown: bool) -> void:
	_listing.text = "一覧には出していません。招待した人だけが入れます。" if not wanted \
			else "開いている部屋の一覧に出ています。誰でも入れます。" if shown \
			else "今は一覧に出せていません。出せるようになったら、自動で出ます。招待した人は入れます。"


## コピーできなければ、自分でコピーできるように選んでおく。
func show_copied(ok: bool) -> void:
	_copy.text = "コピーしました" if ok else "選択しました。Ctrl+C でコピーしてください"
	if not ok:
		_invite_url.grab_focus()
		_invite_url.select_all()
	await get_tree().create_timer(2.5).timeout
	_copy.text = COPY


func _online() -> Control:
	_create = _button("部屋を作る", create_pressed)
	_join = _button("部屋に入る", join_pressed)
	_browse = _button("開いている部屋を見る", browse_pressed)
	_with_bots.text = "ボットも入れる"
	_listed.text = "一覧に出す"
	_listed.tooltip_text = "外すと、招待した人だけが入れます。"
	_listed.button_pressed = true
	for box: CheckBox in [_with_bots, _listed]:
		box.focus_mode = Control.FOCUS_NONE
	_code.placeholder_text = "招待コード"
	_code.max_length = Network.CODE_LENGTH
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.text_changed.connect(_raise_code)
	_code.text_submitted.connect(func(_text: String) -> void:
		if not _join.disabled:
			join_pressed.emit())
	var heading: Label = Label.new()
	heading.text = "オンライン対戦"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var column: VBoxContainer = VBoxContainer.new()
	for item: Control in [_row([heading, _browse]), _row([_create, _with_bots, _listed]), _row([_code, _join])]:
		column.add_child(item)
	return column


## 招待コードは大文字で見せる。
func _raise_code(text: String) -> void:
	var caret: int = _code.caret_column
	_code.text = text.to_upper()
	_code.caret_column = caret


func _fill_invite() -> void:
	_copy = _button(COPY, copy_pressed)
	_invite_url.editable = false
	_invite_note.text = "相手には招待URLを送ってください。"
	_invite_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_listing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for item: Control in [_invite_code, _listing, _invite_note, _invite_url, _copy]:
		_invite.add_child(item)
	_invite.visible = false


func show_skin(skin: int) -> void:
	_skin.text = "スキン: %s" % SkinArt.name_of(skin)


func show_reticle(cross: bool) -> void:
	for button: Button in _reticle_buttons:
		button.text = "照準: %s" % ("十字" if cross else "点")


func show_volume(volumes: Dictionary[Settings.Volume, int]) -> void:
	for slider: VolumeSlider in _sliders:
		slider.bar.set_value_no_signal(volumes[slider.kind])
		slider.number.text = str(volumes[slider.kind])


func show_fov(value: float) -> void:
	for bar: HSlider in _fov_bars:
		bar.set_value_no_signal(value)
	for number: Label in _fov_numbers:
		number.text = String.num(value, 1).trim_suffix(".0") + "°"


func show_max_fps(value: int) -> void:
	for button: Button in _fps_buttons:
		button.set_pressed_no_signal(_fps_buttons[button] == value)


func show_bot_level(level: BotStrength.Level) -> void:
	for button: Button in _level_buttons:
		button.set_pressed_no_signal(_level_buttons[button] == level)


func show_bot_rule(shown: bool) -> void:
	_bot_rule.visible = shown


func _button(text: String, pressed: Signal) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE # 試合中の Space で押されないようにする
	button.pressed.connect(func() -> void: pressed.emit())
	return button


func _options() -> HBoxContainer:
	var reticle: Button = _button("", reticle_pressed)
	_reticle_buttons.append(reticle)
	return _row([reticle, _button("全画面の切り替え", fullscreen_pressed)])


func _display() -> VBoxContainer:
	var bar: HSlider = _bar()
	bar.min_value = Settings.MIN_FOV
	bar.max_value = Settings.MAX_FOV
	bar.step = Settings.FOV_STEP
	bar.value_changed.connect(func(value: float) -> void: fov_changed.emit(value))
	_fov_bars.append(bar)
	var number: Label = _number()
	_fov_numbers.append(number)
	var choices: Array[Control] = [_caption("最大FPS")]
	for fps: int in Settings.FPS_CHOICES:
		choices.append(_fps_button(fps))
	var column: VBoxContainer = VBoxContainer.new()
	column.add_child(_bot_level())
	column.add_child(_row([_caption("視野角"), bar, number]))
	column.add_child(_row(choices))
	return column


func _fps_button(fps: int) -> Button:
	var button: Button = _choice("自動" if fps == Settings.AUTO_FPS else str(fps), func() -> void:
		show_max_fps(fps)
		max_fps_changed.emit(fps))
	_fps_buttons[button] = fps
	return button


func _bot_level() -> HBoxContainer:
	var choices: Array[Control] = [_caption("ボットの強さ")]
	for level: BotStrength.Level in BOT_LEVELS:
		var button: Button = _choice(BOT_LEVELS[level], func() -> void:
			show_bot_level(level)
			bot_level_changed.emit(level))
		_level_buttons[button] = level
		choices.append(button)
	return _row(choices)


## 並べて1つだけ選ぶボタン。どれが選ばれているかは show_… が決める。選ばれているものを押しても、選ばれたままにする。
func _choice(text: String, chosen_by_user: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE # 試合中の Space で押されないようにする
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 14)
	var chosen: StyleBoxFlat = (button.get_theme_stylebox("pressed") as StyleBoxFlat).duplicate()
	chosen.bg_color = Shapes.color(0xe0793d)
	for state: String in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, chosen)
	for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, Shapes.color(0x1a2130))
	button.pressed.connect(chosen_by_user)
	return button


func _volumes() -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_child(_volume("全体の音量", Settings.Volume.MASTER))
	column.add_child(_volume("効果音", Settings.Volume.EFFECTS))
	return column


func _volume(text: String, kind: Settings.Volume) -> HBoxContainer:
	var slider: VolumeSlider = VolumeSlider.new()
	slider.kind = kind
	slider.bar = _bar()
	slider.number = _number()
	_sliders.append(slider)
	slider.bar.step = 5.0
	slider.bar.value_changed.connect(func(value: float) -> void: volume_changed.emit(kind, int(value)))
	slider.bar.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			volume_chosen.emit())
	return _row([_caption(text), slider.bar, slider.number])


func _caption(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.custom_minimum_size.x = 84.0
	label.add_theme_font_size_override("font_size", 14)
	return label


func _number() -> Label:
	var label: Label = Label.new()
	label.custom_minimum_size.x = 48.0 # 「107.5°」まで、つまみの長さが変わらない幅
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.add_theme_font_size_override("font_size", 14)
	return label


func _bar() -> HSlider:
	var bar: HSlider = HSlider.new()
	bar.scrollable = false
	bar.focus_mode = Control.FOCUS_NONE # 試合中の矢印キーで動かないようにする
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for part: String in ["grabber_area", "grabber_area_highlight"]:
		var fill: StyleBoxFlat = StyleBoxFlat.new()
		fill.bg_color = Shapes.color(0xe0793d)
		fill.set_corner_radius_all(3)
		fill.content_margin_top = 3.0
		fill.content_margin_bottom = 3.0
		bar.add_theme_stylebox_override(part, fill)
	return bar


func _row(items: Array[Control]) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	for item: Control in items:
		row.add_child(item)
	return row


func _help(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Shapes.color(0x9fb0cc))
	return label


func _panel(title: String, items: Array[Control]) -> Control:
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.04, 0.055, 0.086, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Shapes.color(0x1a2130)
	style.border_color = Shapes.color(0x34415c)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(20)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8) # 1280×720 の窓で、タイトルがスクロールなしで収まる間隔
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll: ScrollContainer = ScrollContainer.new() # 低い窓でも、全部の項目に届くようにする
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(column)
	panel.add_child(scroll)
	var fit: Callable = func() -> void:
		panel.custom_minimum_size.x = minf(PANEL_WIDTH, shade.size.x)
		scroll.custom_minimum_size.y = minf(column.get_combined_minimum_size().y, shade.size.y * PANEL_HEIGHT - style.get_minimum_size().y)
	shade.resized.connect(fit)
	column.minimum_size_changed.connect(fit)
	var heading: Label = Label.new()
	heading.text = title
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 28)
	column.add_child(heading)
	for item: Control in items:
		column.add_child(item)
	return shade

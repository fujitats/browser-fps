class_name Menu
extends Control
## タイトルと一時停止の画面。左の柱に、始める・戻るなど今することを置き、設定と操作方法は右の柱に1つずつ開く。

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
signal sensitivity_changed(kind: Settings.Sensitivity, value: float)
signal bot_level_changed(value: BotStrength.Level)

## 右の柱に開くもの
enum Page { NONE, SETTINGS, HELP }

const BOT_LEVELS: Dictionary[BotStrength.Level, String] = {BotStrength.Level.WEAK: "弱", BotStrength.Level.NORMAL: "中", BotStrength.Level.STRONG: "強"}
## 知らない人とつながる前に知らせること
const BROWSE_NOTE: String = "見るだけで、相手に IP アドレスが伝わることがあります"
const LISTED_NOTE: String = "一覧に出すと誰でも入れ、IP アドレスも伝わります"
const COPY: String = "招待URLをコピー"
## 操作の一覧。[すること, キー…, 説明]。「~」で始まるものは、キーではなくつなぎの言葉。説明は、カーソルを合わせると出る
const MOVES: Array[Array] = [
	["移動", "W", "A", "S", "D", ""],
	["視点を動かす", "マウス", ""],
	["ダッシュ", "Shift", "~を押しながら前進", ""],
	["ジャンプ", "Space", ""],
	["ブリンク", "~空中で", "Space", "移動キーの向きへ一気に進みます。上を向くと高く上がります。"],
	["しゃがむ", "C", "低い通路を通れます。撃つ弾も散りにくくなります。"],
	["スライディング", "~ダッシュ中に", "C", ""],
]
const FIGHTS: Array[Array] = [
	["撃つ", "左クリック", "撃ち続けると弾が散ります。止めると戻ります。"],
	["スコープ", "右クリック", "~を押している間", ""],
	["残りの弾を一発で撃つ", "~スコープ中に", "左クリック", "残っている弾をすべて使う、強力な一発です。"],
	["リロード", "R", ""],
	["サーチ", "E", "壁の向こうも含む相手全員の、押した瞬間の位置が3秒見えます。"],
	["すぐに復活", "~倒された後に", "Space", "復活した直後は無敵です。撃つと終わります。"],
]
const OTHERS: Array[Array] = [["一時停止と設定", "Esc", ""]]
const CLOSE_WARNING: String = "Ctrl でもしゃがめますが、Ctrl + W はブラウザーのタブを閉じます。"

## 1280×720 の窓での大きさ。大きな窓では、文字や余白と一緒に MAX_SCALE 倍まで広げる
const BASE: Vector2 = Vector2(1280.0, 720.0)
const MAX_SCALE: float = 2.0
const RAIL_WIDTH: float = 420.0
const PANE_WIDTH: float = 540.0
const CAPTION_WIDTH: float = 104.0
const NUMBER_WIDTH: float = 58.0 # 「107.5°」まで、つまみの長さが変わらない幅
const FIELD_WIDTH: float = 68.0 # 感度の数字の欄
const MARK_SIZE: float = 48.0


## 音量のつまみ1本。
class VolumeSlider extends RefCounted:
	var kind: Settings.Volume
	var bar: HSlider
	var number: Label


## マウスの感度1つ。つまみでも、数字を打っても変えられる。
class SensitivitySlider extends RefCounted:
	var kind: Settings.Sensitivity
	var bar: HSlider
	var field: LineEdit


var _shade: ColorRect = ColorRect.new()
var _scroll: ScrollContainer = ScrollContainer.new()
var _columns: BoxContainer = BoxContainer.new()
var _rail: PanelContainer = PanelContainer.new()
var _pane: PanelContainer = PanelContainer.new()
var _heading: Label = _text("", "Title")
var _title: VBoxContainer
var _pause: VBoxContainer
var _leave: Button
var _name: LineEdit = LineEdit.new()
var _skin: Button
var _start: Button
var _resume: Button
var _create: Button
var _join: Button
var _browse: Button
var _with_bots: CheckBox = CheckBox.new()
var _listed: CheckBox = CheckBox.new()
var _code: LineEdit = LineEdit.new()
## 一時停止の間も続く試合のようす。柱の下に隠れる表示の代わりに、いつも見える所へ出す
var _health_bar: ProgressBar = ProgressBar.new()
var _health: Label
var _round: Label = _text("")
var _left: Label = _text("")
var _invite: VBoxContainer = VBoxContainer.new()
var _invite_code: Label = _text("", "Code")
var _invite_url: LineEdit = LineEdit.new()
## 部屋を作った人に出す、一覧に出ているかの知らせ
var _listing: Label = _text("", "Small")
var _copy: Button
var _status: Label = _text("", "Status")
var _reticle_buttons: Dictionary[Button, bool] = {}
var _sliders: Array[VolumeSlider] = []
var _fov_bar: HSlider
var _fov_number: Label
var _fps_buttons: Dictionary[Button, int] = {}
var _sensitivities: Array[SensitivitySlider] = []
var _level_buttons: Dictionary[Button, BotStrength.Level] = {}
## 一時停止でだけ出す、ボットの強さ。タイトルでは「1人で遊ぶ」の下にある
var _pause_bots: VBoxContainer
## 参加者の一時停止にだけ出す、ボットの強さの断り
var _bot_rule: Label = _text("今は、部屋を作った人が選んだ強さです。", "Small")
var _page: Page = Page.NONE
var _pages: Dictionary[Page, Control] = {}
var _page_buttons: Dictionary[Page, Button] = {}
var _scale: float = 0.0
## 最小の大きさ(1280×720 の窓での値)を、窓の大きさに合わせて変えるもの
var _sizes: Dictionary[Control, Vector2] = {}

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

## ほかの画面が上に開いている間は true にする。後ろのボタンを、キーボードで押せないようにする
var covered: bool = false:
	set(value):
		covered = value
		focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if value else Control.FOCUS_BEHAVIOR_INHERITED

## 相手から受け取った招待コード
var code: String:
	get:
		return _code.text
	set(value):
		_code.text = value
		_show_ready()


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.color = Color(0.0, 0.0, 0.0, 0.5)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_shade)
	_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true # キーボードで選んだものが、いつも見えるようにする
	add_child(_scroll)
	_columns.theme_type_variation = "Columns"
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_columns)
	_fill_rail()
	_fill_pane()
	resized.connect(_fit)
	_fit()
	show_title()


## 窓の大きさに合わせた、文字や余白の倍率。
static func scale_for(window: Vector2) -> float:
	return clampf(minf(window.x / BASE.x, window.y / BASE.y), 1.0, MAX_SCALE)


## 窓の大きさに合わせて、文字・余白・柱の幅を決め直す。2本の柱が横に並ばない窓では、縦に積む。
func _fit() -> void:
	var fitted: float = scale_for(size)
	if fitted != _scale:
		_scale = fitted
		theme = MenuLook.theme(fitted)
		for item: Control in _sizes:
			item.custom_minimum_size = (_sizes[item] * fitted).round()
	var stacked: bool = size.x < (RAIL_WIDTH + PANE_WIDTH) * fitted
	_columns.vertical = stacked
	_columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL if stacked else Control.SIZE_SHRINK_BEGIN
	_rail.size_flags_vertical = Control.SIZE_FILL if stacked else Control.SIZE_EXPAND_FILL
	_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rail.custom_minimum_size.x = 0.0 if stacked else roundf(RAIL_WIDTH * fitted)
	_pane.custom_minimum_size.x = 0.0 if stacked else roundf(PANE_WIDTH * fitted)


func show_title() -> void:
	_show_screen(true)
	set_busy(false)


func show_pause() -> void:
	_show_screen(false)


func _show_screen(title: bool) -> void:
	visible = true
	_shade.visible = not title # タイトルでは、後ろのマップをそのまま見せる
	_heading.text = "ブロックアリーナ" if title else "一時停止"
	_title.visible = title
	_pause.visible = not title
	_leave.visible = not title
	_pause_bots.visible = not title
	_scroll.scroll_vertical = 0
	open_page(Page.NONE if title else Page.SETTINGS)


## 右の柱に開くものを決める。
func open_page(page: Page) -> void:
	_page = page
	_pane.visible = page != Page.NONE
	for each: Page in _pages:
		_pages[each].visible = each == page
		_page_buttons[each].set_pressed_no_signal(each == page)


## 始める準備をしている間は、もう一度押せないようにする。
func set_busy(busy: bool, message: String = "") -> void:
	for button: Button in [_start, _create, _join, _browse, _skin]:
		button.disabled = busy
	show_status(message)


func show_status(message: String) -> void:
	_status.text = message
	_status.visible = not message.is_empty()


## 一時停止の画面に、相手に送るものを出す。code が空なら、1人遊びなので出さない。hosting は、自分が部屋を作ったか。
func show_invite(room_code: String, url: String, hosting: bool = false) -> void:
	_listing.visible = hosting
	_invite.visible = not room_code.is_empty()
	_invite_code.text = room_code
	_invite_url.text = url
	_invite_url.visible = false


## 作った部屋が一覧に出ているかを知らせる。wanted は、出すと決めて作ったか。
func show_listing(wanted: bool, shown: bool) -> void:
	_listing.text = "一覧には出していません。招待した人だけが入れます。" if not wanted \
			else "開いている部屋の一覧に出ています。誰でも入れます。" if shown \
			else "今は一覧に出せていません。出せるようになったら、自動で出ます。招待した人は入れます。"


## コピーできなければ、自分でコピーできるように URL を出して選んでおく。
func show_copied(ok: bool) -> void:
	_copy.text = "コピーしました" if ok else "Ctrl + C でコピーしてください"
	_invite_url.visible = not ok
	if not ok:
		_invite_url.grab_focus()
		_invite_url.select_all()
	await get_tree().create_timer(2.5).timeout
	_copy.text = COPY


## 何も選んでいないときに矢印キーを押したら、いちばん主なボタンから選び始める。
## 先に選んでおくと、試合中に押していた Space で、一時停止した直後に押してしまう。
func _unhandled_key_input(event: InputEvent) -> void:
	if covered or not is_visible_in_tree() or not event.is_pressed() or get_viewport().gui_get_focus_owner() != null:
		return
	for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right"]:
		if event.is_action(action):
			(_start if _title.visible else _resume).grab_focus()
			get_viewport().set_input_as_handled()
			return


func _fill_rail() -> void:
	_rail.theme_type_variation = "Rail"
	_columns.add_child(_rail)
	var mark: MenuMark = MenuMark.new()
	_sizes[mark] = Vector2(MARK_SIZE, MARK_SIZE)
	_skin = _button("", skin_pressed)
	show_skin(Skins.PLAIN)
	_start = _button("1人で遊ぶ", start_pressed, "Primary")
	_resume = _button("ゲームに戻る", resume_pressed, "Primary")
	_name.placeholder_text = PlayerName.FALLBACK
	_name.max_length = PlayerName.MAX_LENGTH
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title = _column([_row([_caption("名前"), _name]), _row([_caption("スキン"), _skin]), _start, _bot_level("ボットの強さ"), _gap(), _section("オンライン対戦"), _online(), _status])
	_fill_invite()
	_pause = _column([_resume, _text("開いている間も、試合は続きます。", "Small"), _match_state(), _invite])
	var rest: Control = Control.new() # 下の2段を、柱の下に寄せる
	rest.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_buttons = {Page.SETTINGS: _page_button("設定", Page.SETTINGS), Page.HELP: _page_button("操作方法", Page.HELP)}
	_leave = _button("退出してタイトルへ", leave_pressed)
	_rail.add_child(_column([_row([mark, _heading]), _gap(), _title, _pause, rest,
		_row([_page_buttons[Page.SETTINGS], _page_buttons[Page.HELP], _button("全画面", fullscreen_pressed)]), _leave]))


func _fill_pane() -> void:
	_pane.theme_type_variation = "Pane"
	_columns.add_child(_pane)
	_bot_rule.visible = false
	_pause_bots = _column([_gap(), _section("ボット"), _bot_level("強さ"), _bot_rule])
	_pages[Page.SETTINGS] = _column([_section("画面"), _fov(), _reticle(), _max_fps(), _gap(), _sensitivity_heading(),
		_sensitivity("ふだん", Settings.Sensitivity.NORMAL), _sensitivity("スコープ中", Settings.Sensitivity.SCOPE),
		_text("「ふだん」を変えると、スコープ中も同じ割合で変わります。", "Small"), _gap(), _section("音"),
		_volume("全体の音量", Settings.Volume.MASTER), _volume("効果音", Settings.Volume.EFFECTS), _pause_bots])
	var warning: Label = _text(CLOSE_WARNING, "Small")
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pages[Page.HELP] = _column([_section("動く"), _keys(MOVES), _gap(), _section("戦う"), _keys(FIGHTS), _gap(), _section("そのほか"), _keys(OTHERS), warning])
	for page: Page in _pages:
		_pane.add_child(_pages[page])


func _match_state() -> Control:
	_health_bar.show_percentage = false
	_health_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_health_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sizes[_health_bar] = Vector2(0.0, 8.0)
	_health = _number()
	_round.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return _column([_row([_caption("体力"), _health_bar, _health]), _row([_round, _left])])


func _online() -> Control:
	_create = _button("部屋を作る", create_pressed)
	_join = _button("部屋に入る", join_pressed)
	_with_bots.text = "ボットも入れる"
	_listed.text = "一覧に出す"
	_listed.tooltip_text = "外すと、招待した人だけが入れます。"
	_listed.button_pressed = true
	_browse = _button("開いている部屋を見る", browse_pressed)
	var choices: VBoxContainer = _tight([_with_bots, _listed])
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.placeholder_text = "招待コード"
	_code.max_length = Network.CODE_LENGTH
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.text_changed.connect(_raise_code)
	_code.text_submitted.connect(func(_text: String) -> void:
		if not _join.disabled:
			join_pressed.emit())
	return _column([_tight([_browse, _note(BROWSE_NOTE)]), _tight([_row([_create, choices]), _note(LISTED_NOTE)]), _row([_join, _code])])


## 招待コードは大文字で見せる。
func _raise_code(text: String) -> void:
	var caret: int = _code.caret_column
	_code.text = text.to_upper()
	_code.caret_column = caret
	_show_ready()


## 招待コードがそろったら、「部屋に入る」を主なボタンと同じ色にする。
func _show_ready() -> void:
	_join.theme_type_variation = "" if Network.normalize_code(_code.text).is_empty() else "Ready"


func _fill_invite() -> void:
	_copy = _button(COPY, copy_pressed)
	_invite_url.editable = false
	_listing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for item: Control in [_gap(), _section("友だちに招待URLかコードを送る"), _invite_code, _copy, _invite_url, _listing]:
		_invite.add_child(item)
	_invite.visible = false


## 一時停止の画面に出す、今の体力と残り時間。
func show_match(health: int, clock: RoundClock) -> void:
	_health_bar.max_value = Rules.MAX_HP
	_health_bar.value = health
	_health.text = str(health)
	var left: int = ceili(clock.left)
	_round.text = "ラウンド %d" % clock.number
	if clock.resting:
		_round.text = "投票の締め切りまで" if clock.voting else "次のマップの投票まで"
	_left.text = "%d秒" % left if clock.resting else "残り " + Hud.time_text(left)
	_left.add_theme_color_override("font_color", Shapes.color(Hud.WARM_COLOR if left <= Hud.HURRY_SECONDS else MenuLook.TEXT))


func show_skin(skin: int) -> void:
	_skin.text = SkinArt.name_of(skin)


func show_reticle(cross: bool) -> void:
	for button: Button in _reticle_buttons:
		button.set_pressed_no_signal(_reticle_buttons[button] == cross)


func show_volume(volumes: Dictionary[Settings.Volume, int]) -> void:
	for slider: VolumeSlider in _sliders:
		slider.bar.set_value_no_signal(volumes[slider.kind])
		slider.number.text = str(volumes[slider.kind])


func show_fov(value: float) -> void:
	_fov_bar.set_value_no_signal(value)
	_fov_number.text = String.num(value, 1).trim_suffix(".0") + "°"


func show_max_fps(value: int) -> void:
	for button: Button in _fps_buttons:
		button.set_pressed_no_signal(_fps_buttons[button] == value)


func show_sensitivity(values: Dictionary[Settings.Sensitivity, float]) -> void:
	for slider: SensitivitySlider in _sensitivities:
		slider.bar.set_value_no_signal(values[slider.kind])
		if not slider.field.has_focus(): # 打っている途中の数字は書き換えない
			_write_sensitivity(slider)


func _write_sensitivity(slider: SensitivitySlider) -> void:
	slider.field.text = "%.2f" % slider.bar.value


func show_bot_level(level: BotStrength.Level) -> void:
	for button: Button in _level_buttons:
		button.set_pressed_no_signal(_level_buttons[button] == level)


func show_bot_rule(shown: bool) -> void:
	_bot_rule.visible = shown


## look は MenuLook が決める見た目の名前。空なら、ふつうのボタン。
func _button(text: String, pressed: Signal, look: String = "") -> Button:
	var button: Button = Button.new()
	button.text = text
	button.theme_type_variation = look
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func() -> void: pressed.emit())
	return button


## もう一度押すと閉じる。狭い窓では下に開くので、見える所まで動かす。
func _page_button(text: String, page: Page) -> Button:
	return _choice(text, func() -> void:
		open_page(Page.NONE if _page == page else page)
		if _columns.vertical and _page != Page.NONE:
			await get_tree().process_frame
			await get_tree().process_frame
			_scroll.scroll_vertical = int(_pane.position.y))


func _fov() -> HBoxContainer:
	_fov_bar = _bar()
	_fov_bar.min_value = Settings.MIN_FOV
	_fov_bar.max_value = Settings.MAX_FOV
	_fov_bar.step = Settings.FOV_STEP
	_fov_bar.value_changed.connect(func(value: float) -> void: fov_changed.emit(value))
	_fov_number = _number()
	return _row([_caption("視野角"), _fov_bar, _fov_number])


func _reticle() -> HBoxContainer:
	for cross: bool in [false, true]:
		var button: Button = _choice("十字" if cross else "点", func() -> void:
			var changed: bool = (_reticle_buttons.find_key(cross) as Button).button_pressed # 選ばれていたものを押すと、外れた形で届く
			show_reticle(cross)
			if changed:
				reticle_pressed.emit())
		_reticle_buttons[button] = cross
	return _row([_caption("照準"), _reticle_buttons.find_key(false), _reticle_buttons.find_key(true)])


func _max_fps() -> HBoxContainer:
	var choices: Array[Control] = [_caption("最大FPS")]
	for fps: int in Settings.FPS_CHOICES:
		var button: Button = _choice("自動" if fps == Settings.AUTO_FPS else str(fps), func() -> void:
			show_max_fps(fps)
			max_fps_changed.emit(fps))
		_fps_buttons[button] = fps
		choices.append(button)
	return _row(choices)


func _sensitivity_heading() -> HBoxContainer:
	var row: HBoxContainer = _section("マウスの感度")
	var reset: Button = Button.new()
	reset.text = "既定に戻す"
	reset.pressed.connect(func() -> void:
		for slider: SensitivitySlider in _sensitivities:
			sensitivity_changed.emit(slider.kind, Settings.DEFAULT_SENSITIVITY))
	row.add_child(reset)
	return row


func _sensitivity(caption: String, kind: Settings.Sensitivity) -> HBoxContainer:
	var slider: SensitivitySlider = SensitivitySlider.new()
	slider.kind = kind
	slider.bar = _bar()
	slider.bar.min_value = Settings.MIN_SENSITIVITY
	slider.bar.max_value = Settings.MAX_SENSITIVITY
	slider.bar.step = Settings.SENSITIVITY_STEP
	slider.bar.value_changed.connect(func(value: float) -> void: sensitivity_changed.emit(kind, snappedf(value, Settings.SENSITIVITY_STEP)))
	slider.field = LineEdit.new()
	slider.field.max_length = 5
	slider.field.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.field.select_all_on_focus = true
	slider.field.add_theme_constant_override("minimum_character_width", 0)
	_sizes[slider.field] = Vector2(FIELD_WIDTH, 0.0)
	slider.field.text_changed.connect(func(text: String) -> void:
		var value: float = _typed_number(text)
		if value >= Settings.MIN_SENSITIVITY and value <= Settings.MAX_SENSITIVITY: # 範囲の外は、打っている途中かもしれないので待つ
			slider.bar.value = value)
	slider.field.text_submitted.connect(func(_text: String) -> void: _settle_sensitivity(slider))
	slider.field.focus_exited.connect(_settle_sensitivity.bind(slider))
	_sensitivities.append(slider)
	return _row([_caption(caption), slider.bar, slider.field])


## 打ち終えた数字を決める。範囲の外は端に寄せ、数字でなければ今の値に戻す。
func _settle_sensitivity(slider: SensitivitySlider) -> void:
	var value: float = _typed_number(slider.field.text)
	if not is_nan(value):
		slider.bar.value = value # つまみが、範囲の端に寄せる
	_write_sensitivity(slider)


## 全角でも読む。数字でなければ NAN。
static func _typed_number(text: String) -> float:
	var half: String = ""
	for letter: String in text.strip_edges():
		var code: int = letter.unicode_at(0)
		half += String.chr(code - 0xfee0) if code >= 0xff01 and code <= 0xff5e else letter
	half = half.replace("。", ".").replace(",", ".")
	return half.to_float() if half.is_valid_float() else NAN


func _bot_level(caption: String) -> HBoxContainer:
	var choices: Array[Control] = [_caption(caption)]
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
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(chosen_by_user)
	return button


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


func _keys(list: Array[Array]) -> VBoxContainer:
	var rows: Array[Control] = []
	for each: Array in list:
		var action: Label = _text(each[0])
		action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row: HBoxContainer = _row([action])
		row.theme_type_variation = "Keys"
		row.tooltip_text = each[-1]
		for part: String in each.slice(1, -1):
			row.add_child(_text(part.trim_prefix("~"), "Small" if part.begins_with("~") else "KeyCap"))
		rows.append(row)
	return _column(rows)


func _text(text: String, look: String = "") -> Label:
	var label: Label = Label.new()
	label.text = text
	label.theme_type_variation = look
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _note(text: String) -> Label:
	var label: Label = _text(text, "Small")
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _caption(text: String) -> Label:
	var label: Label = _text(text)
	_sizes[label] = Vector2(CAPTION_WIDTH, 0.0)
	return label


func _number() -> Label:
	var label: Label = _text("")
	_sizes[label] = Vector2(NUMBER_WIDTH, 0.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return label


func _bar() -> HSlider:
	var bar: HSlider = HSlider.new()
	bar.scrollable = false
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return bar


## まとまりの見出し。右へ線を引く。
func _section(text: String) -> HBoxContainer:
	var line: HSeparator = HSeparator.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return _row([_text(text, "Heading"), line])


## まとまりの間の空き。
func _gap() -> Control:
	return Control.new()


func _row(items: Array[Control]) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	for item: Control in items:
		row.add_child(item)
	return row


## ひとまとまりに見えるように、間をつめて縦に並べる。
func _tight(items: Array[Control]) -> VBoxContainer:
	var column: VBoxContainer = _column(items)
	column.theme_type_variation = "Tight"
	return column


func _column(items: Array[Control]) -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	for item: Control in items:
		column.add_child(item)
	return column

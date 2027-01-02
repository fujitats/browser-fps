class_name Menu
extends Control
## タイトルと一時停止の画面。左の柱に、始める・戻るなど今することを置き、設定と操作方法は右の柱に1つずつ開く。
## ここは並べるだけ。中身は、まとまりごとに view/menu/ のファイルが持つ。設定のまとまりを足すときは、そこにファイルを作り、_settings の並びに入れる。

signal start_pressed
signal resume_pressed
signal leave_pressed
signal skin_pressed
signal fullscreen_pressed
signal bot_level_changed(value: BotStrength.Level)

## 右の柱に開くもの
enum Page { NONE, SETTINGS, RULES, HELP }

## 1280×720 の窓での大きさ。大きな窓では、文字や余白と一緒に MAX_SCALE 倍まで広げる
const BASE: Vector2 = Vector2(1280.0, 720.0)
const MAX_SCALE: float = 2.0
const RAIL_WIDTH: float = 420.0
const PANE_WIDTH: float = 540.0
const MARK_SIZE: float = 48.0

# 左の柱のまとまり
var online: OnlineSection = OnlineSection.new()
var match_state: MatchState = MatchState.new()
var invite: InviteSection = InviteSection.new()

# 設定のまとまり
var display: DisplaySection = DisplaySection.new()
var sensitivity: SensitivitySection = SensitivitySection.new()
var sound: SoundSection = SoundSection.new()
var bots: BotSection = BotSection.new()
var rules: RulesPage = RulesPage.new()
## 設定に出す順番
var _settings: Array[VBoxContainer] = [
	display,
	sensitivity,
	sound,
	bots,
]

var _shade: ColorRect = ColorRect.new()
var _scroll: ScrollContainer = ScrollContainer.new()
var _columns: BoxContainer = BoxContainer.new()
var _rail: PanelContainer = PanelContainer.new()
var _pane: PanelContainer = PanelContainer.new()
var _heading: Label = MenuParts.make_text("", "Title")
var _title: VBoxContainer
var _pause: VBoxContainer
var _leave: Button
var _name: LineEdit = LineEdit.new()
var _skin: Button
var _start: Button
var _resume: Button
var _title_level: BotLevelRow = BotLevelRow.new("ボットの強さ")
var _status: Label = MenuParts.make_text("", "Status")
var _page: Page = Page.NONE
var _pages: Dictionary[Page, Control] = {}
var _page_buttons: Dictionary[Page, Button] = {}
var _scale: float = 0.0

var player_name: String:
	get:
		return _name.text
	set(value):
		_name.text = value

## ほかの画面が上に開いている間は true にする。後ろのボタンを、キーボードで押せないようにする
var covered: bool = false:
	set(value):
		covered = value
		focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if value else Control.FOCUS_BEHAVIOR_INHERITED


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
	show_rules(RoomRules.new(), true)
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
		MenuParts.fit(self, fitted)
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
	_heading.text = str(ProjectSettings.get_setting("application/config/name")) if title else "一時停止"
	_heading.theme_type_variation = "Logo" if title else "Title"
	_title.visible = title
	_pause.visible = not title
	_leave.visible = not title
	bots.visible = not title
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
	for button: Button in [_start, _skin]:
		button.disabled = busy
	online.set_busy(busy)
	show_status(message)


func show_status(message: String) -> void:
	_status.text = message
	_status.visible = not message.is_empty()


func show_skin(skin: int) -> void:
	_skin.text = SkinArt.name_of(skin)


func show_bot_level(value: BotStrength.Level) -> void:
	for level: BotLevelRow in [_title_level, bots.level]:
		level.show_level(value)


## editable は、自分が決められるか。
func show_rules(room: RoomRules, editable: bool) -> void:
	var differences: PackedStringArray = room.differences()
	_page_buttons[Page.RULES].text = "標準" if differences.is_empty() else "・".join(differences)
	rules.show_rules(room, editable)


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
	Metal.polish(_heading, true)
	_columns.add_child(_rail)
	var mark: MenuMark = MenuMark.new()
	MenuParts.keep_size(mark, Vector2(MARK_SIZE, MARK_SIZE))
	_skin = MenuParts.make_button("", skin_pressed)
	show_skin(Skins.PLAIN)
	_start = MenuParts.make_button("1人で遊ぶ", start_pressed, "Primary")
	_resume = MenuParts.make_button("ゲームに戻る", resume_pressed, "Primary")
	_name.placeholder_text = PlayerName.FALLBACK
	_name.max_length = PlayerName.MAX_LENGTH
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title = MenuParts.make_column([MenuParts.make_row([MenuParts.make_caption("名前"), _name]), MenuParts.make_row([MenuParts.make_caption("スキン"), _skin]), _start, _title_level, MenuParts.make_gap(), online, _status])
	_pause = MenuParts.make_column([_resume, MenuParts.make_text("開いている間も、試合は続きます。", "Small"), match_state, invite])
	_page_buttons = {Page.SETTINGS: _page_button("設定", Page.SETTINGS), Page.RULES: _page_button("", Page.RULES), Page.HELP: _page_button("操作方法", Page.HELP)}
	_page_buttons[Page.RULES].clip_text = true # 長くても、柱を広げない
	_page_buttons[Page.RULES].text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var rules_row: HBoxContainer = MenuParts.make_row([MenuParts.make_caption("ルール"), _page_buttons[Page.RULES]])
	rules_row.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END # ここから下を、柱の下に寄せる
	_leave = MenuParts.make_button("退出してタイトルへ", leave_pressed)
	_rail.add_child(MenuParts.make_column([MenuParts.make_row([mark, _heading]), _title, _pause, rules_row,
		MenuParts.make_row([_page_buttons[Page.SETTINGS], _page_buttons[Page.HELP], MenuParts.make_button("全画面", fullscreen_pressed)]), _leave]))


## もう一度押すと閉じる。狭い窓では下に開くので、見える所まで動かす。
func _page_button(text: String, page: Page) -> Button:
	return MenuParts.make_choice(text, func() -> void:
		open_page(Page.NONE if _page == page else page)
		if _columns.vertical and _page != Page.NONE:
			await get_tree().process_frame
			await get_tree().process_frame
			_scroll.scroll_vertical = int(_pane.position.y))


func _fill_pane() -> void:
	_pane.theme_type_variation = "Pane"
	_columns.add_child(_pane)
	for level: BotLevelRow in [_title_level, bots.level]:
		level.level_changed.connect(func(value: BotStrength.Level) -> void:
			show_bot_level(value)
			bot_level_changed.emit(value))
	_pages[Page.SETTINGS] = VBoxContainer.new()
	for section: VBoxContainer in _settings:
		if section != _settings[0]: # まとまりと一緒に隠れるように、間の空きは中に入れる
			section.add_child(MenuParts.make_gap())
			section.move_child(section.get_child(-1), 0)
		_pages[Page.SETTINGS].add_child(section)
	_pages[Page.RULES] = rules
	_pages[Page.HELP] = HelpPage.new()
	for page: Page in _pages:
		_pane.add_child(_pages[page])

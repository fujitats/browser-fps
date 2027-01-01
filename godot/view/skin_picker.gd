class_name SkinPicker
extends ColorRect
## スキンを選ぶ画面。左に回せる見本、右に全部のスキンを並べる。押すとすぐに決まる。

signal chosen(skin: int)
signal closed

const PANEL_SIZE: Vector2 = Vector2(900.0, 600.0)
const CARD: Vector2 = Vector2(128.0, 108.0)
const ACCENT: int = 0xe0793d
const GAP: int = 8
## 見本が自分で回る速さ(ラジアン/秒)と、ドラッグで回る速さ(ラジアン/画素)
const SPIN: float = 0.6
const DRAG: float = 0.012

# 初めて開くまで作らない(_build)
var _panel: PanelContainer
var _name: Label
var _grid: GridContainer
var _view: SubViewportContainer
var _stage: SubViewport
var _model: Avatar = null
var _cards: Dictionary[int, Button] = {}
## 前(顔のある側)が、少し横を向いて見える向きから始める
var _turn: float = PI - 0.5
var _dragging: bool = false
var _skin: int = Skins.PLAIN


func _init() -> void:
	color = Color(0.04, 0.055, 0.086, 0.86)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


## 初めて開くときに組み立てる。起動のときには、絵を読まない。
func open(skin: int) -> void:
	if _cards.is_empty():
		_build()
	visible = true
	_turn = PI - 0.5
	_show(skin)


func close() -> void:
	visible = false
	_dragging = false
	closed.emit()


func _build() -> void:
	_panel = PanelContainer.new()
	_name = Label.new()
	_grid = GridContainer.new()
	_view = SubViewportContainer.new()
	_stage = SubViewport.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Shapes.color(0x1a2130)
	style.border_color = Shapes.color(0x34415c)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)
	var column: VBoxContainer = VBoxContainer.new()
	_panel.add_child(column)
	var heading: Label = Label.new()
	heading.text = "スキンを選ぶ"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 22)
	column.add_child(heading)
	var halves: HBoxContainer = HBoxContainer.new()
	halves.size_flags_vertical = Control.SIZE_EXPAND_FILL
	halves.add_theme_constant_override("separation", 16)
	column.add_child(halves)
	halves.add_child(_build_sample())
	var scroll: ScrollContainer = ScrollContainer.new() # 小さい窓でも、全部のスキンに届くようにする
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.4
	scroll.add_child(_grid)
	halves.add_child(scroll)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", GAP)
	_grid.add_theme_constant_override("v_separation", GAP)
	scroll.resized.connect(func() -> void: _grid.columns = maxi(1, floori((scroll.size.x - GAP) / (CARD.x + GAP))))
	for skin: int in Skins.KEYS.size():
		_grid.add_child(_card(skin))
	var done: Button = Button.new()
	done.text = "決定"
	done.focus_mode = Control.FOCUS_NONE
	done.custom_minimum_size.x = 200.0
	done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	done.pressed.connect(close)
	column.add_child(done)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	_panel.size = PANEL_SIZE.min(size * 0.97)
	_panel.position = (size - _panel.size) / 2.0


func _build_sample() -> Control:
	_stage.own_world_3d = true
	_stage.msaa_3d = Viewport.MSAA_4X
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Shapes.color(0x8d8d8d) # マップと同じ無彩色。試合での見え方に近い
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.55
	_stage.add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.5, 0.0)
	sun.light_energy = 0.8
	_stage.add_child(sun)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 38.0
	camera.position = Vector3(0.0, 1.25, 3.3)
	camera.rotation.x = -0.1
	_stage.add_child(camera)
	_view.stretch = true
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_view.gui_input.connect(_on_sample_input)
	_view.add_child(_stage)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.add_theme_font_size_override("font_size", 20)
	var hint: Label = Label.new()
	hint.text = "ドラッグで回せます"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Shapes.color(0x9fb0cc))
	var side: VBoxContainer = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item: Control in [_view, _name, hint]:
		side.add_child(item)
	return side


func _card(skin: int) -> Button:
	var card: Button = Button.new()
	card.toggle_mode = true
	card.focus_mode = Control.FOCUS_NONE
	card.custom_minimum_size = CARD
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.icon = SkinArt.face(skin)
	card.expand_icon = true
	card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	card.text = SkinArt.name_of(skin)
	card.add_theme_font_size_override("font_size", 14)
	var picked: StyleBoxFlat = (card.get_theme_stylebox("pressed") as StyleBoxFlat).duplicate()
	picked.bg_color = Shapes.color(ACCENT)
	for state: String in ["pressed", "hover_pressed"]:
		card.add_theme_stylebox_override(state, picked)
	for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
		card.add_theme_color_override(state, Shapes.color(0x1a2130))
	card.pressed.connect(func() -> void:
		_show(skin)
		chosen.emit(skin))
	_cards[skin] = card
	return card


func _show(skin: int) -> void:
	_skin = skin
	_name.text = SkinArt.name_of(skin)
	for other: int in _cards:
		_cards[other].set_pressed_no_signal(other == skin)
	if _model != null:
		_model.free()
	_model = Avatar.new(_worn())
	_stage.add_child(_model)
	_model.show_state(_worn())


func _worn() -> Snapshot.PlayerView:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.skin = _skin
	p.color = GameWorld.COLORS[0]
	p.alive = true
	p.yaw = _turn
	return p


func _process(delta: float) -> void:
	if not visible or _model == null:
		return
	if not _dragging:
		_turn += SPIN * delta
	_model.rotation.y = _turn


func _on_sample_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
	elif event is InputEventMouseMotion and _dragging:
		_turn += (event as InputEventMouseMotion).relative.x * DRAG


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()

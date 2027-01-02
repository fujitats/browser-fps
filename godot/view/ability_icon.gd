class_name AbilityIcon
extends Control
## 能力1つのアイコン。待っている間は暗くなって残り秒数が出て、縁が上の真ん中から時計回りに戻る。使えるようになると短く光る。

## SKILL は、選んでいるスキル(skill)
enum Kind { SKILL, BLINK }

const SIDE: float = 48.0
const FLASH_SECONDS: float = 0.4
const LIGHT: int = MenuLook.LIT
const DIM: int = MenuLook.OFF_TEXT
## 右上と左下の角を落とした枠。上の真ん中から時計回り
const EDGE: PackedVector2Array = [Vector2(24, 2), Vector2(38, 2), Vector2(46, 10), Vector2(46, 46), Vector2(10, 46), Vector2(2, 38), Vector2(2, 2), Vector2(24, 2)]
## 左上から映る斜めの光
const SHEEN: PackedVector2Array = [Vector2(4, 4), Vector2(30, 4), Vector2(4, 30)]

var kind: Kind
var skill: Skill.Kind = Skill.Kind.SCAN
## 今出している状態。まだ出していなければ null
var shown: Ability = null
## 光っている残り秒数
var flash_left: float = 0.0
var seconds: Label = Hud.make_text(24)
var key: Label = Label.new()


func _init(p_kind: Kind) -> void:
	kind = p_kind
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(SIDE, SIDE)
	seconds.set_anchors_preset(Control.PRESET_FULL_RECT)
	seconds.offset_bottom = -2.0
	seconds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seconds.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(seconds)
	key.text = "E" if kind == Kind.SKILL else "Space"
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key.add_theme_font_size_override("font_size", 10)
	key.add_theme_color_override("font_color", Shapes.color(MenuLook.DARK_TEXT))
	var plate: StyleBoxFlat = MenuLook.plate(MenuLook.LIT, MenuLook.LIT, 1.0)
	plate.content_margin_left = 5.0
	plate.content_margin_right = 5.0
	key.add_theme_stylebox_override("normal", plate)
	key.anchor_left = 0.5
	key.anchor_right = 0.5
	key.anchor_top = 1.0
	key.anchor_bottom = 1.0
	key.offset_bottom = 8.0
	key.offset_top = 8.0
	key.grow_horizontal = Control.GROW_DIRECTION_BOTH
	key.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(key)


func reset() -> void:
	shown = null
	flash_left = 0.0


func show_state(now: Ability, dt: float) -> void:
	flash_left = maxf(0.0, flash_left - dt)
	if Ability.became_ready(shown, now):
		flash_left = FLASH_SECONDS
	elif now.state != Ability.State.READY: # 光っている途中で使ったら、すぐ止める
		flash_left = 0.0
	shown = now
	seconds.text = str(now.seconds) if now.seconds > 0 else ""
	modulate.a = 0.45 if now.state == Ability.State.OFF else 1.0
	queue_redraw()


## 縁の、始まりから share の割合までの線。
static func rim(share: float) -> PackedVector2Array:
	var length: float = 0.0
	for i: int in EDGE.size() - 1:
		length += EDGE[i].distance_to(EDGE[i + 1])
	var left: float = length * share
	var points: PackedVector2Array = PackedVector2Array([EDGE[0]])
	for i: int in EDGE.size() - 1:
		var step: float = EDGE[i].distance_to(EDGE[i + 1])
		if left <= 0.0:
			break
		points.append(EDGE[i].lerp(EDGE[i + 1], minf(1.0, left / step)))
		left -= step
	return points


func _draw() -> void:
	if shown == null:
		return
	var active: bool = shown.state == Ability.State.ACTIVE
	var light: float = pow(flash_left / FLASH_SECONDS, 1.7) # 光は、はじめに速く引く
	var grow: float = 1.0 + 0.12 * light
	draw_set_transform(Vector2(SIDE, SIDE) / 2.0 * (1.0 - grow), 0.0, Vector2(grow, grow))
	if active:
		_draw_glow(6.0, 1.0)
	elif light > 0.0:
		_draw_glow(12.0, light)
	var line: Color = _lit(DIM if shown.state in [Ability.State.COOLING, Ability.State.OFF] else LIGHT, light)
	var face: int = MenuLook.LIT if active else MenuLook.BLOCK_SIDE # 効果が続いている間は、明るい面に暗い絵にする
	Metal.fill(self, EDGE.slice(0, EDGE.size() - 1), Color(_lit(face, light), 0.86), Color(_lit(MenuLook.SOFT if active else MenuLook.WELL, light), 0.86))
	draw_colored_polygon(SHEEN, Color(1.0, 1.0, 1.0, 0.35 if active else 0.1))
	draw_polyline(EDGE, Color(0.0, 0.0, 0.0, 0.6), 5.0, true)
	draw_polyline(EDGE, Color(1.0, 1.0, 1.0, 0.22), 2.0, true)
	var points: PackedVector2Array = rim(shown.fill)
	if points.size() > 1:
		draw_polyline(points, Color.WHITE if active else line, 3.0, true)
	var art: Color = Color(Shapes.color(MenuLook.DARK_TEXT) if active else Color.WHITE, 0.25 if shown.state in [Ability.State.COOLING, Ability.State.OFF] else 1.0)
	if kind == Kind.SKILL:
		SkillArt.draw(self, skill, art)
	else:
		_draw_blink(art)
		draw_rect(Rect2(18, 37, 12, 3), line if shown.uses > 0 else Color(1.0, 1.0, 1.0, 0.22))
	draw_set_transform(Vector2.ZERO)


## 後ろほど薄い3本の残像
func _draw_blink(art: Color) -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(29, 11), Vector2(39, 11), Vector2(34, 32), Vector2(24, 32)]), art)
	draw_colored_polygon(PackedVector2Array([Vector2(21, 14), Vector2(25, 14), Vector2(21, 30), Vector2(17, 30)]), Color(art, art.a * 0.65))
	draw_colored_polygon(PackedVector2Array([Vector2(14, 17), Vector2(17, 17), Vector2(14, 28), Vector2(11, 28)]), Color(art, art.a * 0.35))


## 枠のまわりの、外へ薄くなる光。
func _draw_glow(reach: float, strength: float) -> void:
	for i: int in 4:
		draw_polyline(EDGE, Shapes.color(LIGHT, 0.16 * strength), 3.0 + 2.0 * reach * (i + 1) / 4.0, true)


## 光っている間の、明るくした色。
static func _lit(rgb: int, light: float) -> Color:
	var bright: float = 1.0 + 1.5 * light
	var color: Color = Shapes.color(rgb)
	return Color(minf(1.0, color.r * bright), minf(1.0, color.g * bright), minf(1.0, color.b * bright))

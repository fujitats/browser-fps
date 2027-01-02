class_name SkillSelect
extends Control
## Tab で出る、スキルを選ぶ画面。試合は止めず、移動も続けられる。照準のまわりを隠さないよう、下のほうに並べる。
## 試合中はマウスを固定しているので、投票の画面と同じく、矢印もここで描いて動かす。

signal chosen(kind: Skill.Kind)

## 1280×720 の窓での大きさ
const BASE: Vector2 = Vector2(1280.0, 720.0)
const MAX_SCALE: float = 2.0
const CARD: Vector2 = Vector2(232.0, 148.0)
const GAP: float = 14.0
## カードの上の端の、画面の高さに対する割合
const TOP: float = 0.6
const HEAD: float = 34.0
const FOOT: float = 30.0

var _scale: float = 1.0
var _now: Skill.Kind = Skill.Kind.SCAN
var _wait: int = 0
var _pointer: Vector2 = Vector2.ZERO
## 矢印を描くか。マウスが固定されていなければ、本物の矢印が見えている
var _draws_pointer: bool = true


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	resized.connect(queue_redraw)


## 矢印は照準の所から始める。続けて押したクリックで、すぐに選んでしまわないようにする。
func open() -> void:
	visible = true
	_pointer = size / 2.0
	_draws_pointer = true


func close() -> void:
	visible = false


## now は今のスキル、wait は次に使えるまでの秒。
func show_state(now: Skill.Kind, wait: float) -> void:
	_now = now
	_wait = ceili(wait)
	queue_redraw()


## 開いている間の操作。使ったものなら true。移動などのキーは使わないので、そのまま試合に届く。held は、マウスが固定されているか。
func take(event: InputEvent, held: bool) -> bool:
	if event is InputEventKey and event.pressed:
		var digit: int = RoundVote.digit_of((event as InputEventKey).physical_keycode)
		if digit < 1 or digit > Skill.KEYS.size():
			return false
		_choose((digit - 1) as Skill.Kind)
		return true
	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		_pointer = (_pointer + motion.relative if held else motion.position).clamp(Vector2.ZERO, size)
		_draws_pointer = held
		queue_redraw()
		return true
	if event is InputEventMouseButton and event.pressed:
		if not held: # 固定が外れているときは、このクリックで取り直させる
			_pointer = (event as InputEventMouseButton).position
		if event.button_index == MOUSE_BUTTON_LEFT and pointed() >= 0:
			_choose(pointed() as Skill.Kind)
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]: # カードの外なら、替えずに閉じる
			close()
		return held
	return false


func _choose(kind: Skill.Kind) -> void:
	close()
	chosen.emit(kind)


## 矢印の下のスキルの番号。なければ -1。
func pointed() -> int:
	for i: int in Skill.KEYS.size():
		if card(i).has_point(_pointer):
			return i
	return -1


## i 番目のカードの場所。
func card(i: int) -> Rect2:
	var count: int = Skill.KEYS.size()
	var wide: float = count * (CARD.x + GAP) - GAP
	_scale = minf(MAX_SCALE, minf(size.x / BASE.x, size.y / BASE.y))
	var left: float = (size.x - wide * _scale) / 2.0
	return Rect2(Vector2(left + i * (CARD.x + GAP) * _scale, size.y * TOP), CARD * _scale)


func _draw() -> void:
	var first: Rect2 = card(0)
	var k: float = _scale
	var band: Rect2 = Rect2(0.0, first.position.y - HEAD * k, size.x, (HEAD + CARD.y + FOOT) * k)
	draw_rect(band, Color(Shapes.color(MenuLook.BACK), 0.72))
	var head: String = "スキルを選ぶ"
	if _wait > 0:
		head += "　次に使えるまで %d秒（替えても変わりません）" % _wait
	_text(head, Vector2(0.0, band.position.y + 23.0 * k), size.x, 17.0, MenuLook.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	for i: int in Skill.KEYS.size():
		_draw_card(i as Skill.Kind, card(i))
	_text("クリックか数字キーで選ぶ　Tab で閉じる　（試合は続いています）", Vector2(0.0, band.end.y - 10.0 * k), size.x, 14.0, MenuLook.SOFT, HORIZONTAL_ALIGNMENT_CENTER)
	if _draws_pointer:
		RoundVote.draw_arrow(self, _pointer, maxf(1.0, k))


func _draw_card(kind: Skill.Kind, rect: Rect2) -> void:
	var k: float = _scale
	var mine: bool = kind == _now
	var strong: int = MenuLook.DARK_TEXT if mine else MenuLook.TEXT
	draw_rect(rect, Shapes.color(MenuLook.LIT if mine else MenuLook.BLOCK))
	var depth: float = 5.0 * k
	draw_rect(Rect2(rect.position.x, rect.end.y - depth, rect.size.x, depth), Shapes.color(MenuLook.LIT_SIDE if mine else MenuLook.BLOCK_SIDE))
	draw_set_transform(rect.position + Vector2(8.0, 6.0) * k, 0.0, Vector2(k, k) * 1.25)
	SkillArt.draw(self, kind, Shapes.color(strong))
	draw_set_transform(Vector2.ZERO)
	var cap: Rect2 = Rect2(rect.end.x - 38.0 * k, rect.position.y + 12.0 * k, 26.0 * k, 26.0 * k)
	draw_rect(cap, Shapes.color(MenuLook.BLOCK_SIDE))
	_text(str(kind + 1), cap.position + Vector2(0.0, 19.0 * k), cap.size.x, 16.0, MenuLook.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	var x: float = rect.position.x + 14.0 * k
	_text(SkillArt.NAMES[kind], Vector2(x, rect.position.y + 88.0 * k), rect.size.x - 28.0 * k, 19.0, strong)
	if mine:
		_text("使用中", Vector2(x, rect.position.y + 88.0 * k), rect.size.x - 28.0 * k, 13.0, RoundVote.DARK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	for i: int in SkillArt.NOTES[kind].size():
		_text(SkillArt.NOTES[kind][i], Vector2(x, rect.position.y + (110.0 + 18.0 * i) * k), rect.size.x - 28.0 * k, 13.0, RoundVote.DARK_SOFT if mine else MenuLook.SOFT)
	if kind == pointed():
		var thick: float = maxf(1.0, roundf(3.0 * k))
		draw_rect(rect.grow(-thick / 2.0), Shapes.color(MenuLook.OUTLINE), false, thick)


## at は左端と、文字の下の線。幅に入らなければ縮める。
func _text(text: String, at: Vector2, width: float, font_size: float, rgb: int, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font: Font = get_theme_default_font()
	var fitted: int = maxi(1, roundi(font_size * _scale))
	var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fitted).x
	if wide > width:
		fitted = maxi(1, floori(fitted * width / wide))
	draw_string(font, at, text, align, width, fitted, Shapes.color(rgb))

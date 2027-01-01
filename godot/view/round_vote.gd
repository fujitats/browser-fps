class_name RoundVote
extends Control
## 次のマップを選ぶ投票の画面。登録されているすべてのマップを、真上から見た絵・名前・今の票の数で並べる。
## 試合中はマウスを固定しているので、矢印もここで描いて動かす。票を送るのは Main。

## 灰色のブロックの見た目。白いものは自分が選んだマップで、赤い輪郭線は矢印を合わせたものにだけ付ける
const BACK: int = 0x121212
const BLOCK: int = 0x3d3d3d
const BLOCK_SIDE: int = 0x262626
const LIT: int = 0xececec
const LIT_SIDE: int = 0x9a9a9a
const TEXT: int = 0xf0f0f0
const SOFT: int = 0xb4b4b4
const DARK_TEXT: int = 0x141414
const DARK_SOFT: int = 0x4a4a4a
const OUTLINE: int = 0xff1414

## 1280×720 の窓での大きさ。ほかの窓では、文字も余白も同じ割合で変える
const BASE: Vector2 = Vector2(1280.0, 720.0)
const MAX_SCALE: float = 2.0
const CARD: Vector2 = Vector2(372.0, 176.0)
const GAP: float = 16.0
const PAD: float = 12.0
const COLUMNS: int = 3
## カードの並びの上と下に、文字のために空ける高さ
const HEAD: float = 112.0
const FOOT: float = 76.0
const MARGIN: float = 24.0
## 締め切りまでがこの秒数になったら、色を変える
const HURRY_SECONDS: int = 3
## マップの絵の細かさ(1m あたりの画素)
const DOTS: int = 4


## マップ1つ分。
class Card extends RefCounted:
	var number: int
	var rect: Rect2
	var picture: ImageTexture
	var votes: int = 0


var _cards: Array[Card] = []
var _scale: float = 1.0
var _seconds: int = 0
var _mine: int = 0
var _now_map: int = 0
var _voted: int = 0
var _people: int = 0
var _pointer: Vector2 = Vector2.ZERO
## 矢印を描くか。マウスが固定されていなければ、本物の矢印が見えている
var _draws_pointer: bool = true


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	visibility_changed.connect(_start)


## 出るたびに、矢印をカードの下に戻す。真ん中に置くと、試合の続きで押したクリックで投票してしまう。
func _start() -> void:
	if visible:
		_fit()
		put_pointer(Vector2(size.x / 2.0, size.y - MARGIN * _scale), true)


func show_vote(snapshot: Snapshot, my_id: int) -> void:
	if _cards.is_empty():
		for number: int in Arena.numbers():
			var card: Card = Card.new()
			card.number = number
			card.picture = ImageTexture.create_from_image(picture_of(number))
			_cards.append(card)
		_fit()
	var counts: Dictionary[int, int] = MapVote.count(snapshot.votes())
	for card: Card in _cards:
		card.votes = counts[card.number]
	_seconds = ceili(snapshot.clock.left)
	_now_map = snapshot.map
	_mine = snapshot.find(my_id).vote
	_people = 0
	_voted = 0
	for p: Snapshot.PlayerView in snapshot.players:
		_people += int(not p.bot)
		_voted += int(p.vote != 0)
	queue_redraw()


## マップがいくつあっても、窓に収まる大きさにする。
func _fit() -> void:
	var columns: int = clampi(_cards.size(), 1, COLUMNS)
	var rows: int = maxi(1, ceili(_cards.size() / float(columns)))
	var grid: Vector2 = Vector2(columns, rows) * (CARD + Vector2(GAP, GAP)) - Vector2(GAP, GAP)
	var need: Vector2 = (grid + Vector2(MARGIN * 2.0, HEAD + FOOT + MARGIN * 2.0)).max(BASE)
	_scale = minf(MAX_SCALE, minf(size.x / need.x, size.y / need.y))
	var top: float = (size.y - (HEAD + grid.y + FOOT) * _scale) / 2.0 + HEAD * _scale
	for i: int in _cards.size():
		var in_row: int = mini(columns, _cards.size() - floori(i / float(columns)) * columns)
		var left: float = (size.x - (in_row * (CARD.x + GAP) - GAP) * _scale) / 2.0
		_cards[i].rect = Rect2(Vector2(left, top) + Vector2(i % columns, floori(i / float(columns))) * (CARD + Vector2(GAP, GAP)) * _scale, CARD * _scale)
	queue_redraw()


func move_pointer(by: Vector2) -> void:
	put_pointer(_pointer + by, true)


func put_pointer(at: Vector2, drawn: bool) -> void:
	_pointer = at.clamp(Vector2.ZERO, size)
	_draws_pointer = drawn
	queue_redraw()


## 矢印の下のマップの番号。なければ 0。
func pointed() -> int:
	for card: Card in _cards:
		if card.rect.has_point(_pointer):
			return card.number
	return 0


## 数字キーの数字。上の列とテンキーのどちらでもよい。数字キーでなければ 0。
static func digit_of(key: Key) -> int:
	if key >= KEY_1 and key <= KEY_9:
		return key - KEY_0
	return key - KEY_KP_0 if key >= KEY_KP_1 and key <= KEY_KP_9 else 0


## 決まったわけ。次のラウンドの初めに、マップの名前と一緒に出す。
static func reason(snapshot: Snapshot) -> String:
	var votes: Array[int] = snapshot.votes()
	var first: Array[int] = MapVote.leaders(votes)
	var most: int = votes.count(first[0])
	if most == 0:
		return "投票がなかったので、ランダムに決まりました"
	if not first.has(snapshot.map): # 投票した人が、決まった後に部屋を出た
		return "投票で決まりました"
	return "投票で決まりました（%d票）" % most if first.size() == 1 else "%d票ずつで並んだので、ランダムに決まりました" % most


static func news_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(Shapes.color(BACK), 0.85)
	style.border_color = Shapes.color(LIT)
	style.border_width_left = 4
	style.anti_aliasing = false
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 8.0
	return style


## マップを真上から見た絵。高い所ほど明るくする。
static func picture_of(number: int) -> Image:
	var side: int = Arena.SIZE * DOTS
	var image: Image = Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	image.fill(Shapes.color(MapLook.of(number).ground).darkened(0.35))
	var boxes: Array[MapBox] = Arena.boxes_of(number).duplicate()
	boxes.sort_custom(func(a: MapBox, b: MapBox) -> bool: return a.y1 < b.y1)
	var tallest: float = maxf(1.0, boxes[-1].y1)
	for b: MapBox in boxes:
		var at: Vector2i = Vector2i(roundi((b.x0 + Arena.HALF) * DOTS), roundi((b.z0 + Arena.HALF) * DOTS))
		var rect: Rect2i = Rect2i(at, Vector2i(roundi((b.x1 - b.x0) * DOTS), roundi((b.z1 - b.z0) * DOTS)))
		var face: Color = Shapes.color(b.color).darkened(0.35 * (1.0 - b.y1 / tallest))
		image.fill_rect(rect, face.darkened(0.45))
		image.fill_rect(rect.grow(-1), face)
	return image


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(Shapes.color(BACK), 0.82))
	if _cards.is_empty():
		return
	var k: float = _scale
	var top: float = _cards[0].rect.position.y - HEAD * k
	_line("次のマップに投票", top + 34.0 * k, 30.0, TEXT)
	_line("締め切りまで %d秒" % _seconds, top + 68.0 * k, 22.0, Hud.WARM_COLOR if _seconds <= HURRY_SECONDS else TEXT)
	_line("%d人中 %d人が投票しました" % [_people, _voted], top + 94.0 * k, 15.0, SOFT)
	for card: Card in _cards:
		_draw_card(card)
	var bottom: float = _cards[-1].rect.end.y
	_line("クリックか数字キーで選びます。締め切りまで、何度でも選び直せます。", bottom + 34.0 * k, 16.0, TEXT)
	_line("いちばん票の多いマップになります。同じ票数のときと、投票がないときは、ランダムに決まります。", bottom + 60.0 * k, 14.0, SOFT)
	if _draws_pointer:
		_draw_pointer()


func _draw_card(card: Card) -> void:
	var k: float = _scale
	var mine: bool = card.number == _mine
	draw_rect(card.rect, Shapes.color(LIT if mine else BLOCK))
	var depth: float = 5.0 * k
	draw_rect(Rect2(card.rect.position.x, card.rect.end.y - depth, card.rect.size.x, depth), Shapes.color(LIT_SIDE if mine else BLOCK_SIDE))
	var side: float = card.rect.size.y - PAD * 2.0 * k - depth
	var at: Vector2 = card.rect.position + Vector2(PAD, PAD) * k
	draw_texture_rect(card.picture, Rect2(at, Vector2(side, side)), false)
	var strong: int = DARK_TEXT if mine else TEXT
	var soft: int = DARK_SOFT if mine else SOFT
	var x: float = at.x + side + 16.0 * k
	var right: float = card.rect.end.x - PAD * k
	var name_x: float = x
	if card.number <= 9:
		var cap: Rect2 = Rect2(x, at.y + 2.0 * k, 26.0 * k, 26.0 * k)
		draw_rect(cap, Shapes.color(BLOCK_SIDE))
		_text(str(card.number), Vector2(cap.position.x, cap.position.y + 19.0 * k), cap.size.x, 16.0, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		name_x = cap.end.x + 8.0 * k
	_text(Arena.name_of(card.number), Vector2(name_x, at.y + 22.0 * k), right - name_x, 20.0, strong)
	if card.number == _now_map:
		_text("今と同じマップ", Vector2(x, at.y + 50.0 * k), right - x, 14.0, soft)
	_text("%d票" % card.votes, Vector2(x, at.y + 104.0 * k), right - x, 36.0, strong)
	if mine:
		_text("あなたが選んだマップ", Vector2(x, at.y + 134.0 * k), right - x, 14.0, soft)
	if card.number == pointed():
		var thick: float = maxf(1.0, roundf(3.0 * k))
		draw_rect(card.rect.grow(-thick / 2.0), Shapes.color(OUTLINE), false, thick)


func _line(text: String, baseline: float, font_size: float, rgb: int) -> void:
	_text(text, Vector2(0.0, baseline), size.x, font_size, rgb, HORIZONTAL_ALIGNMENT_CENTER)


## at は左端と、文字の下の線。幅に入らなければ、入る大きさまで縮める。
func _text(text: String, at: Vector2, width: float, font_size: float, rgb: int, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font: Font = get_theme_default_font()
	var fitted: int = maxi(1, roundi(font_size * _scale))
	var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fitted).x
	if wide > width:
		fitted = maxi(1, floori(fitted * width / wide))
	draw_string(font, at, text, align, width, fitted, Shapes.color(rgb))


func _draw_pointer() -> void:
	var k: float = maxf(1.0, _scale)
	var shape: PackedVector2Array = PackedVector2Array()
	for corner: Vector2 in [Vector2(0, 0), Vector2(0, 21), Vector2(5, 16), Vector2(9, 24), Vector2(12, 22.5), Vector2(8.5, 15), Vector2(15, 15)]:
		shape.append(_pointer + corner * k)
	draw_colored_polygon(shape, Color.WHITE)
	shape.append(shape[0])
	draw_polyline(shape, Color.BLACK, 1.5 * k)

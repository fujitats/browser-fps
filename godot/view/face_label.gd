class_name FaceLabel
extends Label
## 名前の左に、その人のスキンの顔を出す文字。文の中の顔の所に空きを入れ、そこに顔を描くので、折り返しても幅を測っても文字と一緒に動く。

## 顔の所に入れる空き。全角の空白が顔、その後が名前との間
const ROOM: String = "\u3000 "

## 顔の所(文字の番号)と、その人の見た目
var _looks: Dictionary[int, SkinLook] = {}
var _parts: Array = []


func _init() -> void:
	autowrap_trim_flags = 0 # 折り返した行の初めに顔が来ても、空きを詰めない


## parts は、文字(String)と、顔を出す所に置く見た目(SkinLook)を順に並べたもの。null は飛ばす。
func tell(parts: Array) -> void:
	_parts = parts
	_write([])


## いまの幅で折り返したとき、顔だけが前の行の終わりに残る所は、顔の前で改行する。幅を変えた後に呼ぶ。
func keep_names() -> void:
	var breaks: Array[int] = []
	_write(breaks)
	for i: int in _looks.size():
		var at: int = _looks.keys()[i]
		if get_character_bounds(at).position.y != get_character_bounds(at + ROOM.length()).position.y:
			breaks.append(i)
			_write(breaks)


## breaks は、前で改行する顔(何番目か)。
func _write(breaks: Array[int]) -> void:
	_looks.clear()
	var told: String = ""
	for part: Variant in _parts:
		if part is SkinLook:
			if breaks.has(_looks.size()):
				told += "\n"
			_looks[told.length()] = part
			told += ROOM
		elif part != null:
			told += str(part)
	text = told
	queue_redraw()


func looks() -> Array[SkinLook]:
	return _looks.values()


## 顔の空きを除いた文字。
func words() -> String:
	var left: String = text
	var places: Array = _looks.keys()
	places.reverse()
	for at: int in places:
		left = left.erase(at, ROOM.length())
	return left


## 顔を描く四角。at は文字の番号。
func face_rect(at: int) -> Rect2:
	var room: Rect2 = get_character_bounds(at)
	var extent: Vector2 = SkinArt.icon_size(get_theme_font_size("font_size"))
	return Rect2((room.get_center() - extent / 2.0).round(), extent)


func _draw() -> void:
	for at: int in _looks:
		var rect: Rect2 = face_rect(at)
		draw_rect(rect.grow(1.0), Shapes.color(MenuLook.DARK_TEXT, 0.85)) # 明るい背景でも暗い背景でも、顔の形が分かる縁
		draw_texture(SkinArt.icon(_looks[at], roundi(rect.size.x)), rect.position)

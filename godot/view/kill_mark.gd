class_name KillMark
extends Control
## 倒した瞬間に、照準のまわりと画面の縁に出す印。大きさと強さは KillStyle が決め、色は銀色にそろえる(色が付くのは、体の爆発だけ)。照準の真ん中は空けておく。
## 照準の右には、入った点と、その上に続けて倒した数を出す。

## 続けて倒した数と、入った点を出しておく秒
const COUNT_SECONDS: float = 1.6
## 印の大きさを決めたときの画面の高さ。これより低い画面では縮める
const FULL_HEIGHT: float = 720.0
const GLOW_DEPTH: float = 130.0

var _style: KillStyle = null
var _count: int = 0
var _gained: int = 0
var _age: float = INF


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## count は続けて倒した数。2 から文字を出す。gained は入った点で、0 なら出さない。
## 一射で何人か倒したときは、続けて呼ばれる。点は合計を、派手さは懸賞金のほうを見せる。
func strike(style: KillStyle, count: int, gained: int = 0) -> void:
	var together: bool = _age == 0.0
	_style = _style if together and _style.rings > style.rings else style
	_count = count
	_gained = gained + (_gained if together else 0)
	_age = 0.0
	queue_redraw()


func clear() -> void:
	_age = INF
	queue_redraw()


func is_shown() -> bool:
	return _style != null and _age < maxf(_style.seconds, COUNT_SECONDS if _count >= 2 or _gained > 0 else 0.0)


func update(dt: float) -> void:
	if is_shown():
		_age += dt
		queue_redraw()


func _draw() -> void:
	if not is_shown():
		return
	var center: Vector2 = size / 2.0
	var unit: float = minf(1.0, size.y / FULL_HEIGHT)
	var left: float = clampf(1.0 - (_age - KillStyle.HOLD) / (_style.seconds - KillStyle.HOLD), 0.0, 1.0)
	if left > 0.0:
		if _style.glow > 0.0:
			AimOverlay.draw_edge(self, Shapes.color(MenuLook.LIT, _style.glow * left * left), GLOW_DEPTH * unit)
		_draw_mark(center, _style.mark * unit, left)
		_draw_rings(center, _style.mark * unit)
	_draw_words(center, unit)


## 斜めの4本の太い線が外から打ち込まれ、少し止まってから広がって消える。段階が上がると、外へ伸びる線が増える。
func _draw_mark(center: Vector2, reach: float, left: float) -> void:
	var out: float = 1.0 - left
	var near: float = reach * (0.5 + 0.35 * out)
	var far: float = near + reach * (0.35 + 0.65 * left)
	var color: Color = Shapes.color(MenuLook.LIT, left)
	var dark: Color = Color(0.0, 0.0, 0.0, 0.6 * left)
	var width: float = maxf(2.0, reach * 0.17 * left)
	for i: int in 4:
		var way: Vector2 = Vector2.from_angle(PI / 4.0 + i * PI / 2.0)
		draw_line(center + way * (near - 1.5), center + way * (far + 1.5), dark, width + 3.0, true)
		draw_line(center + way * near, center + way * far, color, width, true)
	for i: int in _style.rays:
		var way: Vector2 = Vector2.from_angle((i + 0.5) * TAU / _style.rays)
		var from: float = reach * (1.45 + 1.0 * out)
		draw_line(center + way * from, center + way * (from + reach * (0.3 + 0.25 * (i % 2)) * left), color, maxf(1.5, width * 0.45), true)


## 照準から、輪が1つずつ遅れて外へ広がる。
func _draw_rings(center: Vector2, reach: float) -> void:
	for i: int in _style.rings:
		var far: float = (_age - KillStyle.HOLD - i * 0.13) / (_style.seconds - KillStyle.HOLD - (_style.rings - 1) * 0.13)
		if far <= 0.0 or far >= 1.0:
			continue
		var grown: float = 1.0 - (1.0 - far) ** 3.0
		var radius: float = reach * (1.3 + 3.4 * grown)
		var faded: float = (1.0 - far) ** 2.0
		draw_arc(center, radius, 0.0, TAU, 72, Color(0.0, 0.0, 0.0, 0.5 * faded), reach * 0.16 * (1.0 - far) + 3.0, true)
		draw_arc(center, radius, 0.0, TAU, 72, Shapes.color(MenuLook.LIT, faded), maxf(1.5, reach * 0.16 * (1.0 - far)), true)


## 入った点は、いつも照準と同じ高さに出す。懸賞金のときは大きくし、得点の表と同じ的の印を前に付ける。
func _draw_words(center: Vector2, unit: float) -> void:
	var fade: float = clampf((COUNT_SECONDS - _age) / 0.4, 0.0, 1.0)
	var pop: float = 1.0 + 0.5 * exp(-_age * 14.0)
	var font: Font = get_theme_default_font()
	var font_size: int = maxi(9, roundi((16.0 + _style.mark * 0.28) * unit * pop))
	var side: float = center.x + _style.mark * 1.9 * unit + 8.0
	var wanted: bool = _style.rings > 0
	var gain_size: int = roundi(font_size * 1.4) if wanted else font_size
	if _gained > 0:
		var from: float = side
		if wanted:
			var icon: float = gain_size * 0.95
			BountyMark.draw_on(self, Rect2(side, center.y - icon / 2.0, icon, icon), fade)
			from += icon + gain_size * 0.25
		_draw_text(font, Vector2(from, center.y + gain_size * 0.35), Points.gain_text(_gained), gain_size, fade)
	if _count >= 2:
		var above: float = gain_size * 0.5 + font_size * 0.5 if _gained > 0 else 0.0
		_draw_text(font, Vector2(side, center.y + font_size * 0.35 - above), "%d 連続" % _count, font_size, fade)


func _draw_text(font: Font, at: Vector2, text: String, font_size: int, fade: float) -> void:
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0.0, 0.0, 0.0, 0.7 * fade))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Shapes.color(MenuLook.LIT, fade))

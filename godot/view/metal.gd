class_name Metal
extends RefCounted
## 画面の部品に使う、磨いた金属(クローム)の質感。明るさの元は MenuLook の色で、ここは光の当たり方だけを決める。
## 面は小さな絵を1枚作って引き伸ばし、文字は上下の明暗を掛けるだけなので、毎コマの計算は増えない。

## 面の明るさ(上から下への割合と、元の色に掛ける倍率)。真ん中で急に暗くして、地平線が映ったように見せる
const SHINE: Array[Vector2] = [Vector2(0.0, 1.0), Vector2(0.48, 0.9), Vector2(0.52, 0.78), Vector2(1.0, 0.94)]
## 大きな土台。上から光が当たり、下ほど暗い
const WALL: Array[Vector2] = [Vector2(0.0, 1.5), Vector2(0.35, 1.0), Vector2(1.0, 0.85)]
## 暗い面と明るい面の、SHINE に掛ける強さ
const DARK_GAIN: float = 1.25
const LIT_GAIN: float = 1.08
## 絵の、縁を除いた高さ
const ROWS: int = 64
## 絵の、縁を除いた幅。狭いと、引き伸ばしたときに縁の色が面へにじむ
const WIDE: int = 128
## 文字の上から下への明暗
const TEXT_SHADER: String = "
shader_type canvas_item;
uniform float tall = 1.0;
varying float down;
void vertex() { down = VERTEX.y / tall; }
void fragment() {
	float upper = mix(1.0, 0.68, smoothstep(0.3, 0.55, down));
	float lower = mix(0.86, 1.0, smoothstep(0.55, 0.72, down));
	COLOR.rgb *= down < 0.55 ? upper : lower;
}
"

## 作った面。同じ色と太さなら使い回す
static var _faces: Dictionary[String, ImageTexture] = {}
static var _text_shader: Shader = null


## 上の縁が光り、下に厚み(side、depth 画素)が見えるブロック。ring が 1 以上なら、選んでいる印の二重の縁(外が明るく、内が暗い)を付ける。
static func block(face: int, side: int, k: float, depth: float = 0.0, ring: float = 0.0) -> StyleBoxTexture:
	return _box(face, side, maxi(1, roundi(k)), roundi(depth * k), roundi(ring * k), true)


## 選んでいる印の、二重の縁だけ。
static func ring(k: float, thick: float = 2.0) -> StyleBoxTexture:
	var box: StyleBoxTexture = _box(MenuLook.BLOCK, MenuLook.BLOCK, maxi(1, roundi(k)), 0, maxi(1, roundi(thick * k)), false)
	box.draw_center = false
	return box


## 画面の土台。上が明るい鉄の板で、縁が細く光る。
static func wall(face: int, alpha: float, k: float) -> StyleBoxTexture:
	var line: int = maxi(1, roundi(k))
	var key: String = "wall %x %.2f %d" % [face, alpha, line]
	if not _faces.has(key):
		var image: Image = Image.create_empty(line * 2 + WIDE, ROWS + line * 2, false, Image.FORMAT_RGBA8)
		image.fill(Shapes.color(MenuLook.LIT_SIDE, alpha))
		for y: int in ROWS:
			image.fill_rect(Rect2i(line, line + y, WIDE, 1), Color(_dim(face, at(WALL, (y + 0.5) / ROWS)), alpha))
		_faces[key] = ImageTexture.create_from_image(image)
	return _slice(_faces[key], line, line, line)


## 文字を金属に見せる。元の文字の色に明暗を掛けるので、意味のある色はそのまま分かる。
static func polish(label: Label) -> void:
	if _text_shader == null:
		_text_shader = Shader.new()
		_text_shader.code = TEXT_SHADER
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = _text_shader
	label.material = material
	var fit: Callable = func() -> void: material.set_shader_parameter("tall", maxf(1.0, label.size.y))
	label.resized.connect(fit)
	fit.call()


## 上下に明暗の付いた多角形。
static func fill(on: CanvasItem, points: PackedVector2Array, top: Color, bottom: Color) -> void:
	var low: float = INF
	var high: float = -INF
	for point: Vector2 in points:
		low = minf(low, point.y)
		high = maxf(high, point.y)
	var colors: PackedColorArray = PackedColorArray()
	for point: Vector2 in points:
		colors.append(top.lerp(bottom, (point.y - low) / maxf(0.001, high - low)))
	on.draw_polygon(points, colors)


## 金属の面の、上から down(0〜1)の所の明るさ。
static func at(stops: Array[Vector2], down: float) -> float:
	for i: int in stops.size() - 1:
		if down <= stops[i + 1].x:
			return lerpf(stops[i].y, stops[i + 1].y, clampf(inverse_lerp(stops[i].x, stops[i + 1].x, down), 0.0, 1.0))
	return stops[-1].y


## 面の明るさ。down は上からの割合。
static func shade(face: int, down: float) -> Color:
	return _dim(face, at(SHINE, down) * (LIT_GAIN if Shapes.color(face).v > 0.5 else DARK_GAIN))


static func _dim(rgb: int, by: float) -> Color:
	var color: Color = Shapes.color(rgb)
	return Color(minf(1.0, color.r * by), minf(1.0, color.g * by), minf(1.0, color.b * by))


static func _box(face: int, side: int, line: int, depth: int, thick: int, filled: bool) -> StyleBoxTexture:
	var edge: int = thick * 2 if thick > 0 else line
	var foot: int = edge if thick > 0 else maxi(line, depth)
	var key: String = "%x %x %d %d %d %s" % [face, side, line, depth, thick, filled]
	if not _faces.has(key):
		var image: Image = Image.create_empty(edge * 2 + WIDE, edge + ROWS + foot, false, Image.FORMAT_RGBA8)
		var whole: Rect2i = Rect2i(Vector2i.ZERO, image.get_size())
		if thick > 0:
			image.fill(Color.WHITE)
			image.fill_rect(whole.grow(-thick), Shapes.color(MenuLook.WELL))
		else:
			for y: int in ROWS:
				image.fill_rect(Rect2i(0, edge + y, whole.size.x, 1), shade(face, (y + 0.5) / ROWS).lightened(0.12))
			image.fill_rect(Rect2i(0, 0, whole.size.x, edge), Shapes.color(face).lightened(0.5))
			image.fill_rect(Rect2i(0, edge + ROWS, whole.size.x, foot), Shapes.color(side))
		for y: int in ROWS:
			image.fill_rect(Rect2i(edge, edge + y, WIDE, 1), shade(face, (y + 0.5) / ROWS) if filled else Color.TRANSPARENT)
		_faces[key] = ImageTexture.create_from_image(image)
	return _slice(_faces[key], edge, edge, foot)


static func _slice(texture: Texture2D, across: int, top: int, bottom: int) -> StyleBoxTexture:
	var box: StyleBoxTexture = StyleBoxTexture.new()
	box.texture = texture
	box.texture_margin_left = across
	box.texture_margin_right = across
	box.texture_margin_top = top
	box.texture_margin_bottom = bottom
	return box

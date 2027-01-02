class_name Metal
extends RefCounted
## 画面の部品に使う、磨いた金属(クローム)の質感。明るさの元は MenuLook の色で、ここは光の当たり方だけを決める。
## 面は小さな絵を1枚作って引き伸ばし、文字は上下の明暗を掛けるだけなので、毎コマの計算は増えない。

## 面の明るさ(上から下への割合と、元の色に掛ける倍率)。真ん中で急に暗くして、地平線が映ったように見せる
const SHINE: Array[Vector2] = [Vector2(0.0, 1.0), Vector2(0.48, 0.9), Vector2(0.52, 0.78), Vector2(1.0, 0.94)]
## 大きな土台。上から光が当たり、下ほど暗い
const WALL: Array[Vector2] = [Vector2(0.0, 1.45), Vector2(0.35, 1.0), Vector2(1.0, 0.75)]
## 土台に映る斜めの光(場所、幅、足す明るさ)。上の文字が読める明るさまでにする
const SHEEN: Array[Vector3] = [Vector3(0.38, 0.12, 0.085), Vector3(0.62, 0.035, 0.06), Vector3(1.05, 0.1, 0.035)]
## 土台の、外へ落とす影・金属の枠・枠の内側の影の幅と、切り落とす角の大きさ(1280×720 の窓での画素)
const SHADOW: int = 14
const FRAME: int = 5
const INNER: int = 8
const CUT: int = 12
## 土台の絵の、縁を除いた幅と高さ。なめらかな明暗だけなので、小さくてよい
const SHEET: int = 64
## 暗い面と明るい面の、SHINE に掛ける強さ
const DARK_GAIN: float = 1.25
const LIT_GAIN: float = 1.08
## 絵の、縁を除いた高さ
const ROWS: int = 64
## 絵の、縁を除いた幅。狭いと、引き伸ばしたときに縁の色が面へにじむ
const WIDE: int = 128
## 文字の上から下への明暗。rich なら地平線の映り込みを深くし、斜めの光を重ねる
const TEXT_SHADER: String = "
shader_type canvas_item;
uniform float tall = 1.0;
uniform float rich = 0.0;
varying vec2 at;
void vertex() { at = VERTEX / tall; }
void fragment() {
	float upper = mix(1.0, mix(0.68, 0.56, rich), smoothstep(0.3, 0.55, at.y));
	float lower = mix(mix(0.86, 0.72, rich), 1.0, smoothstep(0.55, 0.72, at.y));
	float light = at.y < 0.55 ? upper : lower;
	float glint = smoothstep(0.8, 1.0, sin(at.x * 1.5 + at.y * 1.2));
	COLOR.rgb *= mix(light, 1.08, glint * rich * 0.8);
}
"

## 作った面。同じ色と太さなら使い回す
static var _faces: Dictionary[String, ImageTexture] = {}
static var _text_shader: Shader = null


## 磨いた面に、上が明るく下が side の色の細い縁を付けた棒。押すものには使わない(押すものは平らにする)。
static func block(face: int, side: int, k: float) -> StyleBoxTexture:
	var line: int = maxi(1, roundi(k))
	var key: String = "block %x %x %d" % [face, side, line]
	if not _faces.has(key):
		var image: Image = Image.create_empty(line * 2 + WIDE, line * 2 + ROWS, false, Image.FORMAT_RGBA8)
		for y: int in ROWS:
			image.fill_rect(Rect2i(0, line + y, image.get_width(), 1), shade(face, (y + 0.5) / ROWS).lightened(0.12))
			image.fill_rect(Rect2i(line, line + y, WIDE, 1), shade(face, (y + 0.5) / ROWS))
		image.fill_rect(Rect2i(0, 0, image.get_width(), line), Shapes.color(face).lightened(0.5))
		image.fill_rect(Rect2i(0, line + ROWS, image.get_width(), line), Shapes.color(side))
		_faces[key] = ImageTexture.create_from_image(image)
	return _slice(_faces[key], line)


## 選んでいる印の、二重の縁(外が明るく、内が暗い)。face を渡すと、中をその色で平らに塗る。
static func ring(k: float, face: int = -1) -> StyleBoxTexture:
	var thick: int = maxi(1, roundi(2.0 * k))
	var key: String = "ring %x %d" % [face, thick]
	if not _faces.has(key):
		var image: Image = Image.create_empty(thick * 4 + WIDE, thick * 4 + WIDE, false, Image.FORMAT_RGBA8)
		var whole: Rect2i = Rect2i(Vector2i.ZERO, image.get_size())
		image.fill(Color.WHITE)
		image.fill_rect(whole.grow(-thick), Shapes.color(MenuLook.WELL))
		image.fill_rect(whole.grow(-thick * 2), Shapes.color(face) if face >= 0 else Color.TRANSPARENT)
		_faces[key] = ImageTexture.create_from_image(image)
	var box: StyleBoxTexture = _slice(_faces[key], thick * 2)
	box.draw_center = face >= 0
	return box


## 画面の土台。磨いた板に斜めの光が映り、面取りした金属の枠と溝が囲み、外へ影が落ちる。
## spread は、中身の外へ広げて描く幅。floating は、窓の端に付かない板で、角を切り落とす。
static func wall(face: int, alpha: float, k: float, spread: float = 0.0, floating: bool = true) -> StyleBoxTexture:
	var line: int = maxi(1, roundi(k))
	var key: String = "wall %x %d %s" % [face, line, floating]
	if not _faces.has(key):
		_faces[key] = ImageTexture.create_from_image(_wall_image(face, line, CUT if floating else 0))
	var box: StyleBoxTexture = _slice(_faces[key], (SHADOW + FRAME + INNER) * line)
	box.set_expand_margin_all(SHADOW * line + spread)
	box.modulate_color = Color(1.0, 1.0, 1.0, alpha) # 濃さだけが違う板は、同じ絵を使い回す
	return box


## 彫った溝の線。上が暗く下が光り、右へ薄くなる。
static func groove(k: float) -> StyleBoxTexture:
	var line: int = maxi(1, roundi(k))
	var key: String = "groove %d" % line
	if not _faces.has(key):
		var image: Image = Image.create_empty(WIDE, line * 2, false, Image.FORMAT_RGBA8)
		for x: int in WIDE:
			var left: float = 1.0 - x / (WIDE - 1.0)
			image.fill_rect(Rect2i(x, 0, 1, line), Color(0.0, 0.0, 0.0, 0.8 * left))
			image.fill_rect(Rect2i(x, line, 1, line), Shapes.color(MenuLook.SOFT, 0.75 * left))
		_faces[key] = ImageTexture.create_from_image(image)
	var box: StyleBoxTexture = StyleBoxTexture.new()
	box.texture = _faces[key]
	box.content_margin_top = line
	box.content_margin_bottom = line
	return box


## 文字を金属に見せる。元の文字の色に明暗を掛けるので、意味のある色はそのまま分かる。rich は、大きな見出しだけに使う。
static func polish(label: Label, rich: bool = false) -> void:
	if _text_shader == null:
		_text_shader = Shader.new()
		_text_shader.code = TEXT_SHADER
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = _text_shader
	material.set_shader_parameter("rich", 1.0 if rich else 0.0)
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


## 土台の絵。画素ごとに、縁からの深さで影・枠・面を描き分ける。作るのは、色と大きさの組ごとに1回だけ。
static func _wall_image(face: int, line: int, cut: int) -> Image:
	var margin: int = (SHADOW + FRAME + INNER) * line
	var side: int = margin * 2 + SHEET
	var image: Image = Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	var first: float = SHADOW * line
	var last: float = side - first
	for y: int in side:
		for x: int in side:
			var at_x: float = minf(x + 0.5 - first, last - x - 0.5)
			var at_y: float = minf(y + 0.5 - first, last - y - 0.5)
			var depth: float = minf(at_x, at_y)
			if cut > 0:
				depth = minf(depth, (at_x + at_y - cut * line) * 0.7071)
			depth /= line
			if depth < 0.0:
				var near: float = clampf(1.0 + depth / SHADOW, 0.0, 1.0)
				image.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.5 * near * near))
				continue
			var across: float = clampf((x + 0.5 - margin) / SHEET, 0.0, 1.0)
			var down: float = clampf((y + 0.5 - margin) / SHEET, 0.0, 1.0)
			if depth < FRAME:
				image.set_pixel(x, y, Shapes.color(0xffffff).darkened(1.0 - _frame(depth, across, down, x + y < side)))
				continue
			var color: Color = sheet(face, across, down).darkened(0.45 * clampf(1.0 - (depth - FRAME) / INNER, 0.0, 1.0))
			image.set_pixel(x, y, color)
	return image


## 枠の明るさ。外から、暗い縁・光る面取り・陰・溝。left_top は光の当たる側。枠に沿っても明暗を付け、まわりが映ったように見せる。
static func _frame(depth: float, across: float, down: float, left_top: bool) -> float:
	if depth < 1.0 or depth >= FRAME - 1.0:
		return 0.03
	var glint: float = 0.5 + 0.5 * cos((across - down) * TAU * 1.5 + 0.9)
	var light: float = lerpf(0.5, 1.0, glint) if left_top else lerpf(0.28, 0.72, glint)
	return light if depth < 3.0 else light * 0.45


## 土台の面の明るさ。across と down は、左上からの割合。
static func sheet(face: int, across: float, down: float) -> Color:
	var color: Color = _dim(face, at(WALL, down))
	var slant: float = across + down * 0.45
	var light: float = 0.0
	for streak: Vector3 in SHEEN:
		light += streak.z * exp(-pow((slant - streak.x) / streak.y, 2.0))
	light *= 1.0 - 0.6 * down
	return Color(color.r + light, color.g + light, color.b + light)


static func _slice(texture: Texture2D, margin: int) -> StyleBoxTexture:
	var box: StyleBoxTexture = StyleBoxTexture.new()
	box.texture = texture
	box.set_texture_margin_all(margin)
	return box

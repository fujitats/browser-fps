class_name SkinTint
extends RefCounted
## 同じスキンの人を見分けるための色違い。番号(Skins.free_tint)ごとに、体の絵・銃・顔の色相を決まった量だけずらす。
## 敵の輪郭や分身の体力など、意味のある色には使わない。

## 色味のない色(白・灰色・黒)は、色相をずらしても変わらないので、ずらす向きの色で薄く染める。その濃さと、黒がつぶれて見えなくならない明るさ
const DYE: float = 0.42
const DARK_DYE: float = 0.7
const DARKEST: float = 0.3
## 色味がこれより弱ければ染めるだけ、これより強ければ色相をずらすだけにし、間はなめらかにつなぐ
const DULL: float = 0.1
const VIVID: float = 0.4
## ずらした先が敵の輪郭の線(Outline の赤とオレンジ)に近い色相(1 で1周。0 の前後)なら、線が埋もれないように色味をここまで弱める
const WARM_FROM: float = -0.06
const WARM_TO: float = 0.13
const WARM_MOST: float = 0.5


## 色相をずらす割合(1 で1周)。続く番号どうしが近い色にならないよう、等分した色の輪を1つ飛ばしで進む。
static func turn_of(tint: int) -> float:
	return fposmod(tint * 2.0 / Skins.TINTS, 1.0)


static func color(from: Color, tint: int) -> Color:
	if tint == 0:
		return from
	var turn: float = turn_of(tint)
	var hue: float = fposmod(from.h + turn, 1.0)
	var warm: bool = hue < WARM_TO or hue > 1.0 + WARM_FROM
	var turned: Color = Color.from_hsv(hue, minf(from.s, WARM_MOST) if warm else from.s, from.v, from.a)
	var dyed: Color = Color.from_hsv(turn, lerpf(DARK_DYE, DYE, from.v), maxf(from.v, DARKEST), from.a)
	return dyed.lerp(turned, smoothstep(DULL, VIVID, from.s))


## 絵の全部の色をずらした新しい絵。同じ色が続くので、色ごとに1回だけ計算する。
static func picture(from: Image, tint: int) -> Image:
	var made: Image = from.duplicate()
	made.clear_mipmaps()
	made.convert(Image.FORMAT_RGBA8)
	var dots: PackedInt32Array = made.get_data().to_int32_array()
	var known: Dictionary[int, int] = {}
	var last: int = 0
	var last_made: int = 0
	var bytes: PackedByteArray = PackedByteArray([0, 0, 0, 0])
	for i: int in dots.size():
		var dot: int = dots[i]
		if dot != last or i == 0:
			last = dot
			if not known.has(dot):
				bytes.encode_s32(0, dot)
				var to: Color = color(Color8(bytes[0], bytes[1], bytes[2], bytes[3]), tint)
				known[dot] = PackedByteArray([to.r8, to.g8, to.b8, to.a8]).decode_s32(0)
			last_made = known[dot]
		dots[i] = last_made
	return Image.create_from_data(made.get_width(), made.get_height(), false, Image.FORMAT_RGBA8, dots.to_byte_array())


## 立体の、頂点に入れた色をずらした新しい立体。
static func mesh(from: ArrayMesh, tint: int) -> ArrayMesh:
	var arrays: Array = from.surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i: int in colors.size():
		colors[i] = color(colors[i], tint)
	arrays[Mesh.ARRAY_COLOR] = colors
	var made: ArrayMesh = ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made

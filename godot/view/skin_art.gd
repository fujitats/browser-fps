class_name SkinArt
extends RefCounted
## スキンの名前と絵。絵は assets/skins/ の SVG で、読み込むときに画像になる。
## 1枚を、上から頭・胴・脚の3段に分ける。1段は箱の6つの面で、左上から 後ろ・右・前、左下から 左・上・下(BoxMesh の並びのまま)。
## いつもの姿(Skins.PLAIN)だけは絵がなく、Avatar が単色で塗る。

enum Part { HEAD, TORSO, LEGS, EYES }

const NAMES: Dictionary[String, String] = {
	"plain": "いつもの姿",
	"black_cat": "黒ねこ", "panda": "パンダ", "shark": "サメ", "owl": "フクロウ",
	"one_eye": "一つ目おばけ", "skeleton": "がいこつ", "mummy": "ミイラ",
	"ninja": "忍者", "astronaut": "宇宙飛行士", "explorer": "探検家",
}
const PARTS: float = 3.0
## 絵の中の、顔の面の左上と大きさ(絵全体を 1 とする)
const FACE: Rect2 = Rect2(2.0 / 3.0, 0.0, 1.0 / 3.0, 1.0 / 6.0)

static var _textures: Dictionary[int, Texture2D] = {}


static func name_of(skin: int) -> String:
	return NAMES[Skins.KEYS[skin]]


static func path_of(skin: int) -> String:
	return "res://assets/skins/%s.svg" % Skins.KEYS[skin]


static func texture(skin: int) -> Texture2D:
	if not _textures.has(skin):
		_textures[skin] = load(path_of(skin))
	return _textures[skin]


## 試合の途中で初めて読んで止まらないよう、先に読んでおく。
static func load_all() -> void:
	for skin: int in range(Skins.PLAIN + 1, Skins.KEYS.size()):
		texture(skin)


## 体の部品に貼る素材。無敵の光り方を1人ずつ変えるので、毎回新しく作る。
static func material(skin: int, part: Part) -> StandardMaterial3D:
	var made: StandardMaterial3D = Shapes.lit(0xffffff)
	made.albedo_texture = texture(skin)
	if part == Part.EYES:
		var seen: Rect2 = _behind_eyes()
		var front: Rect2 = Rect2(2.0 / 3.0, 0.0, 1.0 / 3.0, 1.0 / 2.0) # BoxMesh の前の面
		var fit: Vector2 = seen.size / front.size
		var at: Vector2 = seen.position - front.position * fit
		made.uv1_scale = Vector3(fit.x, fit.y, 1.0)
		made.uv1_offset = Vector3(at.x, at.y, 0.0)
	else:
		made.uv1_scale = Vector3(1.0, 1.0 / PARTS, 1.0)
		made.uv1_offset = Vector3(0.0, part / PARTS, 0.0)
	return made


## 目の板には、その真後ろに隠れる顔の絵を貼る。顔の絵が、板でとぎれずに1枚に見える。
static func _behind_eyes() -> Rect2:
	var share: Vector2 = Vector2(Avatar.EYES.x / Avatar.HEAD.x, Avatar.EYES.y / Avatar.HEAD.y)
	var middle: Vector2 = Vector2(0.5, 0.5 - Avatar.EYES_AT.y / Avatar.HEAD.y)
	return Rect2(FACE.position + (middle - share / 2.0) * FACE.size, share * FACE.size)


## 選ぶ画面に並べる、顔だけの絵。
static func face(skin: int) -> Texture2D:
	var cut: AtlasTexture = AtlasTexture.new()
	if skin == Skins.PLAIN:
		var drawn: Image = Image.create(45, 40, false, Image.FORMAT_RGB8)
		drawn.fill(Shapes.color(Avatar.SKIN_COLOR))
		drawn.fill_rect(Rect2i(4, 12, 37, 10), Shapes.color(Avatar.EYES_COLOR))
		cut.atlas = ImageTexture.create_from_image(drawn)
		return cut
	cut.atlas = texture(skin)
	cut.region = Rect2(FACE.position * cut.atlas.get_size(), FACE.size * cut.atlas.get_size())
	return cut

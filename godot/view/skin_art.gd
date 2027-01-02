class_name SkinArt
extends RefCounted
## スキンの名前と絵。絵は assets/skins/ の SVG で、読み込むときに画像になる。
## 1枚を、上から頭・胴・脚の3段に分ける。1段は箱の6つの面で、左上から 後ろ・右・前、左下から 左・上・下(BoxMesh の並びのまま)。
## いつもの姿(Skins.PLAIN)だけは絵がなく、Avatar が単色で塗る。

enum Part { HEAD, TORSO, LEGS }

const NAMES: Dictionary[String, String] = {
	"plain": "いつもの姿",
	"black_cat": "黒ねこ", "panda": "パンダ", "shark": "サメ", "owl": "フクロウ",
	"one_eye": "一つ目おばけ", "skeleton": "がいこつ", "mummy": "ミイラ",
	"ninja": "忍者", "astronaut": "宇宙飛行士", "explorer": "探検家",
}
const PARTS: float = 3.0
## 絵の中の、顔の面の左上と大きさ(絵全体を 1 とする)
const FACE: Rect2 = Rect2(2.0 / 3.0, 0.0, 1.0 / 3.0, 1.0 / 6.0)

static var _tinted: Dictionary[Vector2i, Texture2D] = {}
## もとの色の顔の絵と、名前の左に出す小さい顔(スキン・色違い・幅ごと)
static var _faces: Dictionary[int, Image] = {}
static var _icons: Dictionary[Vector3i, Texture2D] = {}


static func name_of(skin: int) -> String:
	return NAMES[Skins.KEYS[skin]]


static func path_of(skin: int) -> String:
	return "res://assets/skins/%s.svg" % Skins.KEYS[skin]


## 体に貼る絵。色違いの絵は、初めて使うときに作って持っておく。
static func texture(skin: int, tint: int = 0) -> Texture2D:
	if tint == 0:
		return load(path_of(skin))
	var key: Vector2i = Vector2i(skin, tint)
	if not _tinted.has(key):
		var picture: Image = SkinTint.picture(texture(skin).get_image(), tint)
		picture.generate_mipmaps() # もとの絵と同じく、遠くでちらつかないようにする
		_tinted[key] = ImageTexture.create_from_image(picture)
	return _tinted[key]


## 全部の絵。持っている間は読み直さないので、試合の途中で初めて読んで止まらないよう、先に読んで持っておく。
static func all_textures() -> Array[Texture2D]:
	var all: Array[Texture2D] = []
	for skin: int in range(Skins.PLAIN + 1, Skins.KEYS.size()):
		all.append(texture(skin))
	return all


## いつもの姿の、単色の素材。
static func paint(rgb: int, tint: int) -> StandardMaterial3D:
	var made: StandardMaterial3D = Shapes.lit(rgb)
	made.albedo_color = SkinTint.color(made.albedo_color, tint)
	return made


## 体の部品に貼る素材。無敵の光り方を1人ずつ変えるので、毎回新しく作る。
static func material(skin: int, part: Part, tint: int = 0) -> StandardMaterial3D:
	var made: StandardMaterial3D = Shapes.lit(0xffffff)
	made.albedo_texture = texture(skin, tint)
	made.uv1_scale = Vector3(1.0, 1.0 / PARTS, 1.0)
	made.uv1_offset = Vector3(0.0, part / PARTS, 0.0)
	return made


## 目の板。形は BoxMesh のままで、真後ろに隠れる顔の絵を貼る。顔の絵が、板でとぎれずに1枚に見える。素材は頭と同じ。
static func eyes(skin: int, tint: int = 0) -> MeshInstance3D:
	var node: MeshInstance3D = Shapes.box(Avatar.EYES, material(skin, Part.HEAD, tint), Avatar.EYES_AT)
	var arrays: Array = (node.mesh as BoxMesh).get_mesh_arrays()
	var uvs: PackedVector2Array = PackedVector2Array()
	for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]: # 前から見るので、左右は逆になる
		var at: Vector3 = point + Avatar.EYES_AT
		var share: Vector2 = Vector2(0.5 - at.x / Avatar.HEAD.x, 0.5 - at.y / Avatar.HEAD.y)
		uvs.append((FACE.position + share * FACE.size) * Vector2(1.0, PARTS))
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	node.mesh = mesh
	return node


## 選ぶ画面に並べる、顔だけの絵。
static func face(skin: int) -> Texture2D:
	var cut: AtlasTexture = AtlasTexture.new()
	if skin == Skins.PLAIN:
		cut.atlas = ImageTexture.create_from_image(_face_image(skin))
		return cut
	cut.atlas = texture(skin)
	cut.region = Rect2(FACE.position * cut.atlas.get_size(), FACE.size * cut.atlas.get_size())
	return cut


## もとの色の顔。スキンの絵から切り出すので、スキンを足せば自動で増える。
static func _face_image(skin: int) -> Image:
	if not _faces.has(skin):
		if skin == Skins.PLAIN:
			_faces[skin] = Image.create(45, 40, false, Image.FORMAT_RGBA8)
			_faces[skin].fill(Shapes.color(Avatar.SKIN_COLOR))
			_faces[skin].fill_rect(Rect2i(4, 12, 37, 10), Shapes.color(Avatar.EYES_COLOR))
		else:
			var whole: Image = texture(skin).get_image()
			whole.clear_mipmaps()
			_faces[skin] = whole.get_region(Rect2i(FACE.position * Vector2(whole.get_size()), FACE.size * Vector2(whole.get_size())))
	return _faces[skin]


## 幅が width の小さい顔の大きさ。縦横の比は、頭の前の面と同じ。
static func icon_size(width: int) -> Vector2:
	return Vector2(width, maxi(1, roundi(width * Avatar.HEAD.y / Avatar.HEAD.x)))


## 名前の左に出す小さい顔。描く大きさに縮めて作るので、小さくてもちらつかない。一度作ったものを使い回す。
static func icon(look: SkinLook, width: int) -> Texture2D:
	var key: Vector3i = Vector3i(look.skin, look.tint, width)
	if not _icons.has(key):
		var small: Image = _face_image(look.skin).duplicate() if look.tint == 0 else SkinTint.picture(_face_image(look.skin), look.tint)
		small.resize(width, int(icon_size(width).y), Image.INTERPOLATE_LANCZOS)
		_icons[key] = ImageTexture.create_from_image(small)
	return _icons[key]

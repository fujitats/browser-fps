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


static func name_of(skin: int) -> String:
	return NAMES[Skins.KEYS[skin]]


static func path_of(skin: int) -> String:
	return "res://assets/skins/%s.svg" % Skins.KEYS[skin]


static func texture(skin: int) -> Texture2D:
	return load(path_of(skin))


## 全部の絵。持っている間は読み直さないので、試合の途中で初めて読んで止まらないよう、先に読んで持っておく。
static func all_textures() -> Array[Texture2D]:
	var all: Array[Texture2D] = []
	for skin: int in range(Skins.PLAIN + 1, Skins.KEYS.size()):
		all.append(texture(skin))
	return all


## 体の部品に貼る素材。無敵の光り方を1人ずつ変えるので、毎回新しく作る。
static func material(skin: int, part: Part) -> StandardMaterial3D:
	var made: StandardMaterial3D = Shapes.lit(0xffffff)
	made.albedo_texture = texture(skin)
	made.uv1_scale = Vector3(1.0, 1.0 / PARTS, 1.0)
	made.uv1_offset = Vector3(0.0, part / PARTS, 0.0)
	return made


## 目の板。形は BoxMesh のままで、真後ろに隠れる顔の絵を貼る。顔の絵が、板でとぎれずに1枚に見える。素材は頭と同じ。
static func eyes(skin: int) -> MeshInstance3D:
	var node: MeshInstance3D = Shapes.box(Avatar.EYES, material(skin, Part.HEAD), Avatar.EYES_AT)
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
		var drawn: Image = Image.create(45, 40, false, Image.FORMAT_RGB8)
		drawn.fill(Shapes.color(Avatar.SKIN_COLOR))
		drawn.fill_rect(Rect2i(4, 12, 37, 10), Shapes.color(Avatar.EYES_COLOR))
		cut.atlas = ImageTexture.create_from_image(drawn)
		return cut
	cut.atlas = texture(skin)
	cut.region = Rect2(FACE.position * cut.atlas.get_size(), FACE.size * cut.atlas.get_size())
	return cut

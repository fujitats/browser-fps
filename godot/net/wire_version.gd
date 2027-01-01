class_name WireVersion
extends RefCounted
## 部屋に入るときに比べる版(Wire.VERSION)を作る。同じ版の人だけが、同じ部屋に入れる。
## 通信の形や試合の決まりを変えて、前の版の人と一緒に遊べなくなったら、MARKS_FOLDER に「印の名前.gd」を足す。この文字列は書き換えない。
## 2つ目からのマップの形・スキンの数・部屋の上限は自動で入るので、印は要らない。

## 印をファイルに分ける前からの分。+map の後はマップ1の形で、変えて合わなくなれば、テストが正しい値を示して失敗する
const BASE: String = "4+scan+hitfrom+guard+map10iu51w+z+round+points+heal+vote+rules"
## 1つの印が1つのファイル。ファイルの名前がそのまま印になる。別々の変更で足しても、同じ行を書き換えずに済む
const MARKS_FOLDER: String = "res://net/marks"


static func make() -> String:
	var parts: PackedStringArray = PackedStringArray([BASE])
	parts.append_array(marks())
	parts.append_array(["skin%d" % Skins.KEYS.size(), "maps" + shape_of(Arena.MAPS.slice(1)), "max%d" % Rules.MAX_HUMANS])
	return "+".join(parts)


## 印の名前。どの環境でも同じ並びになるように、名前の順にする。
static func marks() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	for file: String in ResourceLoader.list_directory(MARKS_FOLDER): # 書き出した後も、もとのファイルの名前で並ぶ
		if file.get_extension() == "gd":
			names.append(file.get_basename())
	names.sort()
	return names


## マップの形を短くまとめたもの。箱が1つでも変われば変わる。
static func shape_of(maps: Array[GDScript]) -> String:
	var shape: PackedStringArray = PackedStringArray()
	for map: GDScript in maps:
		for b: MapBox in map.boxes():
			shape.append("%.3f,%.3f,%.3f,%.3f,%.3f,%.3f" % [b.x0, b.y0, b.z0, b.x1, b.y1, b.z1])
	return "\n".join(shape).md5_text().left(6)

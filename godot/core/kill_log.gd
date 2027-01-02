class_name KillLog
extends RefCounted
## 左上に出す、誰が誰を倒したかと、部屋の出入りの記録。新しいものを下に足す。

const MOST_LINES: int = 5
const SECONDS: float = 6.0


class Line extends RefCounted:
	## 文字(String)と、名前の左に出す顔(SkinLook)を順に並べたもの
	var parts: Array
	var left: float


## 上から順の行
var _lines: Array[Line] = []


func add(by_name: String, target_name: String, by_look: SkinLook = null, target_look: SkinLook = null) -> void:
	add_parts([by_look, by_name + " が ", target_look, target_name + " を倒しました"])


func add_parts(parts: Array) -> void:
	var line: Line = Line.new()
	line.parts = parts.filter(func(part: Variant) -> bool: return part != null)
	line.left = SECONDS
	_lines.append(line)
	if _lines.size() > MOST_LINES:
		_lines.pop_front()


func update(dt: float) -> void:
	for line: Line in _lines:
		line.left -= dt
	while not _lines.is_empty() and _lines[0].left <= 0.0: # 古い順に並ぶので、上から消える
		_lines.pop_front()


## 行ごとの文字。顔は含まない。
func texts() -> PackedStringArray:
	var shown: PackedStringArray = PackedStringArray()
	for line: Line in _lines:
		shown.append("".join(line.parts.filter(func(part: Variant) -> bool: return part is String)))
	return shown


## 全部の行を、改行を挟んでつなげたもの。
func parts() -> Array:
	var all: Array = []
	for line: Line in _lines:
		if not all.is_empty():
			all.append("\n")
		all.append_array(line.parts)
	return all

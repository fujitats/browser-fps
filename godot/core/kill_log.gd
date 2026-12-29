class_name KillLog
extends RefCounted
## 左上に出す、誰が誰を倒したかの記録。新しいものを下に足す。JS 版 js/view/hud.js の feed と同じ行が同じ時間だけ残る。

const MOST_LINES: int = 5
const SECONDS: float = 6.0


class Line extends RefCounted:
	var text: String
	var left: float


## 上から順の行
var _lines: Array[Line] = []


func add(by_name: String, target_name: String) -> void:
	var line: Line = Line.new()
	line.text = "%s が %s を倒しました" % [by_name, target_name]
	line.left = SECONDS
	_lines.append(line)
	if _lines.size() > MOST_LINES:
		_lines.pop_front()


func update(dt: float) -> void:
	for line: Line in _lines:
		line.left -= dt
	while not _lines.is_empty() and _lines[0].left <= 0.0: # 古い順に並ぶので、上から消える
		_lines.pop_front()


func texts() -> PackedStringArray:
	var shown: PackedStringArray = PackedStringArray()
	for line: Line in _lines:
		shown.append(line.text)
	return shown

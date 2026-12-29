class_name GoldenTest
extends GutTest
## JS 版を実際に動かして残した記録(tests/golden/golden.json)と突き合わせるテストの土台。
## 記録は node tools/golden.mjs で作り直す。

## 許すずれ。計算の部品(sin など)の作りの違いで、最後の桁だけが変わることがある
const TOLERANCE: float = 1e-6

static var _golden: Dictionary = {}


static func golden(key: String) -> Variant:
	if _golden.is_empty():
		_golden = JSON.parse_string(FileAccess.get_file_as_string("res://tests/golden/golden.json"))
	return _golden[key]


## 2つの数の列が同じか。違えば最初に食い違った所を知らせて false を返す。null は無限大。
func same(got: Array, want: Array, label: String) -> bool:
	if got.size() != want.size():
		fail_test("%s: 長さが違います。Godot %d、JS %d" % [label, got.size(), want.size()])
		return false
	for i: int in want.size():
		var b: float = INF if want[i] == null else float(want[i])
		var a: float = float(got[i])
		if a != b and not absf(a - b) <= TOLERANCE:
			fail_test("%s: %d 番目が違います。Godot %s、JS %s" % [label, i, got[i], want[i]])
			return false
	return true

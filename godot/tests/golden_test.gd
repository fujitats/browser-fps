class_name GoldenTest
extends GutTest
## 正解の記録(tests/golden/golden.json)を使うテストの土台。記録は tests/export_golden.gd で作り直す。

static var _golden: Dictionary = {}


static func golden(key: String) -> Variant:
	if _golden.is_empty():
		_golden = GoldenRecorder.load_record()
	return _golden[key]

extends SceneTree
## 正解の記録(tests/golden/golden.json)を、今のゲームの動きで作り直す。動きか数値を、わざと変えたときに流す。
## 使い方: godot --headless --path godot -s tests/export_golden.gd
## 許すずれの中で同じ項目は、元の行をそのまま残す。だから、差分に出るのは動きが変わった項目だけになる。変えたつもりのない項目が出たら、直すのは記録ではなくゲームのほう。


func _initialize() -> void:
	await process_frame # 音の部品は、画面の用意ができてから使える
	var before: Dictionary = {}
	var lines: PackedStringArray = PackedStringArray()
	if FileAccess.file_exists(GoldenRecorder.PATH):
		before = GoldenRecorder.load_record()
		lines = FileAccess.get_file_as_string(GoldenRecorder.PATH).split("\n")
	var old: Dictionary[String, String] = {}
	for i: int in before.size(): # 1行に1項目。先頭の { か , を外して持つ
		old[before.keys()[i]] = lines[i].substr(1).trim_suffix("}" if i == before.size() - 1 else "")
	var made: PackedStringArray = PackedStringArray()
	var changed: int = 0
	var sections: Dictionary[String, Callable] = GoldenRecorder.sections()
	for key: String in sections:
		var now: Variant = sections[key].call()
		var difference: String = GoldenRecorder.difference(now, before[key], key) if before.has(key) else key + ": 新しい項目"
		if difference.is_empty():
			made.append(old[key])
		else:
			made.append("%s:%s" % [_text(key), _text(now)])
			print("変わった項目 ", difference)
			changed += 1
	var file: FileAccess = FileAccess.open(GoldenRecorder.PATH, FileAccess.WRITE)
	if file == null:
		push_error("記録を書き出せません: %s" % error_string(FileAccess.get_open_error()))
		quit(1)
		return
	file.store_string("{" + "\n,".join(made) + "}\n")
	print("%d 項目のうち %d 項目を書き換えました" % [made.size(), changed])
	quit()


## JSON の文字。組み込みの書き出しは、文字の中の制御文字をそのまま残し、ほかの道具で読めなくなる。
static func _text(value: Variant) -> String:
	if value is Array:
		return "[%s]" % ",".join(PackedStringArray((value as Array).map(_text)))
	if value is Dictionary:
		return "{%s}" % ",".join(PackedStringArray((value as Dictionary).keys().map(func(key: String) -> String: return _text(key) + ":" + _text(value[key]))))
	if value is String:
		var made: String = "\""
		for c: String in value:
			made += "\\u%04x" % c.unicode_at(0) if c.unicode_at(0) < 0x20 else "\\" + c if c in ["\"", "\\"] else c
		return made + "\""
	return str(int(value)) if value is float and value == floorf(value) and absf(value) < 1e15 else JSON.stringify(value, "", false, true)

extends GoldenTest
## 送り合う知らせの形と、相手から届いたものの検査が JS 版と同じか。違うと、JS 版の部屋とつながらない。


func test_版が同じ() -> void:
	assert_eq(Wire.VERSION, str(golden("version")), "Wire.VERSION を、この記録の版に合わせてください")


func test_招待コードのそろえ方() -> void:
	for row: Array in golden("codes"):
		assert_eq(Network.normalize_code(row[0]), "" if row[1] == null else str(row[1]), "「%s」" % row[0])


func test_参加者から届いた知らせの検査() -> void:
	for row: Array in golden("guestMessages"):
		var parsed: Wire.GuestMessage = Wire.parse_guest(row[0])
		assert_eq(_as_js(parsed), row[1], JSON.stringify(row[0]))


## 検査を通った知らせを、JS 版の検査の答えと同じ形にする。
func _as_js(m: Wire.GuestMessage) -> Variant:
	if m == null:
		return null
	var made: Dictionary
	match m.type:
		"hello":
			made = Wire.hello(m.name)
			if m.version.is_empty():
				made.erase("version")
			else:
				made.version = m.version
		"fire":
			made = Wire.fire(m.pose, m.view_time, m.scoped)
		"state", "scan":
			made = Wire.with_pose(m.type, m.pose)
		_:
			made = Wire.with_life(m.type, m.life)
	return JSON.parse_string(JSON.stringify(made))


## JS 版の親が配るものを読み、書き戻すと元と同じになる。欄の抜けや名前の違いはここで見つかる。
func test_部屋の親が配る知らせ() -> void:
	var raw: Dictionary = golden("hostMessages")
	_same_tree(Wire.from_snapshot(Wire.to_snapshot(raw.snapshot)), raw.snapshot, "試合のようす")
	for event: Dictionary in raw.events:
		_same_tree(Wire.from_event(Wire.to_event(event)), event, event.type)


func _same_tree(got: Variant, want: Variant, label: String) -> void:
	if want is Dictionary:
		var keys: Array = want.keys()
		assert_eq(got.keys().size(), keys.size(), label + " の欄の数")
		for key: String in keys:
			_same_tree(got.get(key), want[key], "%s の %s" % [label, key])
	elif want is Array:
		assert_eq(got.size(), want.size(), label + " の数")
		for i: int in want.size():
			_same_tree(got[i], want[i], "%s の %d 番目" % [label, i])
	elif want is float:
		assert_almost_eq(float(got), want, TOLERANCE, label)
	else:
		assert_eq(got, want, label)


func test_読めない知らせは捨てる() -> void:
	for raw: Variant in [null, 3.0, [], {}, {"type": "new"}, {"type": "shot"}, {"type": "shot", "from": [1.0, 2.0, 3.0], "to": [1.0, "2", 3.0]}, {"type": "hit", "from": [1.0]}, {"type": "scan", "marks": [1.0]}]:
		assert_null(Wire.to_event(raw), str(raw))
	for raw: Variant in [null, [], {}, {"players": 1.0}, {"players": [1.0]}]:
		assert_null(Wire.to_snapshot(raw), str(raw))

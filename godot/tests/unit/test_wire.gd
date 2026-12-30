extends GoldenTest
## 送り合う知らせの形と、相手から届いたものの検査が JS 版と同じか。違うと、JS 版の部屋とつながらない。


func test_版が同じ() -> void:
	assert_eq(Wire.VERSION, "%s+z+round+maps%s" % [golden("version"), _other_maps()], "Wire.VERSION を、この記録とマップの版に合わせてください")


## JS 版との突き合わせに使わない、2つ目からのマップの形を短くまとめたもの。形が違う版どうしは、同じ部屋に入れない。
func _other_maps() -> String:
	var shape: PackedStringArray = PackedStringArray()
	for number: int in range(Arena.FIRST + 1, Arena.FIRST + Arena.COUNT):
		Arena.use(number)
		for b: MapBox in Arena.boxes:
			shape.append("%.3f,%.3f,%.3f,%.3f,%.3f,%.3f" % [b.x0, b.y0, b.z0, b.x1, b.y1, b.z1])
	Arena.use(Arena.FIRST)
	return "\n".join(shape).md5_text().left(6)


func test_マップの番号は_正しいものだけを読む() -> void:
	var raw: Dictionary = (golden("hostMessages").snapshot as Dictionary).duplicate()
	assert_eq(Wire.to_snapshot(raw).map, 1, "欄がなければ、最初のマップ")
	for number: int in [2, 3]:
		raw.map = float(number)
		assert_eq(Wire.from_snapshot(Wire.to_snapshot(raw)).map, number)
	for bad: Variant in [0, 4, 1.5, -1, "2", null]:
		raw.map = bad
		assert_null(Wire.to_snapshot(raw), str(bad))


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


## 分身の欄は、分身のときだけ付く。JS 版の親が配るものにはないので、なくても読める。
func test_分身の欄() -> void:
	var raw: Dictionary = golden("hostMessages")
	var player: Dictionary = raw.snapshot.players[1]
	for owner: Variant in [7, 0, 1.5, "7", null]:
		var read: Snapshot = Wire.to_snapshot({"time": 1.0, "round": raw.snapshot.round, "players": [player.merged({"owner": owner})]})
		if owner is int and owner == 7:
			assert_eq(read.players[0].owner, 7)
			assert_eq(Wire.from_snapshot(read).players[0].owner, 7)
		else:
			assert_null(read, "壊れた持ち主: %s" % [owner])
	assert_eq(Wire.to_snapshot(raw.snapshot).players[1].owner, 0)
	var kill: Dictionary = {"type": "kill", "by": 1, "target": 2, "byName": "a", "targetName": "bの分身"}
	assert_false(Wire.to_event(kill).target_clone)
	kill.targetClone = true
	assert_true(Wire.to_event(kill).target_clone)
	assert_eq(Wire.from_event(Wire.to_event(kill)), kill)


func test_読めない知らせは捨てる() -> void:
	for raw: Variant in [null, 3.0, [], {}, {"type": "new"}, {"type": "shot"}, {"type": "shot", "from": [1.0, 2.0, 3.0], "to": [1.0, "2", 3.0]}, {"type": "hit", "from": [1.0]}, {"type": "scan", "marks": [1.0]}]:
		assert_null(Wire.to_event(raw), str(raw))
	for raw: Variant in [null, [], {}, {"players": 1.0}, {"players": [1.0]}]:
		assert_null(Wire.to_snapshot(raw), str(raw))


## JS 版が実際に配った正しいものから、欄を1つずつ消すか、違う型に替える。どれか1つでも欠ければ読まない。
func test_欄が1つでも足りないか型が違えば読まない() -> void:
	var raw: Dictionary = golden("hostMessages")
	assert_not_null(Wire.to_snapshot(raw.snapshot))
	for bad: Dictionary in _broken(raw.snapshot):
		assert_null(Wire.to_snapshot(bad), "試合のようす: " + str(bad.keys()))
	for bad: Dictionary in _broken(raw.snapshot.round):
		assert_null(Wire.to_snapshot(raw.snapshot.merged({"round": bad}, true)), "ラウンド: " + str(bad))
	for i: int in raw.snapshot.players.size(): # 本人だけでなく、誰の行が壊れていても読まない
		for bad: Dictionary in _broken(raw.snapshot.players[i]):
			var snapshot: Dictionary = raw.snapshot.duplicate(true)
			snapshot.players[i] = bad
			assert_null(Wire.to_snapshot(snapshot), str(bad))
	for event: Dictionary in raw.events:
		assert_not_null(Wire.to_event(event), event.type)
		for bad: Dictionary in _broken(event):
			if event.type == "scan" and bad.has("marks") and bad.marks == null: # null は「まだ使えなかった」という正しい返事。欄が無いのは壊れた知らせ
				continue
			assert_null(Wire.to_event(bad), str(bad))
		if event.get("marks") is Array:
			for bad: Dictionary in _broken(event.marks[0]):
				assert_null(Wire.to_event(event.merged({"marks": [bad]}, true)), str(bad))


## good の欄を1つだけ、消したもの・null・違う型・数なら範囲や整数から外れたものにした写し。
func _broken(good: Dictionary) -> Array[Dictionary]:
	var made: Array[Dictionary] = []
	for key: String in good:
		var without: Dictionary = good.duplicate(true)
		without.erase(key)
		made.append(without)
		var wrong: Array = [null, {}, "1" if not good[key] is String else 1.0]
		if good[key] is float:
			wrong.append_array([true, INF, NAN])
		if key in ["id", "life", "hp", "kills", "deaths", "totalKills", "totalDeaths", "number", "color", "by", "target", "only", "bullets", "amount"]:
			wrong.append_array([good[key] + 0.5, -1.0, 1e300])
		for value: Variant in wrong:
			made.append(good.merged({key: value}, true))
	return made

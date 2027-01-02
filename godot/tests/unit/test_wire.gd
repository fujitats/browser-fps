extends GoldenTest
## 送り合う知らせの形。参加者から届いたものの検査は、正解の記録と比べる(test_golden.gd)。


func test_版は_マップ1の形に合い_印とほかのマップの形とスキンの数と部屋の上限が入る() -> void:
	assert_string_starts_with(Wire.VERSION, GoldenRecorder.version() + "+")
	var others: Array[GDScript] = Arena.MAPS.slice(1)
	assert_string_ends_with(Wire.VERSION, "+skin%d+maps%s+max%d" % [Skins.KEYS.size(), WireVersion.shape_of(others), Rules.MAX_HUMANS])
	assert_ne(WireVersion.shape_of(others), WireVersion.shape_of(Arena.MAPS), "マップが増えれば変わる")


## 印のファイルを足すだけで、版が変わる。
func test_版には_印のファイルの名前が全部入る() -> void:
	var files: PackedStringArray = DirAccess.get_files_at(WireVersion.MARKS_FOLDER)
	var names: Array = Array(files).filter(func(f: String) -> bool: return f.ends_with(".gd")).map(func(f: String) -> String: return f.get_basename())
	assert_gt(names.size(), 0)
	for mark: String in names:
		assert_has(Wire.VERSION.split("+"), mark)


func test_マップの番号は_正しいものだけを読む() -> void:
	var raw: Dictionary = (golden("hostMessages").snapshot as Dictionary).duplicate()
	assert_eq(Wire.to_snapshot(raw).map, 1, "欄がなければ、最初のマップ")
	for number: int in range(2, Arena.COUNT + 1):
		raw.map = float(number)
		assert_eq(Wire.from_snapshot(Wire.to_snapshot(raw)).map, number)
	for bad: Variant in [0, Arena.COUNT + 1, 1.5, -1, "2", null]:
		raw.map = bad
		assert_null(Wire.to_snapshot(raw), str(bad))


## 部屋の親が配るものを読み、書き戻すと元と同じになる。欄の抜けや名前の違いはここで見つかる。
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
		assert_almost_eq(float(got), want, GoldenRecorder.TOLERANCE, label)
	else:
		assert_eq(got, want, label)


## 分身の欄は、分身のときだけ付くので、なくても読める。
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


## 実際の試合で配った正しいものから、欄を1つずつ消すか、違う型に替える。どれか1つでも欠ければ読まない。
func test_欄が1つでも足りないか型が違えば読まない() -> void:
	var raw: Dictionary = golden("hostMessages")
	assert_not_null(Wire.to_snapshot(raw.snapshot))
	for bad: Dictionary in _broken(raw.snapshot):
		if not bad.has("corpses"): # 体が残っていない間は付けない欄
			continue
		assert_null(Wire.to_snapshot(bad), "試合のようす: " + str(bad.keys()))
	for bad: Dictionary in _broken(raw.snapshot.round):
		assert_null(Wire.to_snapshot(raw.snapshot.merged({"round": bad}, true)), "ラウンド: " + str(bad))
	for i: int in raw.snapshot.players.size(): # 本人だけでなく、誰の行が壊れていても読まない
		for bad: Dictionary in _broken(raw.snapshot.players[i]):
			if raw.snapshot.players[i].has("tint") and not bad.has("tint"): # 色違いの人だけに付ける欄
				continue
			var snapshot: Dictionary = raw.snapshot.duplicate(true)
			snapshot.players[i] = bad
			assert_null(Wire.to_snapshot(snapshot), str(bad))
	for event: Dictionary in raw.events:
		assert_not_null(Wire.to_event(event), event.type)
		for bad: Dictionary in _broken(event):
			if event.type == "scan" and bad.has("marks") and bad.marks == null: # null は「まだ使えなかった」という正しい返事。欄が無いのは壊れた知らせ
				continue
			if ["byLook", "targetLook"].any(func(key: String) -> bool: return event.has(key) and not bad.has(key)): # いつもの姿のもとの色なら付けない欄
				continue
			if event.has("gained") and not bad.has("gained"): # 点が入らなかったときは付けない欄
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

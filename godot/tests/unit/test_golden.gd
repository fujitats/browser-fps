extends GoldenTest
## 今のゲームの動き(数値・動き方・弾・ボットの道と判断・試合まるごと・音・知らせの検査)が、正解の記録と同じか。
## 失敗したら、まず変えたつもりのある動きかを確かめる。わざと変えたときだけ、tests/export_golden.gd で記録し直す。


func test_記録の項目がそろっている() -> void:
	assert_eq(GoldenRecorder.load_record().keys(), GoldenRecorder.sections().keys())


func test_数値と計算が記録と同じ() -> void:
	for key: String in GoldenRecorder.sections():
		if key != "matches":
			_check(key)


## 射撃・命中・得点・復活・サーチ・ボットの判断・鳴る音が、全部同じになる。
func test_試合まるごとが記録と同じ() -> void:
	_check("matches")


func _check(key: String) -> void:
	assert_eq(GoldenRecorder.difference(GoldenRecorder.sections()[key].call(), golden(key), key), "", key)


func test_違いを見つける() -> void:
	var record: Dictionary = {"a": [1.0, {"b": null, "c": "x"}]}
	assert_eq(GoldenRecorder.difference({"a": [1.0 + 1e-9, {"b": null, "c": "x"}]}, record, "例"), "", "許すずれの中")
	for wrong: Dictionary in [{"a": [1.00001, {"b": null, "c": "x"}]}, {"a": [1.0, {"b": 0.0, "c": "x"}]}, {"a": [1.0, {"b": null, "c": "y"}]}, {"a": [1.0, {"b": null}]},
			{"a": [1.0, {"b": null, "c": "x", "d": 1}]}, {"a": [1.0]}, {"a": [NAN, {"b": null, "c": "x"}]}, {"a": [true, {"b": null, "c": "x"}]}, {}]:
		assert_ne(GoldenRecorder.difference(wrong, record, "例"), "", str(wrong))


# ---- 記録に中身があるか。大事な場面が一度も出ない記録では、比べても意味がない。足りなければ、場面の種か手順を変えて記録し直す ----

func test_記録に_知らせの検査で通るものと断るものの両方がある() -> void:
	var passed: int = golden("guestMessages").filter(func(row: Array) -> bool: return row[1] != null).size()
	assert_gte(passed, 10)
	assert_gte(golden("guestMessages").size() - passed, 40)


func test_記録に_倒した記録が上限まで積まれる所と_全部消える所がある() -> void:
	var counts: Array = golden("killLog").map(func(step: Array) -> int: return step[3].size())
	assert_eq(counts.max(), KillLog.MOST_LINES)
	assert_has(counts, 0)


func test_記録に_撃たれた向きのすべての形がある() -> void:
	var shapes: Dictionary[String, bool] = {}
	for step: Array in golden("hurtFrom"):
		for mark: Array in step[4]:
			shapes["%d %d" % [mark[3], mark[4]]] = true
	assert_eq(shapes.size(), 6, "真上か真下かと、高さの3通り")


func test_記録に_無敵で当たらない所と_終わって当たる所がある() -> void:
	for steps: Array in golden("guard"):
		assert_true(steps.any(func(s: Array) -> bool: return s[0] == "hit" and s[3] > 0.0 and s[4] == Rules.MAX_HP))
		assert_lt(int(steps[-1][4]), Rules.MAX_HP)


func test_記録の試合に_大事な場面がすべてある() -> void:
	var seen: Dictionary[String, int] = {"shot": 0, "hit": 0, "head": 0, "kill": 0, "scoped": 0, "scan": 0, "2階": 0, "屋上の人": 0, "屋上のボット": 0, "いちばん高い所の人": 0, "分身が倒す": 0}
	var heard: Dictionary[String, bool] = {}
	for scene: Dictionary in golden("matches"):
		seen["分身が倒す"] += int(scene.cloneScored)
		for e: Array in scene.events:
			if seen.has(e[1]):
				seen[e[1]] += 1
			seen.head += int(e[1] == "hit" and e[4] > 0.0)
			seen.scoped += int(e[1] == "shot" and e[4] > 0.0)
		for row: Array in scene.samples:
			for i: int in row.size():
				var y: float = row[i][1]
				seen["2階"] += int(absf(y - 3.3) < 0.01)
				seen["屋上の人" if i == 0 else "屋上のボット"] += int(absf(y - 6.6) < 0.01)
				seen["いちばん高い所の人"] += int(i == 0 and absf(y - 8.4) < 0.01)
		for row: Array in scene.sounds:
			heard[row[1]] = true
	for what: String in seen:
		assert_gt(seen[what], 0, what)
	for sound: SoundCue.Name in SoundCue.Name.values():
		if sound not in [SoundCue.Name.RELOAD, SoundCue.Name.HEAVY_SHOT, SoundCue.Name.SHOTGUN, SoundCue.Name.SCANNED, SoundCue.Name.ROUND_END, SoundCue.Name.ROUND_START, SoundCue.Name.GRAPPLE, SoundCue.Name.GRAPPLE_OFF, SoundCue.Name.SHIELD, SoundCue.Name.BOOST, SoundCue.Name.SWAP]: # 記録の試合で使うスキルはサーチだけ。自分の装填と一発とショットガンは操作したときに鳴る。記録の試合は1ラウンドの中で終わる。ボットは覗いて撃たず、サーチも使わない
			assert_true(heard.has(SoundRecorder.name_of(sound)), "鳴る音: " + SoundRecorder.name_of(sound))

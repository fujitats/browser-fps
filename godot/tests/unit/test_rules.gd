extends GoldenTest
## 数値・マップ・武器・弾の計算が JS 版と同じか。


## 記録の数値の名前(maxHp)を Rules の名前(MAX_HP)に直して比べる。片方にしかない数値も見つける。
func test_数値が同じ() -> void:
	var constants: Dictionary = (Rules as Script).get_script_constant_map()
	var wanted: Dictionary = {}
	for key: String in golden("rules"): # JS 版の falloffStart は記録に入っていない。減り方は Godot 版だけの曲線
		wanted[key.to_snake_case().to_upper()] = golden("rules")[key]
	for key: String in golden("body"):
		wanted[key.to_snake_case().to_upper()] = golden("body")[key]
	for key: String in golden("scan"): # 届く距離は記録に入っていない。Godot 版のサーチに距離の限りはない
		wanted["SCAN_" + key.to_snake_case().to_upper()] = golden("scan")[key]
	wanted["SCOPED_BODY_DAMAGE"] = golden("scopedBodyDamage") # この3つは Godot 版だけの数値
	wanted["SCOPED_HEAD_DAMAGE"] = golden("scopedHeadDamage")
	wanted["SCOPED_FALLOFF_STRETCH"] = golden("scopedFalloffStretch")
	for key: String in wanted:
		assert_eq(float(constants.get(key, NAN)), float(wanted[key]), key)
	assert_eq(constants.size(), wanted.size(), "数値の数")
	assert_eq(SnapshotBuffer.INTERP_DELAY, float(golden("interpDelay")))


func test_マップが同じ() -> void:
	assert_eq(Arena.HALF, float(golden("half")))
	var boxes: Array = golden("boxes")
	assert_eq(Arena.boxes.size(), boxes.size(), "箱の数")
	for i: int in boxes.size():
		var b: MapBox = Arena.boxes[i]
		assert_true(same([b.x0, b.y0, b.z0, b.x1, b.y1, b.z1, b.color], boxes[i], "箱 %d" % i))
	var spawns: Array = golden("spawns")
	assert_eq(Arena.SPAWNS.size(), spawns.size())
	for i: int in spawns.size():
		assert_true(same([Arena.SPAWNS[i].x, Arena.SPAWNS[i].y], spawns[i], "出現地点 %d" % i))
	var points: Array = golden("waypoints") # JS 版は [x, z, 高さ]
	assert_eq(Arena.waypoints.size(), points.size() * 3)
	for i: int in points.size():
		var p: PackedFloat64Array = Arena.waypoints.slice(i * 3, i * 3 + 3)
		assert_true(same([p[0], p[2], p[1]], points[i], "巡回地点 %d" % i))


func test_距離で威力が下がる() -> void:
	for row: Array in golden("damage"):
		assert_eq(Rules.bullet_damage(false, row[0], false), int(row[1]), "胴 %s m" % row[0])
		assert_eq(Rules.bullet_damage(true, row[0], false), int(row[2]), "頭 %s m" % row[0])
		assert_eq(Rules.bullet_damage(false, row[0], true), int(row[3]), "スコープで胴 %s m" % row[0])
		assert_eq(Rules.bullet_damage(true, row[0], true), int(row[4]), "スコープで頭 %s m" % row[0])


## 記録を作り直すと一緒に変わってしまわないよう、決めた威力を数で確かめる。
func test_威力の値() -> void:
	for row: Array in [[0.0, 25, 50], [10.0, 23, 45], [15.0, 20, 41], [20.0, 18, 35], [30.0, 12, 25], [40.0, 10, 20], [100.0, 10, 20]]:
		assert_eq(Rules.bullet_damage(false, row[0], false), row[1], "頭以外 %s m" % row[0])
		assert_eq(Rules.bullet_damage(true, row[0], false), row[2], "頭 %s m" % row[0])


## スコープの一発の、弾1発の威力。80m で 0.4 倍になり、その先は変わらない。
func test_スコープの威力の値() -> void:
	for row: Array in [[0.0, 5, 10], [20.0, 5, 9], [40.0, 4, 7], [60.0, 2, 5], [80.0, 2, 4], [80.1, 2, 4], [100.0, 2, 4]]:
		assert_eq(Rules.bullet_damage(false, row[0], true), row[1], "頭以外 %s m" % row[0])
		assert_eq(Rules.bullet_damage(true, row[0], true), row[2], "頭 %s m" % row[0])


## 弾1発では四捨五入で見えないので、威力の大きい頭で、離れるほど増えず、1m で急に変わらないことを確かめる。
func test_威力は_曲がり目なく滑らかに下がる() -> void:
	var before: int = Rules.HEAD_DAMAGE
	for meter: int in range(0, 46):
		var now: int = Rules.bullet_damage(true, meter, false)
		assert_between(before - now, 0, 2, "%d m" % meter)
		before = now
	assert_lt(Rules.bullet_damage(true, 5.0, false), Rules.HEAD_DAMAGE, "15m より近くでも、もう減っている")


func test_武器() -> void:
	for sequence: Dictionary in golden("weapons"):
		var weapon: Weapon = Weapon.new(int(sequence.burst))
		var i: int = 0
		for step: Array in sequence.steps:
			weapon.update(step[0])
			var result: int = 0
			match step[1]:
				"fire", "all":
					result = weapon.try_fire(step[2], step[1] == "all")
				"reload":
					result = int(weapon.start_reload())
			if not same([result, weapon.ammo, weapon.reload_left, weapon.heat, weapon.shot_heat], step.slice(3), "まとめ撃ち %s の %d 手目" % [sequence.burst, i]):
				return
			i += 1
	pass_test("すべて同じ")


func test_連射の拡散() -> void:
	for row: Dictionary in golden("spread"):
		var body: Body = _body(row.pose)
		assert_eq(body.stands_on_ground(), row.ground)
		assert_almost_eq(Spread.angle(row.heat, body), float(row.angle), TOLERANCE)
	var random: SeededRandom = SeededRandom.new(5)
	for row: Dictionary in golden("scatters"):
		assert_true(same(Array(Spread.scatter(row.yaw, row.pitch, row.angle, random)), row.dir, "散った向き"))


func test_目の高さ() -> void:
	for row: Array in golden("eyes"):
		var body: Body = Body.new()
		body.y = 2.0
		body.crouch = row[0]
		body.step_offset = row[1]
		assert_almost_eq(body.eye_height(), float(row[2]), TOLERANCE)


func test_弾が壁に当たる距離() -> void:
	for row: Dictionary in golden("rays"):
		var from: PackedFloat64Array = PackedFloat64Array(row.from)
		var dir: PackedFloat64Array = PackedFloat64Array(row.dir)
		var dist: float = BodyPhysics.ray_map(from, dir)
		assert_almost_eq(dist, float(row.dist), TOLERANCE)
		# 途中までしか調べない呼び方でも、その範囲の答えは変わらない
		assert_almost_eq(BodyPhysics.ray_map(from, dir, 10.0), minf(10.0, float(row.dist)), TOLERANCE)


func test_弾が人に当たる距離と部位() -> void:
	for row: Dictionary in golden("targets"):
		var hit: BodyPhysics.PlayerHit = BodyPhysics.ray_player(PackedFloat64Array(row.from), PackedFloat64Array(row.dir), row.p.x, row.p.y, row.p.z, row.p.crouch)
		assert_true(same([hit.dist, int(hit.head)], [row.dist, int(row.head)], "当たり"))


func test_名前を整える() -> void:
	for row: Array in golden("names"):
		assert_eq(PlayerName.clean(row[0]), row[1], "「%s」" % (row[0] as String).c_escape())
	assert_eq(PlayerName.clean("\u3000\u3000"), "プレイヤー", "全角の空白だけ")
	assert_eq(PlayerName.clean("\u3000名\u3000前\u3000"), "名\u3000前", "全角の空白で囲んだ名前")


func test_倒した記録の行() -> void:
	var kill_log: KillLog = KillLog.new()
	var i: int = 0
	for step: Array in golden("killLog"):
		kill_log.update(step[0])
		if step[1] != null:
			kill_log.add(step[1], step[2])
		assert_eq(kill_log.texts(), PackedStringArray(step[3]), "%d 手目" % i)
		i += 1


func _body(pose: Dictionary) -> Body:
	var body: Body = Body.new()
	body.x = pose.x
	body.y = pose.y
	body.z = pose.z
	body.crouch = pose.crouch
	body.sliding = pose.sliding
	body.step_offset = pose.stepOffset
	return body

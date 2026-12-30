extends GoldenTest
## 威力の決めた値と、弾と名前の計算。ほかの数値と計算は、正解の記録と比べる(test_golden.gd)。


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


func test_途中までしか調べない弾でも_その範囲の答えは変わらない() -> void:
	for row: Dictionary in golden("rays"):
		assert_almost_eq(BodyPhysics.ray_map(PackedFloat64Array(row.from), PackedFloat64Array(row.dir), 10.0), minf(10.0, float(row.dist)), GoldenRecorder.TOLERANCE)


func test_名前の前後から_全角の空白を取り除く() -> void:
	assert_eq(PlayerName.clean("\u3000\u3000"), "プレイヤー", "全角の空白だけ")
	assert_eq(PlayerName.clean("\u3000名\u3000前\u3000"), "名\u3000前", "全角の空白で囲んだ名前")

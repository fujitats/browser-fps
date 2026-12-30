class_name RooftopsMap
extends MapParts
## マップ1「屋上の町」。建物の中・屋上・橋の3つの高さで戦う。西側だけを書き、東側は中心のまわりに180度回して作る(どちらの側でも有利不利がない)。
## 広さは JS 版 js/core/map.js の約2倍。真ん中(もとの 44m 四方)は JS 版と同じ形で、そのまわりに外側の区画を足す。
## 並び順は当たり判定の結果に効く。形か順を変えたら、tests/export_arena.gd と tools/golden.mjs で記録を作り直す。

const SPAWNS: Array[Vector2i] = [
	Vector2i(-18, -18), Vector2i(18, 18), Vector2i(18, -18), Vector2i(-18, 18),
	Vector2i(0, -18), Vector2i(0, 18), Vector2i(-18, 0), Vector2i(18, 0),
	# 外側の区画
	Vector2i(-29, -29), Vector2i(29, 29), Vector2i(29, -29), Vector2i(-29, 29),
	Vector2i(-9, -29), Vector2i(9, 29), Vector2i(-28, -10), Vector2i(28, 10),
]


static func _build_west() -> Array[MapBox]:
	var west: Array[MapBox] = []
	# ---- 2階建ての建物(x -15〜-8、z -5〜5)。1階は出入り口が3つ、窓が3つ ----
	west.append_array(wall(false, -8.2, -5.0, 5.0, [window(-4.0, -2.5), door(-1.0, 1.0), window(2.5, 4.0)]))
	west.append_array(wall(false, -14.8, -5.0, 5.0, [window(-1.5, 1.5)]))
	west.append_array(wall(true, 4.8, -14.6, -8.4, [door(-13.6, -11.9)]))
	west.append_array(wall(true, -4.8, -14.6, -8.4, [door(-11.1, -9.4)]))
	west.append(span(-15.0, -8.0, -5.0, 5.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	west.append(box(-13.4, -3.0, 1.6, 1.6, 1.0, CRATE))
	# 2階。東は中央の橋、西は屋上への階段、南は見張り台と地上への階段、北は離れへ出る
	west.append_array(wall(false, -8.2, -5.0, 5.0, [window(-4.0, -2.5), door(-1.0, 1.0), window(2.5, 4.0)], LEVEL2))
	west.append_array(wall(false, -14.8, -5.0, 5.0, [window(-4.4, -2.9), door(2.9, 4.4)], LEVEL2))
	west.append_array(wall(true, 4.8, -14.6, -8.4, [door(-13.6, -11.9), door(-10.0, -8.4)], LEVEL2))
	west.append_array(wall(true, -4.8, -14.6, -8.4, [door(-11.1, -9.4)], LEVEL2))
	west.append(span(-15.0, -8.0, -5.0, 5.0, TOP - SLAB, TOP, ROOF))
	west.append(box(-12.0, 1.0, 1.5, 1.5, 1.0, CRATE, LEVEL2))
	# 屋上。上り口は西の階段・離れからの階段・上の橋の3つ
	west.append(rail(-15.0, -14.7, -3.4, 5.0, TOP, HIGH_RAIL))
	west.append(rail(-14.7, -8.0, 4.7, 5.0, TOP, HIGH_RAIL))
	west.append(rail(-12.6, -8.0, -5.0, -4.7, TOP, HIGH_RAIL))
	west.append(rail(-8.3, -8.0, -4.7, 2.6, TOP, HIGH_RAIL))
	west.append(box(-11.2, 0.0, 1.6, 2.0, 1.8, BLOCK, TOP))
	west.append(box(-9.5, -3.5, 1.0, 1.0, 1.0, CRATE, TOP))
	# 地上から2階への階段。z = 11 から北へ上る
	west.append_array(stairs(-10.0, -8.0, 5.0, 11.0, Toward.Z_MINUS, 0.0, LEVEL2, true))
	# 2階の西の踊り場から屋上への階段
	west.append(deck(-16.5, -15.0, 2.6, 4.8, LEVEL2))
	west.append_array(stairs(-16.5, -15.0, -3.4, 2.6, Toward.Z_MINUS, LEVEL2, TOP))
	west.append(deck(-16.5, -15.0, -5.0, -3.4, TOP))
	# ---- 離れ(x -14〜-7、z -14.5〜-9)。1階建てで、上は広場 ----
	west.append_array(wall(false, -7.2, -14.5, -9.0, [door(-13.1, -11.5)]))
	west.append_array(wall(false, -13.8, -14.5, -9.0, [door(-11.5, -9.9)]))
	west.append_array(wall(true, -9.2, -13.6, -7.4, [door(-12.4, -10.7)]))
	west.append_array(wall(true, -14.3, -13.6, -7.4, []))
	west.append(span(-14.0, -7.0, -14.5, -9.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	west.append(box(-8.2, -10.2, 1.2, 1.2, 1.0, CRATE))
	west.append(rail(-14.0, -13.7, -14.5, -11.0, LEVEL2, 0.9))
	west.append(rail(-13.7, -13.4, -14.5, -14.2, LEVEL2, 0.9))
	west.append(rail(-12.0, -7.0, -14.5, -14.2, LEVEL2, 0.9))
	west.append(rail(-7.3, -7.0, -14.2, -11.4, LEVEL2, 0.9))
	west.append(rail(-7.3, -7.0, -10.0, -9.0, LEVEL2, 0.9))
	west.append(rail(-9.4, -7.3, -9.3, -9.0, LEVEL2, 0.9))
	west.append(box(-9.3, -12.7, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	# 地上から離れの上への階段(北側を西へ上る)と、離れの上から建物の屋上への階段、2階どうしの橋
	west.append_array(stairs(-12.0, -6.0, -15.9, -14.5, Toward.X_MINUS, 0.0, LEVEL2, true))
	west.append(span(-13.4, -12.0, -15.9, -14.5, 0.0, LEVEL2, STAIR))
	west.append_array(stairs(-14.0, -12.6, -11.0, -5.0, Toward.Z_PLUS, LEVEL2, TOP))
	west.append(deck(-11.1, -9.4, -9.0, -5.0, LEVEL2))
	# ---- 見張り台(x -14.5〜-11、z 8〜11.7)。建物の2階から渡る ----
	west.append(deck(-13.6, -11.9, 5.0, 8.0, LEVEL2))
	west.append(deck(-14.5, -11.0, 8.0, 11.7, LEVEL2))
	west.append(span(-14.5, -14.1, 11.3, 11.7, 0.0, LEVEL2 - DECK_THICK, BLOCK))
	west.append(span(-11.4, -11.0, 11.3, 11.7, 0.0, LEVEL2 - DECK_THICK, BLOCK))
	west.append(span(-11.4, -11.0, 8.0, 8.4, 0.0, LEVEL2 - DECK_THICK, BLOCK))
	west.append(rail(-14.5, -14.2, 8.0, 11.7, LEVEL2, 0.9))
	west.append(rail(-14.2, -11.0, 11.4, 11.7, LEVEL2, 0.9))
	west.append(rail(-11.3, -11.0, 8.0, 10.0, LEVEL2, 0.9))
	# ---- 低い通路。中はしゃがまないと通れず、上には木箱から上がれる ----
	west.append(span(-4.0, 4.0, -11.4, -11.0, 0.0, 1.4, BLOCK))
	west.append(span(-4.0, 4.0, -9.0, -8.6, 0.0, 1.4, BLOCK))
	west.append(span(-4.0, 4.0, -11.4, -8.6, 1.4, TUNNEL_TOP, BLOCK))
	west.append(box(0.0, -7.8, 1.6, 1.6, 0.9, CRATE))
	# 通路の上から、西の離れと東の見張り台へ上る階段と橋
	west.append_array(stairs(-4.0, -1.0, -11.4, -10.0, Toward.X_MINUS, TUNNEL_TOP, LEVEL2))
	west.append(deck(-7.0, -4.0, -11.4, -10.0, LEVEL2))
	west.append_array(stairs(1.0, 4.0, -11.4, -10.0, Toward.X_PLUS, TUNNEL_TOP, LEVEL2))
	# 地上からの階段の上を横切る。上る人の頭がつかえないよう、階段の下の端に寄せる
	west.append(deck(4.0, 11.0, -11.7, -10.3, LEVEL2))
	west.append(rail(4.0, 11.0, -11.7, -11.55, LEVEL2, 0.6, DECK))
	# ---- 中央。地上から橋への階段と、屋上どうしをつなぐ折れた上の橋 ----
	west.append_array(stairs(-5.5, -4.0, 1.25, 7.25, Toward.Z_MINUS, 0.0, LEVEL2))
	west.append(rail(-8.0, -5.5, 1.1, 1.25, LEVEL2, 0.6, DECK))
	west.append(rail(-4.0, 8.0, 1.1, 1.25, LEVEL2, 0.6, DECK))
	west.append(deck(-8.0, -1.6, 2.6, 4.2, TOP))
	west.append(rail(-8.0, -1.6, 4.05, 4.2, TOP, HIGH_RAIL, DECK))
	west.append(span(-1.45, -0.95, 3.35, 3.85, 0.0, TOP - DECK_THICK, TOWER))
	west.append(span(0.95, 1.45, 3.35, 3.85, 0.0, TOP - DECK_THICK, TOWER))
	# 上の橋の真ん中の目隠し。もう片方は回した方が受け持つ
	west.append(span(-1.6, -0.2, 1.1, 1.4, TOP, TOP + 1.8, BLOCK))
	# ---- 木箱と、外側の通り道の見通しを切る箱 ----
	west.append(box(-3.0, 0.0, 2.0, 2.0, 1.0, CRATE))
	west.append(box(-2.3, 6.0, 1.5, 1.5, 1.0, CRATE))
	west.append(box(-15.0, 8.0, 2.0, 2.0, 1.0, CRATE))
	west.append(box(-13.0, 14.5, 3.0, 3.0, 1.8, CRATE))
	west.append(box(-20.9, 9.0, 2.2, 2.0, 1.8, BLOCK))
	west.append(box(-20.9, -8.0, 2.2, 2.0, 1.8, BLOCK))
	west.append(box(-9.0, -20.9, 2.0, 2.2, 1.8, BLOCK))
	west.append(box(-6.0, 20.9, 2.0, 2.2, 1.8, BLOCK))
	west.append(box(3.2, -15.9, 2.0, 1.6, 1.8, BLOCK))
	west.append(box(-15.9, -8.6, 1.6, 1.6, 1.8, BLOCK))
	return west


## 外側の区画の西半分と北。真ん中の建物とは、2階の高さの橋でつながる。
static func _build_outer() -> Array[MapBox]:
	var outer: Array[MapBox] = []
	# ---- 北西の倉庫(x -27〜-20、z -27〜-21)。北の階段と、離れからの橋で屋上に上がる ----
	outer.append_array(wall(false, -20.2, -27.0, -21.0, [door(-25.0, -23.3)]))
	outer.append_array(wall(false, -26.8, -27.0, -21.0, [window(-25.0, -23.0)]))
	outer.append_array(wall(true, -21.2, -26.6, -20.4, [door(-25.0, -23.3)]))
	outer.append_array(wall(true, -26.8, -26.6, -20.4, []))
	outer.append(span(-27.0, -20.0, -27.0, -21.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	outer.append(box(-25.5, -25.4, 1.4, 1.4, 1.0, CRATE))
	outer.append_array(stairs(-26.0, -20.0, -28.6, -27.0, Toward.X_MINUS, 0.0, LEVEL2, true))
	outer.append(rail(-27.0, -26.7, -27.0, -21.0, LEVEL2, 0.9))
	outer.append(rail(-26.7, -20.0, -21.3, -21.0, LEVEL2, 0.9))
	outer.append(rail(-20.3, -20.0, -27.0, -23.4, LEVEL2, 0.9))
	outer.append(rail(-24.3, -20.3, -27.0, -26.7, LEVEL2, 0.9))
	outer.append(box(-22.7, -24.7, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	# 倉庫・離れ・北の長屋の屋上をつなぐ橋
	outer.append(deck(-20.0, -12.0, -23.2, -21.6, LEVEL2))
	outer.append(rail(-20.0, -13.4, -23.2, -23.05, LEVEL2, 0.6, DECK))
	outer.append(deck(-13.4, -12.0, -21.6, -15.9, LEVEL2))
	outer.append(deck(-13.4, -12.0, -26.0, -23.2, LEVEL2))
	outer.append(deck(-12.0, -6.0, -26.0, -24.4, LEVEL2))
	outer.append(box(-12.7, -22.4, 0.6, 0.6, LEVEL2 - DECK_THICK, TOWER))
	# ---- 北の長屋(x -6〜6、z -29〜-24)。東の階段と橋で屋上に上がる ----
	outer.append_array(wall(true, -24.2, -6.0, 6.0, [door(-4.6, -2.8), window(-1.0, 1.0), door(2.8, 4.6)]))
	outer.append_array(wall(true, -28.8, -6.0, 6.0, [window(-4.0, -2.5), door(-0.85, 0.85), window(2.5, 4.0)]))
	outer.append_array(wall(false, -5.8, -28.6, -24.4, [door(-27.4, -25.7)]))
	outer.append_array(wall(false, 5.8, -28.6, -24.4, [door(-27.4, -25.7)]))
	outer.append(span(-6.0, 6.0, -29.0, -24.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	outer.append(box(0.0, -26.5, 2.0, 1.2, 1.4, BLOCK))
	outer.append_array(stairs(6.0, 12.0, -29.0, -27.4, Toward.X_MINUS, 0.0, LEVEL2, true))
	outer.append(rail(-6.0, 6.0, -29.0, -28.7, LEVEL2, 0.9))
	outer.append(rail(-6.0, 6.0, -24.3, -24.0, LEVEL2, 0.9))
	outer.append(rail(-6.0, -5.7, -28.7, -26.2, LEVEL2, 0.9))
	outer.append(rail(5.7, 6.0, -27.2, -24.3, LEVEL2, 0.9))
	outer.append(box(0.0, -26.5, 2.0, 1.2, 1.2, BLOCK, LEVEL2))
	# ---- 西の見張り台(x -28〜-23、z 0〜6)。南の階段と、建物の2階からの橋で上がる ----
	outer.append(deck(-28.0, -23.0, 0.0, 6.0, LEVEL2))
	for corner: Vector2 in [Vector2(-27.8, 0.2), Vector2(-27.8, 5.8), Vector2(-23.2, 0.2), Vector2(-23.2, 5.8)]:
		outer.append(box(corner.x, corner.y, 0.4, 0.4, LEVEL2 - DECK_THICK, BLOCK))
	outer.append(deck(-23.0, -16.5, 2.6, 4.2, LEVEL2))
	outer.append(rail(-23.0, -16.5, 2.6, 2.75, LEVEL2, 0.6, DECK))
	outer.append_array(stairs(-27.4, -25.6, 6.0, 12.0, Toward.Z_MINUS, 0.0, LEVEL2))
	outer.append(rail(-28.0, -27.7, 0.0, 6.0, LEVEL2, 0.9))
	outer.append(rail(-27.7, -23.0, 0.0, 0.3, LEVEL2, 0.9))
	outer.append(rail(-23.3, -23.0, 0.3, 2.4, LEVEL2, 0.9))
	outer.append(rail(-23.3, -23.0, 4.4, 6.0, LEVEL2, 0.9))
	outer.append(rail(-25.4, -23.3, 5.7, 6.0, LEVEL2, 0.9))
	outer.append(box(-24.7, 1.7, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	outer.append(span(-28.0, -27.6, 1.7, 4.3, 0.0, 1.4, BLOCK))
	outer.append(box(-25.0, 3.0, 1.6, 1.6, 1.0, CRATE))
	# ---- 南西の家(x -27〜-20、z 20〜26)。北の階段で屋上に上がる ----
	outer.append_array(wall(false, -20.2, 20.0, 26.0, [door(21.5, 23.2)]))
	outer.append_array(wall(false, -26.8, 20.0, 26.0, [door(22.8, 24.5)]))
	outer.append_array(wall(true, 20.2, -26.6, -20.4, [window(-24.7, -22.7)]))
	outer.append_array(wall(true, 25.8, -26.6, -20.4, [door(-24.5, -22.8)]))
	outer.append(span(-27.0, -20.0, 20.0, 26.0, LEVEL2 - SLAB, LEVEL2, ROOF))
	outer.append(box(-21.5, 24.6, 1.4, 1.4, 1.0, CRATE))
	outer.append_array(stairs(-26.0, -20.0, 18.4, 20.0, Toward.X_MINUS, 0.0, LEVEL2, true))
	outer.append(rail(-24.3, -20.0, 20.0, 20.3, LEVEL2, 0.9))
	outer.append(rail(-20.3, -20.0, 20.3, 26.0, LEVEL2, 0.9))
	outer.append(rail(-27.0, -20.3, 25.7, 26.0, LEVEL2, 0.9))
	outer.append(rail(-27.0, -26.7, 20.0, 23.4, LEVEL2, 0.9))
	outer.append(box(-23.5, 23.0, 1.4, 1.4, 1.0, CRATE, LEVEL2))
	# ---- 外側の通り道の見通しを切る箱。長い箱(高さ2)には、隣の木箱から乗れる ----
	outer.append(span(-24.6, -22.2, 10.0, 15.0, 0.0, 2.0, TOWER))
	outer.append(box(-23.4, 15.8, 1.6, 1.6, 1.0, CRATE))
	outer.append(span(13.4, 18.4, -25.6, -23.2, 0.0, 2.0, TOWER))
	outer.append(box(12.6, -24.4, 1.6, 1.6, 1.0, CRATE))
	outer.append(box(-24.5, -14.5, 3.0, 3.0, 1.8, CRATE))
	outer.append(box(-24.0, -5.5, 4.0, 1.0, 1.8, BLOCK))
	outer.append(box(-29.9, -16.0, 2.2, 2.0, 1.8, BLOCK))
	outer.append(box(-29.9, -4.0, 2.2, 2.0, 1.8, BLOCK))
	outer.append(box(-29.9, 15.0, 2.2, 2.0, 1.8, BLOCK))
	outer.append(box(-17.0, -29.9, 2.0, 2.2, 1.8, BLOCK))
	outer.append(box(15.0, -29.9, 2.0, 2.2, 1.8, BLOCK))
	outer.append(box(-16.5, -25.8, 2.0, 1.6, 1.8, CRATE))
	outer.append(box(9.0, -24.7, 1.6, 1.6, 1.0, CRATE))
	return outer


static func boxes() -> Array[MapBox]:
	var all: Array[MapBox] = border(8.0, WALL)
	# 2階どうしをつなぐ橋と、その支え。真上に、上の橋の真ん中の床
	all.append_array([deck(-8.0, 8.0, -1.25, 1.25, LEVEL2), box(0.0, 0.0, 2.5, 2.5, LEVEL2 - DECK_THICK, TOWER), deck(-1.6, 1.6, -4.2, 4.2, TOP)])
	all.append_array(with_turned(_build_west()))
	all.append_array(with_turned(_build_outer()))
	return all


static func waypoints() -> PackedFloat64Array:
	return points_with_turned(PackedFloat64Array([
		-18, 0, -18, -18, 0, 18, 0, 0, -18, -18, 0, 0, -18, 0, -9, -18, 0, 9, -9, 0, -18, -9, 0, 18,
		-6, 0, -6, 0, 0, -5, -6, 0, 2, -6, 0, -13, -6, 0, 8,
		# 建物の中と出入り口
		-6, 0, 0, -10, 0, 0, -12.75, 0, 3, -12.75, 0, 6.5, -10.25, 0, -3, -10.25, 0, -6.5,
		# 階段・2階・橋
		-9, 0, 12.2, -9, LEVEL2, 3.5, -13, LEVEL2, -3, -9.5, LEVEL2, 0, -4, LEVEL2, 0,
		# 離れの中と上・見張り台・見張り台からの橋
		-10.5, 0, -11.5, -11, LEVEL2, -11.5, -12.5, LEVEL2, 9.5, -6, LEVEL2, 10.7,
		# 屋上・上の橋
		-9.5, TOP, 2.5, -13.5, TOP, -2, -1, TOP, 3,
		# 外側の地上と、倉庫・長屋・家の中
		-29, 0, -29, -29.5, 0, -9, -29.5, 0, 9, -29, 0, 29, -9, 0, -28, 17, 0, -28, -20.5, 0, 12.5, -23.5, 0, -10,
		-23.5, 0, -24, -3.5, 0, -26.5, -23.5, 0, 23.5,
		# 外側の屋上・見張り台・橋
		-25.5, LEVEL2, -23.5, -12.7, LEVEL2, -19, 3.5, LEVEL2, -26.5, -26, LEVEL2, 4, -25.5, LEVEL2, 24,
	]))

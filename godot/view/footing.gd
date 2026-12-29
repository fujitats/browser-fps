class_name Footing
extends RefCounted
## 足元の様子。マップに書き足さず、箱の形だけから読む。JS 版 js/view/footing.js と同じ計算。

## GROUND: 地面、BLOCK: 地面から積まれた箱や段、DECK: 下が空いた板(橋・屋上・上の階)
enum Kind { GROUND, BLOCK, DECK }

## 床から足までの高さ
var height: float
var kind: Kind = Kind.GROUND
## 頭の上に屋根があるか
var indoor: bool = false


static func at(x: float, y: float, z: float) -> Footing:
	var footing: Footing = Footing.new()
	var top: float = 0.0
	for b: MapBox in Arena.near(x, z):
		if not b.under(x, z):
			continue
		# 階段の途中では、滑らかに補った位置が段より少し低いことがある
		if b.y1 > top and b.y1 <= y + Rules.STEP_HEIGHT:
			top = b.y1
			footing.kind = Kind.DECK if b.y0 > 0.3 else Kind.BLOCK
		if b.y0 > y + 1.0:
			footing.indoor = true
	footing.height = y - top
	return footing

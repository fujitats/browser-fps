class_name SkillArt
extends RefCounted
## スキルの名前・説明・色・アイコンの絵。

## 効果の色。盾と加速は、無敵の水色・敵の線の赤やオレンジ・自分の分身の緑と見分けられる色にする
const WIRE: int = 0xb48cff
const SHIELD: int = 0xffd84a
const BOOST: int = 0xffffff
const SWAP: int = 0xff6fd8

const NAMES: Dictionary[Skill.Kind, String] = {
	Skill.Kind.SCAN: "サーチ", Skill.Kind.GRAPPLE: "グラップル", Skill.Kind.SHIELD: "シールド", Skill.Kind.BOOST: "スピード",
	Skill.Kind.SWAP: "入れ替え",
}
## 選択画面の説明。1行ずつ
const NOTES: Dictionary[Skill.Kind, Array] = {
	Skill.Kind.SCAN: ["壁の向こうの相手の", "位置を見る"],
	Skill.Kind.GRAPPLE: ["ワイヤーで飛ぶ。移動キーで", "曲がり、もう一度 E で外す"],
	Skill.Kind.SHIELD: ["前から来る弾を防ぐ。", "撃つと消える"],
	Skill.Kind.BOOST: ["撃ちながらでも", "速く動ける"],
	Skill.Kind.SWAP: ["視点にいちばん近い", "自分の分身と場所を入れ替わる"],
}


## on に、48×48 の枠の中の絵を描く。
static func draw(on: CanvasItem, kind: Skill.Kind, art: Color) -> void:
	match kind:
		Skill.Kind.SCAN: # 左下から広がる波と、見つけた相手
			for radius: float in [8.0, 15.0]:
				on.draw_arc(Vector2(12, 36), radius, -PI / 2.0, 0.0, 16, art, 3.0, true)
			for box: Rect2 in [Rect2(10, 34, 4, 4), Rect2(30, 9, 7, 7), Rect2(28, 18, 11, 11)]:
				on.draw_rect(box, art)
		Skill.Kind.GRAPPLE: # 右上の壁に刺さったワイヤーと、引かれる人
			on.draw_rect(Rect2(36, 8, 4, 18), art)
			on.draw_line(Vector2(19, 29), Vector2(34, 15), art, 2.5, true)
			on.draw_colored_polygon(PackedVector2Array([Vector2(36, 11), Vector2(36, 20), Vector2(29, 19)]), art)
			on.draw_rect(Rect2(14, 22, 6, 6), art)
			on.draw_rect(Rect2(11, 29, 9, 10), art)
		Skill.Kind.SHIELD: # 盾で止まる弾
			on.draw_colored_polygon(PackedVector2Array([Vector2(20, 9), Vector2(38, 14), Vector2(38, 27), Vector2(29, 39), Vector2(20, 32)]), art)
			for y: float in [16.0, 24.0]:
				on.draw_line(Vector2(9, y), Vector2(16, y), art, 3.0)
		Skill.Kind.BOOST: # 重なった矢印と、風の線
			for x: float in [18.0, 28.0]:
				on.draw_polyline(PackedVector2Array([Vector2(x, 12), Vector2(x + 10.0, 24), Vector2(x, 36)]), art, 4.0, true)
			for line: Vector3 in [Vector3(9, 18, 15), Vector3(7, 24, 20), Vector3(9, 30, 15)]:
				on.draw_line(Vector2(line.x, line.y), Vector2(line.z, line.y), art, 2.5)
		Skill.Kind.SWAP: # 2人と、行き来する矢印
			for x: float in [9.0, 32.0]:
				on.draw_rect(Rect2(x + 1.0, 17, 5, 5), art)
				on.draw_rect(Rect2(x, 23, 7, 9), art)
			for way: float in [-1.0, 1.0]:
				var mid: Vector2 = Vector2(24, 24.0 + way * 13.0)
				on.draw_line(mid - Vector2(way * 10.0, 0.0), mid + Vector2(way * 6.0, 0.0), art, 2.5)
				on.draw_colored_polygon(PackedVector2Array([mid + Vector2(way * 11.0, 0.0), mid + Vector2(way * 5.0, 4.5), mid + Vector2(way * 5.0, -4.5)]), art)

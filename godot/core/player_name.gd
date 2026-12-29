class_name PlayerName
extends RefCounted

const MAX_LENGTH: int = 12
const FALLBACK: String = "プレイヤー"


## 制御文字と前後の空白を除き、長さをそろえる。空なら決まった名前にする。
static func clean(name: String) -> String:
	var kept: String = ""
	for c: String in name:
		if c.unicode_at(0) >= 0x20 and c.unicode_at(0) != 0x7f:
			kept += c
	kept = kept.strip_edges().left(MAX_LENGTH)
	return FALLBACK if kept.is_empty() else kept

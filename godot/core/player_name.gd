class_name PlayerName
extends RefCounted

const MAX_LENGTH: int = 12
const FALLBACK: String = "プレイヤー"
## JS の trim が取り除く空白。strip_edges() は全角の空白などを残すので使わない
const SPACES: String = "\t\n\u000b\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff"


## 制御文字と前後の空白を除き、長さをそろえる。空なら決まった名前にする。
static func clean(name: String) -> String:
	var kept: String = ""
	for c: String in name:
		if c.unicode_at(0) >= 0x20 and c.unicode_at(0) != 0x7f:
			kept += c
	kept = _shorten(kept.lstrip(SPACES).rstrip(SPACES))
	return FALLBACK if kept.is_empty() else kept


## JS と同じ数え方で長さをそろえる。絵文字などは1つで2文字と数え、半分だけ残ることになるものは除く。
static func _shorten(name: String) -> String:
	var length: int = 0
	for i: int in name.length():
		length += 2 if name.unicode_at(i) > 0xffff else 1
		if length > MAX_LENGTH:
			return name.left(i)
	return name

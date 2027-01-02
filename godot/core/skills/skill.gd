class_name Skill
extends RefCounted
## E キーで使うスキルの一覧。人は Tab でいつでも1つを選ぶ。
## 次に使えるまでの待ち時間は、全部のスキルで1つだけ持つ。長さは使ったスキルで決まり、替えても残りは変わらないので、替えながら続けて使うことはできない。
## 足すときは、ここに並べ、core/skills/ に決まりのファイル、view/skills/skill_art.gd に名前と絵を足す。

enum Kind { SCAN, GRAPPLE, SHIELD, BOOST, SWAP }

## 通信と保存で使う名前。番号の順。並びが変わっても同じものになるように、番号は外へ出さない
const KEYS: Array[String] = ["scan", "grapple", "shield", "boost", "swap"]


static func is_key(key: Variant) -> bool:
	return key is String and KEYS.has(key)


## 知らない名前なら、初めから選ばれているサーチ。
static func from_key(key: String) -> Kind:
	return maxi(0, KEYS.find(key)) as Kind


## 使ってから、次に何かのスキルを使えるまでの秒。
static func interval(kind: Kind) -> float:
	match kind:
		Kind.GRAPPLE:
			return Grapple.INTERVAL
		Kind.SHIELD:
			return Shield.INTERVAL
		Kind.BOOST:
			return Boost.INTERVAL
		Kind.SWAP:
			return Swap.INTERVAL
	return Rules.SCAN_INTERVAL


## 効果が続く、いちばん長い秒。
static func effect_time(kind: Kind) -> float:
	match kind:
		Kind.GRAPPLE:
			return Grapple.HOLD_TIME
		Kind.SHIELD:
			return Shield.TIME
		Kind.BOOST:
			return Boost.TIME
		Kind.SWAP: # その場で終わる
			return 1.0
	return Rules.SCAN_SHOW_TIME

class_name RoomRules
extends RefCounted
## 部屋を作った人が選ぶ、部屋のルール。1人で遊ぶときも同じものを使う。選べるもの・既定・画面に出す言葉・効かせ方は、ここだけで決める。
## 項目を足すときは、KEYS・CAPTIONS・NOTES・変数と、選べるもの(choices)・言葉(name_of)・効かせ方(apply)に足す。画面・通信・保存・一覧はここから読むので、直さなくてよい。
## 効かせるのは static の値なので、1つの画面で同時に動く試合は1つだけ。

## 並べる順番。変数の名前と同じで、保存と通信にもこの名前を使う
const KEYS: Array[String] = ["clones", "absorb", "bounty", "health", "minutes", "map"]
const CAPTIONS: Dictionary[String, String] = {"clones": "分身", "absorb": "体の吸収", "bounty": "1位の懸賞金", "health": "体力", "minutes": "ラウンド", "map": "マップ"}
const NOTES: Dictionary[String, String] = {
	"clones": "倒された人の分身が出て、代わりに戦います。",
	"absorb": "倒された人の体に触れると、体力と弾が戻り、スキルをすぐに使えます。",
	"bounty": "2位を1点以上離した1位を倒すと、いつもより多く点が入ります。",
	"health": "全員の体力です。途中で変えても、減っている割合は変わりません。",
	"minutes": "1ラウンドの長さです。途中で変えると、今のラウンドの残り時間も変わります。",
	"map": "途中で変えると、次のラウンドから変わります。",
}
const HEALTH_NAMES: Dictionary[float, String] = {0.5: "半分", 1.0: "ふつう", 2.0: "2倍"}
const MINUTES: Array[int] = [3, 5, 10]
## マップを決めず、投票で選ぶ
const VOTED: int = 0

var clones: bool = true
var absorb: bool = true
var bounty: bool = true
## もとの体力の何倍か
var health: float = 1.0
var minutes: int = 5
## いつも使うマップの番号。VOTED なら、ラウンドごとに投票で決める
var map: int = VOTED


static func choices(key: String) -> Array:
	match key:
		"health":
			return HEALTH_NAMES.keys()
		"minutes":
			return MINUTES
		"map":
			return [VOTED] + Array(Arena.numbers())
	return [true, false]


static func name_of(key: String, value: Variant) -> String:
	match key:
		"health":
			return HEALTH_NAMES[value]
		"minutes":
			return "%d分" % value
		"map":
			return "投票で決める" if value == VOTED else Arena.name_of(value)
	return "あり" if value else "なし"


## 既定と違うものだけを、「分身 なし」のように並べる。
func differences() -> PackedStringArray:
	return changes_from(RoomRules.new())


func changes_from(before: RoomRules) -> PackedStringArray:
	var made: PackedStringArray = PackedStringArray()
	for key: String in KEYS:
		if get(key) != before.get(key):
			made.append("%s %s" % [CAPTIONS[key], name_of(key, get(key))])
	return made


## 1つだけ変えた写し。
func with(key: String, value: Variant) -> RoomRules:
	var made: RoomRules = from_dict(to_dict())
	made.set(key, value)
	return made


## 既定と違うものだけ。保存と通信に使う。
func to_dict() -> Dictionary:
	var made: Dictionary = {}
	var usual: RoomRules = RoomRules.new()
	for key: String in KEYS:
		if get(key) != usual.get(key):
			made[key] = get(key)
	return made


## 外から来たものは信用しない。選べるものと違う値は、既定のままにする。
static func from_dict(raw: Variant) -> RoomRules:
	var made: RoomRules = RoomRules.new()
	if not raw is Dictionary:
		return made
	for key: String in KEYS:
		var value: Variant = (raw as Dictionary).get(key)
		for choice: Variant in choices(key):
			var alike: bool = value is bool if choice is bool else value is int or value is float # 通信を通ると、整数も小数になる
			if alike and value == choice:
				made.set(key, choice)
	return made


## このルールを効かせる。試合の途中なら、続けて GameWorld.fit_rules() で合わせ直す。
func apply() -> void:
	var values: Dictionary = {}
	if not clones:
		values["Clone.LIMIT"] = 0
	if health != 1.0:
		values["Rules.MAX_HP"] = roundi(Tuning.usual("Rules.MAX_HP") * health)
	if minutes != RoomRules.new().minutes:
		values["RoundClock.PLAY_SECONDS"] = minutes * 60.0
	Tuning.rebase(values)
	Corpses.ABSORBED = absorb
	Bounty.OFFERED = bounty
	MapVote.FIXED = map

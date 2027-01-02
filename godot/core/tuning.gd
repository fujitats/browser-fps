class_name Tuning
extends RefCounted
## デバッグの画面で変えられる数値の一覧と、その変え方。数値を変えてよいのはこのファイルだけ。
## 数値そのものと既定の値は、Rules などの元の場所に static var で書いてある。ここには、説明・範囲・刻みだけを置く。
## 変えた数値は「名前 → 値」の辞書(既定と違うものだけ)でやり取りする。名前は、コードでの場所と同じにする。

const LEVELS: Dictionary[BotStrength.Level, String] = {BotStrength.Level.WEAK: "弱", BotStrength.Level.NORMAL: "中", BotStrength.Level.STRONG: "強"}


class Item extends RefCounted:
	## 書き出し・保存・通信で使う名前
	var key: String
	var label: String
	var unit: String
	var low: float
	var high: float
	var step: float
	var note: String
	## 既定の値。整数か小数かも、これで決まる
	var start: Variant
	var _owner: Object
	var _name: StringName

	func now() -> Variant:
		return _owner.get(_name)


class Group extends RefCounted:
	var name: String
	var items: Array[Item] = []


## 読んだ結果。
class Reading extends RefCounted:
	var values: Dictionary = {}
	## 知らない名前か、数ではなかったもの
	var skipped: PackedStringArray = PackedStringArray()
	## 範囲の外だったので、端に寄せたもの
	var limited: PackedStringArray = PackedStringArray()


static var _groups: Array[Group] = _make_groups()
static var _changed: Dictionary = {}
## 部屋のルール(RoomRules)で、既定の代わりに使う数値
static var _base: Dictionary = {}


static func groups() -> Array[Group]:
	return _groups


static func items() -> Array[Item]:
	var all: Array[Item] = []
	for group: Group in _groups:
		all.append_array(group.items)
	return all


## 既定と違う数値だけの写し。
static func changed() -> Dictionary:
	return _changed.duplicate()


static func is_changed() -> bool:
	return not _changed.is_empty()


## 数値を values のとおりにする。values にないものは既定に戻す。試合の途中なら Session.change_rules() を使う。
static func apply(values: Dictionary) -> void:
	_changed = read(values).values
	for item: Item in items():
		item._owner.set(item._name, _changed.get(item.key, _base.get(item.key, item.start)))


## 既定の代わりに使う数値を決める。デバッグの画面で変えた数値は、その上に重なる。is_changed と changed には入らない。
static func rebase(values: Dictionary) -> void:
	_base = values
	apply(_changed)


## コードに書いてある、既定の値。
static func usual(key: String) -> Variant:
	return items().filter(func(item: Item) -> bool: return item.key == key)[0].start


## 外から来た数値を確かめる。範囲に収め、刻みに合わせ、既定と同じものは除く。
static func read(raw: Dictionary) -> Reading:
	var reading: Reading = Reading.new()
	var known: Dictionary = {}
	for item: Item in items():
		known[item.key] = true
		if not raw.has(item.key):
			continue
		var value: Variant = raw[item.key]
		if not (value is float or value is int) or not is_finite(value):
			reading.skipped.append(item.key)
			continue
		if value < item.low or value > item.high:
			reading.limited.append(item.key)
		# 小数4桁の数に直すと、書き出しても送っても、同じ値のまま変わらない
		var fitted: float = String.num(clampf(snappedf(value, item.step), item.low, item.high), 4).to_float()
		if not is_equal_approx(fitted, item.start):
			reading.values[item.key] = roundi(fitted) if item.start is int else fitted
	for key: Variant in raw:
		if not known.has(key):
			reading.skipped.append(str(key))
	return reading


## 数値(既定と違うものだけ)を、人が読める文字にする。
static func to_text(values: Dictionary) -> String:
	return JSON.stringify(values, "  ", false)


## to_text で書き出した文字を読む。文字の形が違えば null。
static func from_text(text: String) -> Reading:
	var json: JSON = JSON.new() # parse_string と違い、読めなくてもエラーを出さない
	return read(json.data) if json.parse(text) == OK and json.data is Dictionary else null


static func _group(name: String, items_of_group: Array[Item]) -> Group:
	var group: Group = Group.new()
	group.name = name
	group.items = items_of_group
	return group


## where は "Rules.SPRINT_SPEED" のような、コードでの場所。
static func _item(where: String, label: String, unit: String, low: float, high: float, step: float, note: String = "") -> Item:
	var owners: Dictionary[String, Script] = {"Rules": Rules, "Shotgun": Shotgun, "Clone": Clone, "Corpse": Corpse, "RoundClock": RoundClock, "BotBrain": BotBrain,
		"Grapple": Grapple, "Shield": Shield, "Boost": Boost, "Swap": Swap}
	return _item_of(owners[where.get_slice(".", 0)], where.get_slice(".", 1), where, label, unit, low, high, step, note)


static func _item_of(owner: Object, name: String, key: String, label: String, unit: String, low: float, high: float, step: float, note: String) -> Item:
	var item: Item = Item.new()
	item._owner = owner
	item._name = name
	item.key = key
	item.label = label
	item.unit = unit
	item.low = low
	item.high = high
	item.step = step
	item.note = note
	item.start = item.now()
	return item


static func _make_groups() -> Array[Group]:
	var made: Array[Group] = [
		_group("射撃", [
			_item("Rules.BODY_DAMAGE", "通常の射撃の威力（頭以外）", "", 0, 200, 1),
			_item("Rules.HEAD_DAMAGE", "通常の射撃の威力（頭）", "", 0, 200, 1),
			_item("Rules.SCOPED_BODY_DAMAGE", "スコープの一発の威力（頭以外）", "", 0, 100, 1, "弾1発あたり。残っている弾の数を掛けます"),
			_item("Rules.SCOPED_HEAD_DAMAGE", "スコープの一発の威力（頭）", "", 0, 100, 1, "弾1発あたり。残っている弾の数を掛けます"),
			_item("Rules.FALLOFF_END", "威力が下がりきる距離", "m", 5, 100, 1, "目の前からここまで、滑らかに下がります"),
			_item("Rules.FALLOFF_MIN", "下がりきった後の威力", "倍", 0, 1, 0.05, "1 にすると、離れても下がりません"),
			_item("Rules.SCOPED_FALLOFF_STRETCH", "スコープの一発の威力が下がりきる距離", "倍", 0.5, 5, 0.1, "通常の射撃の何倍の距離か"),
			_item("Rules.FIRE_INTERVAL", "連射の間隔", "秒", 0.04, 1, 0.01, "短いほど速く撃てます"),
			_item("Rules.MAGAZINE", "一度に込める弾の数", "発", 1, 100, 1, "増やした分は、次のリロードから入ります"),
			_item("Rules.RELOAD_TIME", "リロードの時間", "秒", 0.1, 5, 0.1),
		]),
		_group("ショットガン", [
			_item("Shotgun.BODY_DAMAGE", "威力（頭以外）", "", 0, 100, 1, "使った弾1発あたり。残っている弾の数を掛けます"),
			_item("Shotgun.HEAD_DAMAGE", "威力（頭）", "", 0, 100, 1, "使った弾1発あたり。残っている弾の数を掛けます"),
			_item("Shotgun.FALLOFF_SCALE", "離れたときの威力の減り方", "倍", 0, 5, 0.1, "同じ距離で、通常の射撃の何倍減るか"),
			_item("Shotgun.PELLETS", "1回で出る散弾の数", "発", 1, 20, 1, "威力は弾の数で分けます"),
			_item("Shotgun.SPREAD", "散る範囲の大きさ", "", 0, 0.3, 0.005, "0.01 で、10m 先の約10cm"),
			_item("Shotgun.HOLD", "スコープに切り替わるまでの、右クリックの長さ", "秒", 0.05, 0.5, 0.01, "これより短く離すと、ショットガンを撃ちます"),
		]),
		_group("弾の散り", [
			_item("Rules.SPREAD_MAX", "撃ち続けたときの散りの大きさ", "", 0, 0.2, 0.005, "0.01 で、10m 先の約10cm"),
			_item("Rules.SPREAD_PER_SHOT", "1回撃つごとの広がり", "", 0, 1, 0.005, "1 なら、1回で最も広がります。同時に出る弾の増え方も、これで決まります"),
			_item("Rules.SPREAD_DELAY", "撃つのをやめてから戻り始めるまで", "秒", 0, 2, 0.05),
			_item("Rules.SPREAD_RECOVERY", "戻る速さ", "/秒", 0.1, 10, 0.1, "2.5 なら、最も広がった所から0.4秒で戻ります"),
			_item("Rules.PELLETS_MAX", "最も広がったときに同時に出る弾の数", "発", 1, 20, 1, "撃ち始めは1発で、広がりに比例して増えます。威力は弾の数で分けます。1 にすると増えません"),
			_item("Rules.SPREAD_CROUCH", "しゃがんだときの散り", "倍", 0, 2, 0.05),
			_item("Rules.SPREAD_AIR", "空中での散り", "倍", 0, 5, 0.1),
		]),
		_group("移動", [
			_item("Rules.SPRINT_SPEED", "走る速さ", "m/秒", 1, 30, 0.5, "ボットの速さも変わります"),
			_item("Rules.CROUCH_SPEED", "しゃがみ歩きの速さ", "m/秒", 0.5, 15, 0.5, "スライディングは、この速さまで落ちると終わります"),
			_item("Rules.SLIDE_SPEED", "スライディングの滑り出しの速さ", "m/秒", 1, 40, 0.5),
			_item("Rules.SLIDE_FRICTION", "スライディングの減速", "m/秒²", 1, 30, 0.5, "小さいほど長く滑ります"),
			_item("Rules.JUMP_SPEED", "ジャンプの勢い", "m/秒", 0, 15, 0.5, "弱くすると、ボットは木箱に乗れなくなります"),
			_item("Rules.GRAVITY", "重力", "m/秒²", 5, 60, 1, "小さいほど、ふわりと跳びます"),
		]),
		_group("体力・復活", [
			_item("Rules.MAX_HP", "体力", "", 1, 1000, 1, "人とボットの体力。分身は、いつもこの半分です。今の体力は、割合を保って変わります"),
			_item("Corpse.HEAL", "倒された人の体を吸収すると戻る体力", "", 0, 1000, 1, "分身の体も同じです。体力の上限は超えません。弾はいつも満タンになります"),
			_item("Corpse.SECONDS", "倒された人の体が残る時間", "秒", 1, 60, 1),
			_item("Corpse.REACH", "体に触れたことになる距離", "m", 0.5, 5, 0.1),
			_item("Rules.RESPAWN_DELAY", "自動で復活するまでの時間", "秒", 0, 30, 0.5),
			_item("Rules.GUARD_TIME", "復活した後の無敵の時間", "秒", 0, 30, 0.5),
		]),
		_group("スキル", [
			_item("Rules.SCAN_INTERVAL", "サーチを使った後の待ち時間", "秒", 0.5, 60, 0.5),
			_item("Rules.SCAN_SHOW_TIME", "サーチで位置が見える時間", "秒", 0.5, 30, 0.5),
			_item("Grapple.INTERVAL", "グラップルを使った後の待ち時間", "秒", 0.5, 60, 0.5),
			_item("Grapple.REACH", "グラップルが届く距離", "m", 5, 90, 1),
			_item("Grapple.SPEED", "グラップルで引き寄せられる速さ", "m/秒", 5, 40, 0.5),
			_item("Grapple.PULL", "グラップルの引く強さ", "m/秒²", 25, 200, 5, "大きいほど、すぐに速くなります"),
			_item("Grapple.HOLD_TIME", "ワイヤーが自動で外れるまでの時間", "秒", 0.5, 10, 0.5),
			_item("Shield.INTERVAL", "シールドを使った後の待ち時間", "秒", 0.5, 60, 0.5),
			_item("Shield.TIME", "シールドが出ている時間", "秒", 0.5, 30, 0.5),
			_item("Boost.INTERVAL", "スピードを使った後の待ち時間", "秒", 0.5, 60, 0.5),
			_item("Boost.TIME", "スピードの続く時間", "秒", 0.5, 30, 0.5),
			_item("Boost.SPEED", "スピードの間の速さ", "倍", 1, 3, 0.05),
			_item("Swap.INTERVAL", "入れ替えを使った後の待ち時間", "秒", 0.5, 60, 0.5),
			_item("Rules.BLINK_INTERVAL", "ブリンクを次に使えるまでの時間", "秒", 0.1, 30, 0.1),
			_item("Rules.BLINK_SPEED", "ブリンクの速さ", "m/秒", 5, 60, 1),
			_item("Rules.BLINK_TIME", "ブリンクで進む時間", "秒", 0.05, 0.5, 0.01),
			_item("Rules.SLIDE_INTERVAL", "スライディングを次に使えるまでの時間", "秒", 0.1, 10, 0.1),
		]),
		_group("分身・ラウンド", [
			_item("Clone.LIMIT", "1人が持てる分身の上限", "体", 0, 8, 1, "0 にすると出ません。順位の数より多くは出ません"),
			_item("RoundClock.PLAY_SECONDS", "ラウンドの長さ", "秒", 10, 1800, 10, "途中で変えると、過ぎた時間はそのままで残りが変わります"),
			_item("RoundClock.RESULT_SECONDS", "結果の画面の時間", "秒", 1, 60, 1),
			_item("RoundClock.VOTE_SECONDS", "次のマップの投票の時間", "秒", 1, 60, 1),
		]),
		_group("ボット", [
			_item("Rules.SOLO_BOTS", "1人で遊ぶときのボットの数", "体", 0, 10, 1),
			_item("Rules.ROOM_BOTS", "部屋のボットの数", "体", 0, 10, 1, "試合中に変えると、ボットを入れずに作った部屋にも出ます"),
			_item("BotBrain.SIGHT_RANGE", "ボットが相手を見つける距離", "m", 1, 90, 1),
		]),
	]
	for level: BotStrength.Level in LEVELS:
		var strength: BotStrength = BotStrength.of(level)
		var key: String = "BotStrength.%s." % BotStrength.Level.find_key(level)
		var group: Group = _group("ボットの強さ「%s」" % LEVELS[level], [])
		for row: Array in [
			["reaction", "見つけてから撃ち始めるまでの時間", "秒", 5.0, 0.05, ""],
			["aim_error", "狙いのぶれ", "", 0.5, 0.005, "小さいほど正確。0.01 で、10m 先の左右10cm まで"],
			["fire_rate", "撃つ回数の目安", "回/秒", 20.0, 0.1, "連射の間隔より速くは撃てません"],
			["full_shot_rate", "まとめ撃ちを狙う回数の目安", "回/秒", 5.0, 0.01, ""],
			["blink_rate", "ブリンクを使う回数の目安", "回/秒", 5.0, 0.01, "使える場面にいる間。次に使えるまでの時間は人と同じ"],
			["slide_rate", "スライディングを使う回数の目安", "回/秒", 5.0, 0.01, "使える場面にいる間。次に使えるまでの時間は人と同じ"],
			["scan_rate", "サーチを使う回数の目安", "回/秒", 5.0, 0.01, "相手を探している間。次に使えるまでの時間は人と同じ"],
			["shield_rate", "シールドを使う回数の目安", "回/秒", 5.0, 0.01, "撃ち合いで弾を込めている間。次に使えるまでの時間は人と同じ"],
		]:
			var note: String = row[5]
			if level == BotStrength.Level.NORMAL and row[0] == "reaction":
				note = "「中」は、分身の強さにもなります"
			group.items.append(_item_of(strength, row[0], key + row[0], row[1], row[2], 0.0, row[3], row[4], note))
		made.append(group)
	return made

class_name Wire
extends RefCounted
## 部屋の人どうしが送り合う知らせの形。JS 版 js/core/protocol.js と js/session.js と同じ欄にして、JS 版の部屋ともつながるようにする。
## 欄の名前を知っているのはこのファイルだけ。

## 部屋に入るときに比べる版。JS 版の VERSION(通信の形と地形から作る)の写しで、違えばテストが失敗する
const VERSION: String = "4+scan+hitfrom+guard+map1ti02lv"
## 欄に入るべきもの。ID は1以上、COUNT は0以上の整数、POINT は3つの数。数はどれも有限
enum Is { ID, COUNT, NUMBER, FLAG, TEXT, POINT }

## 部屋の親から届く、1人分の状態に必ずある欄
const PLAYER_FIELDS: Dictionary[String, Is] = {
	"id": Is.ID, "name": Is.TEXT, "bot": Is.FLAG, "color": Is.COUNT, "x": Is.NUMBER, "y": Is.NUMBER, "z": Is.NUMBER,
	"yaw": Is.NUMBER, "pitch": Is.NUMBER, "crouch": Is.NUMBER, "sliding": Is.FLAG, "hp": Is.COUNT, "alive": Is.FLAG,
	"kills": Is.COUNT, "deaths": Is.COUNT, "life": Is.ID, "guard": Is.NUMBER, "respawnIn": Is.NUMBER,
}
## 出来事の種類ごとに必ずある欄。scan の marks は、まだ使えなかったときに null になる(欄そのものは必ずある)ので別に見る
const EVENT_FIELDS: Dictionary[String, Dictionary] = {
	"shot": {"by": Is.ID, "from": Is.POINT, "to": Is.POINT, "scoped": Is.FLAG, "bullets": Is.COUNT},
	"hit": {"by": Is.ID, "target": Is.ID, "head": Is.FLAG, "amount": Is.COUNT, "from": Is.POINT},
	"kill": {"by": Is.ID, "target": Is.ID, "byName": Is.TEXT, "targetName": Is.TEXT},
	"scan": {"only": Is.ID, "wait": Is.NUMBER},
	"scanned": {"only": Is.ID},
	"joined": {"name": Is.TEXT},
	"left": {"name": Is.TEXT},
}
const MARK_FIELDS: Dictionary[String, Is] = {"id": Is.ID, "life": Is.ID, "x": Is.NUMBER, "y": Is.NUMBER, "z": Is.NUMBER, "crouch": Is.NUMBER}
## 桁落ちせずに表せる整数の上限
const LARGEST_WHOLE: float = 9007199254740991.0
const BYE: Dictionary = {"type": "bye"}
const FULL: Dictionary = {"type": "full"}
const WRONG_VERSION: Dictionary = {"type": "version"}


## 参加者から届いた知らせ。type ごとに使う欄だけが入る。
class GuestMessage extends RefCounted:
	var type: String
	var version: String = ""
	var name: String = ""
	## 圧縮した知らせ(Parcel)を読めるか
	var can_unpack: bool = false
	var pose: Pose = null
	var life: int = 0
	var view_time: float = 0.0
	var scoped: bool = false


# ---- 参加者から部屋の親へ ----

## canUnpack は Godot 版だけの欄。JS 版の親は読まずに捨てる。
static func hello(name: String) -> Dictionary:
	return {"type": "hello", "version": VERSION, "name": PlayerName.clean(name), "canUnpack": true}


## type は state か scan。
static func with_pose(type: String, pose: Pose) -> Dictionary:
	return {"type": type, "x": pose.x, "y": pose.y, "z": pose.z, "yaw": pose.yaw, "pitch": pose.pitch,
		"crouch": pose.crouch, "sliding": pose.sliding, "stepOffset": pose.step_offset, "life": pose.life}


static func fire(pose: Pose, view_time: float, scoped: bool) -> Dictionary:
	return with_pose("fire", pose).merged({"viewTime": view_time, "scoped": scoped})


## type は reload か unguard か respawn。respawn は Godot 版だけのもので、JS 版の親は読まずに捨てる。
static func with_life(type: String, life: int) -> Dictionary:
	return {"type": type, "life": life}


## 相手の画面は信用しない。おかしな値があれば null。
static func parse_guest(m: Dictionary) -> GuestMessage:
	var parsed: GuestMessage = GuestMessage.new()
	if not m.get("type") is String:
		return null
	parsed.type = m.type
	match parsed.type:
		"hello":
			parsed.version = m.version if m.get("version") is String else ""
			parsed.name = PlayerName.clean(m.name if m.get("name") is String else "")
			parsed.can_unpack = _flag(m, "canUnpack")
			return parsed
		"state", "scan", "fire":
			parsed.pose = _parse_pose(m)
			if parsed.pose == null:
				return null
			if parsed.type == "fire":
				if not _within(m.get("viewTime"), 0.0, 1e9) or not m.get("scoped") is bool:
					return null
				parsed.view_time = m.viewTime
				parsed.scoped = m.scoped
			return parsed
		"reload", "unguard", "respawn":
			if not _whole(m.get("life")):
				return null
			parsed.life = int(m.life)
			return parsed
	return null


static func _parse_pose(m: Dictionary) -> Pose:
	var step_offset: Variant = m.get("stepOffset")
	if step_offset == null:
		step_offset = 0.0
	if not _within(m.get("x"), -Arena.HALF, Arena.HALF) or not _within(m.get("y"), 0.0, 20.0) or not _within(m.get("z"), -Arena.HALF, Arena.HALF) \
			or not _within(m.get("yaw"), -1e6, 1e6) or not _within(m.get("pitch"), -1.6, 1.6) or not _whole(m.get("life")) \
			or not _within(m.get("crouch"), 0.0, 1.0) or not m.get("sliding") is bool or not _within(step_offset, -0.6, 0.6):
		return null
	var pose: Pose = Pose.new()
	pose.x = m.x
	pose.y = m.y
	pose.z = m.z
	pose.yaw = m.yaw
	pose.pitch = m.pitch
	pose.crouch = m.crouch
	pose.sliding = m.sliding
	pose.step_offset = step_offset
	pose.life = int(m.life)
	return pose


static func _is_number(v: Variant) -> bool:
	return v is float or v is int


static func _within(v: Variant, low: float, high: float) -> bool:
	return _is_number(v) and is_finite(v) and v >= low and v <= high


static func _whole(v: Variant) -> bool:
	return _is_number(v) and is_finite(v) and v == floorf(v)


# ---- 部屋の親から参加者へ ----

static func welcome(id: int, snapshot: Snapshot) -> Dictionary:
	return {"type": "welcome", "id": id, "snapshot": from_snapshot(snapshot), "canRespawn": true}


## 入室の返事をくれた親が、待たずに復活する知らせ(respawn)を受け取れるか。JS 版の親の返事には、この欄がない。
static func can_respawn(m: Dictionary) -> bool:
	return _flag(m, "canRespawn")


static func state_of_match(snapshot: Snapshot, events: Array[GameEvent]) -> Dictionary:
	return {"type": "snapshot", "snapshot": from_snapshot(snapshot), "events": events.map(from_event)}


static func single_event(event: GameEvent) -> Dictionary:
	return {"type": "event", "event": from_event(event)}


static func from_snapshot(snapshot: Snapshot) -> Dictionary:
	var players: Array = []
	for p: Snapshot.PlayerView in snapshot.players:
		var row: Dictionary = {"id": p.id, "name": p.name, "bot": p.bot, "color": p.color, "x": _short(p.x), "y": _short(p.y), "z": _short(p.z),
			"yaw": _short(p.yaw), "pitch": _short(p.pitch), "crouch": _short(p.crouch), "sliding": p.sliding, "hp": p.hp, "alive": p.alive,
			"kills": p.kills, "deaths": p.deaths, "life": p.life, "guard": _short(p.guard), "respawnIn": _short(p.respawn_in)}
		if p.owner != 0: # 分身だけに付ける、Godot 版だけの欄。JS 版は読まずに捨て、ふつうのボットとして描く
			row.owner = p.owner
		players.append(row)
	return {"time": snapshot.time, "players": players}


## 小数を3桁(1mm・約0.06度)にする。画面では違いが分からず、送る量は半分ほどになる。
static func _short(v: float) -> float:
	return roundf(v * 1000.0) / 1000.0


static func _short_point(v: PackedFloat64Array) -> Array:
	return Array(v).map(_short)


## 人の番号。1以上の整数でなければ 0。
static func to_id(v: Variant) -> int:
	return int(v) if _is(v, Is.ID) else 0


## 必要な欄がすべてあり、型も合っているか。欠けた欄を 0 などで補うと、壊れた知らせが正しい状態に見えてしまう。
static func _has(value: Variant, fields: Dictionary) -> bool:
	if not value is Dictionary:
		return false
	for key: String in fields:
		if not _is((value as Dictionary).get(key), fields[key]):
			return false
	return true


static func _is(v: Variant, what: Is) -> bool:
	match what:
		Is.ID:
			return _whole(v) and v >= 1 and v <= LARGEST_WHOLE
		Is.COUNT:
			return _whole(v) and v >= 0 and v <= LARGEST_WHOLE
		Is.NUMBER:
			return _is_number(v) and is_finite(v)
		Is.FLAG:
			return v is bool
		Is.TEXT:
			return v is String
		_:
			return v is Array and (v as Array).size() == 3 and (v as Array).all(_is.bind(Is.NUMBER))


## 1つでも欄が足りないか、型が違えば null。
static func to_snapshot(value: Variant) -> Snapshot:
	if not _has(value, {"time": Is.NUMBER}) or not (value as Dictionary).get("players") is Array:
		return null
	var snapshot: Snapshot = Snapshot.new()
	snapshot.time = value.time
	for d: Variant in value.players:
		if not _has(d, PLAYER_FIELDS) or (d.has("owner") and not _is(d.owner, Is.ID)):
			return null
		var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
		p.id = int(d.id)
		p.name = d.name
		p.bot = d.bot
		p.color = int(d.color)
		p.x = d.x
		p.y = d.y
		p.z = d.z
		p.yaw = d.yaw
		p.pitch = d.pitch
		p.crouch = d.crouch
		p.sliding = d.sliding
		p.hp = int(d.hp)
		p.alive = d.alive
		p.kills = int(d.kills)
		p.deaths = int(d.deaths)
		p.life = int(d.life)
		p.guard = d.guard
		p.respawn_in = d.respawnIn
		p.owner = int(_number(d, "owner"))
		snapshot.players.append(p)
	return snapshot


static func from_event(e: GameEvent) -> Dictionary:
	match e.kind:
		GameEvent.Kind.SHOT:
			return {"type": "shot", "by": e.by, "from": _short_point(e.from), "to": _short_point(e.to), "scoped": e.scoped, "bullets": e.bullets}
		GameEvent.Kind.HIT:
			return {"type": "hit", "by": e.by, "target": e.target, "head": e.head, "amount": e.amount, "from": _short_point(e.from)}
		GameEvent.Kind.KILL:
			var kill: Dictionary = {"type": "kill", "by": e.by, "target": e.target, "byName": e.by_name, "targetName": e.target_name}
			if e.target_clone: # 分身を倒したときだけに付ける、Godot 版だけの欄
				kill.targetClone = true
			return kill
		GameEvent.Kind.SCAN:
			var marks: Variant = null # まだ使えなかったときは null
			if e.accepted:
				marks = e.marks.map(func(m: GameEvent.Mark) -> Dictionary:
					return {"id": m.id, "life": m.life, "x": _short(m.x), "y": _short(m.y), "z": _short(m.z), "crouch": _short(m.crouch)})
			return {"type": "scan", "only": e.only, "wait": e.wait, "marks": marks}
		GameEvent.Kind.SCANNED:
			return {"type": "scanned", "only": e.only}
		GameEvent.Kind.JOINED:
			return {"type": "joined", "name": e.name}
		_:
			return {"type": "left", "name": e.name}


## 知らない出来事と、読めない形は null。
static func to_event(value: Variant) -> GameEvent:
	if not value is Dictionary:
		return null
	var d: Dictionary = value
	if not d.get("type") is String or not EVENT_FIELDS.has(d.type) or not _has(d, EVENT_FIELDS[d.type]):
		return null
	var e: GameEvent = GameEvent.new(GameEvent.Kind[(d.type as String).to_upper()])
	e.only = int(_number(d, "only"))
	e.by = int(_number(d, "by"))
	e.target = int(_number(d, "target"))
	e.scoped = _flag(d, "scoped")
	e.bullets = int(_number(d, "bullets"))
	e.head = _flag(d, "head")
	e.amount = int(_number(d, "amount"))
	e.by_name = _text(d, "byName")
	e.target_name = _text(d, "targetName")
	e.target_clone = _flag(d, "targetClone")
	e.name = _text(d, "name")
	e.wait = _number(d, "wait")
	e.from = _point(d.get("from"))
	e.to = _point(d.get("to"))
	if e.kind == GameEvent.Kind.SCAN and not (d.has("marks") and (d.marks == null or d.marks is Array)):
		return null
	e.accepted = d.get("marks") is Array
	if e.accepted:
		for found: Variant in d.marks:
			if not _has(found, MARK_FIELDS):
				return null
			var mark: GameEvent.Mark = GameEvent.Mark.new()
			mark.id = int(found.id)
			mark.life = int(found.life)
			mark.x = found.x
			mark.y = found.y
			mark.z = found.z
			mark.crouch = found.crouch
			e.marks.append(mark)
	return e


## 以下は、その種類の出来事にない欄を初期値にするためのもの。必要な欄は、読む前に検査してある。
static func _number(d: Dictionary, key: String) -> float:
	var v: Variant = d.get(key)
	return float(v) if _is_number(v) else 0.0


static func _flag(d: Dictionary, key: String) -> bool:
	return d.get(key) is bool and d[key]


static func _text(d: Dictionary, key: String) -> String:
	return d[key] if d.get(key) is String else ""


static func _point(v: Variant) -> PackedFloat64Array:
	return PackedFloat64Array(v) if _is(v, Is.POINT) else PackedFloat64Array()

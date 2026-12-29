class_name Wire
extends RefCounted
## 部屋の人どうしが送り合う知らせの形。JS 版 js/core/protocol.js と js/session.js と同じ欄にして、JS 版の部屋ともつながるようにする。
## 欄の名前を知っているのはこのファイルだけ。

## 部屋に入るときに比べる版。JS 版の VERSION(通信の形と地形から作る)の写しで、違えばテストが失敗する
const VERSION: String = "4+scan+hitfrom+guard+map1ti02lv"
const BYE: Dictionary = {"type": "bye"}
const FULL: Dictionary = {"type": "full"}
const WRONG_VERSION: Dictionary = {"type": "version"}


## 参加者から届いた知らせ。type ごとに使う欄だけが入る。
class GuestMessage extends RefCounted:
	var type: String
	var version: String = ""
	var name: String = ""
	var pose: Pose = null
	var life: int = 0
	var view_time: float = 0.0
	var scoped: bool = false


# ---- 参加者から部屋の親へ ----

static func hello(name: String) -> Dictionary:
	return {"type": "hello", "version": VERSION, "name": PlayerName.clean(name)}


## type は state か scan。
static func with_pose(type: String, pose: Pose) -> Dictionary:
	return {"type": type, "x": pose.x, "y": pose.y, "z": pose.z, "yaw": pose.yaw, "pitch": pose.pitch,
		"crouch": pose.crouch, "sliding": pose.sliding, "stepOffset": pose.step_offset, "life": pose.life}


static func fire(pose: Pose, view_time: float, scoped: bool) -> Dictionary:
	return with_pose("fire", pose).merged({"viewTime": view_time, "scoped": scoped})


## type は reload か unguard。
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
		"reload", "unguard":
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
	return {"type": "welcome", "id": id, "snapshot": from_snapshot(snapshot)}


static func state_of_match(snapshot: Snapshot, events: Array[GameEvent]) -> Dictionary:
	return {"type": "snapshot", "snapshot": from_snapshot(snapshot), "events": events.map(from_event)}


static func single_event(event: GameEvent) -> Dictionary:
	return {"type": "event", "event": from_event(event)}


static func from_snapshot(snapshot: Snapshot) -> Dictionary:
	var players: Array = []
	for p: Snapshot.PlayerView in snapshot.players:
		players.append({"id": p.id, "name": p.name, "bot": p.bot, "color": p.color, "x": p.x, "y": p.y, "z": p.z,
			"yaw": p.yaw, "pitch": p.pitch, "crouch": p.crouch, "sliding": p.sliding, "hp": p.hp, "alive": p.alive,
			"kills": p.kills, "deaths": p.deaths, "life": p.life, "guard": p.guard, "respawnIn": p.respawn_in})
	return {"time": snapshot.time, "players": players}


## 人の番号。1以上の整数でなければ 0。
static func to_id(v: Variant) -> int:
	return int(v) if _whole(v) and v >= 1 else 0


## 読めない形なら null。
static func to_snapshot(value: Variant) -> Snapshot:
	if not value is Dictionary or not (value as Dictionary).get("players") is Array:
		return null
	var snapshot: Snapshot = Snapshot.new()
	snapshot.time = _number(value, "time")
	for d: Variant in value.players:
		if not d is Dictionary:
			return null
		var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
		p.id = int(_number(d, "id"))
		p.name = _text(d, "name")
		p.bot = _flag(d, "bot")
		p.color = int(_number(d, "color"))
		p.x = _number(d, "x")
		p.y = _number(d, "y")
		p.z = _number(d, "z")
		p.yaw = _number(d, "yaw")
		p.pitch = _number(d, "pitch")
		p.crouch = _number(d, "crouch")
		p.sliding = _flag(d, "sliding")
		p.hp = int(_number(d, "hp"))
		p.alive = _flag(d, "alive")
		p.kills = int(_number(d, "kills"))
		p.deaths = int(_number(d, "deaths"))
		p.life = int(_number(d, "life"))
		p.guard = _number(d, "guard")
		p.respawn_in = _number(d, "respawnIn")
		snapshot.players.append(p)
	return snapshot


static func from_event(e: GameEvent) -> Dictionary:
	match e.kind:
		GameEvent.Kind.SHOT:
			return {"type": "shot", "by": e.by, "from": Array(e.from), "to": Array(e.to), "scoped": e.scoped, "bullets": e.bullets}
		GameEvent.Kind.HIT:
			return {"type": "hit", "by": e.by, "target": e.target, "head": e.head, "amount": e.amount, "from": Array(e.from)}
		GameEvent.Kind.KILL:
			return {"type": "kill", "by": e.by, "target": e.target, "byName": e.by_name, "targetName": e.target_name}
		GameEvent.Kind.SCAN:
			var marks: Variant = null # まだ使えなかったときは null
			if e.accepted:
				marks = e.marks.map(func(m: GameEvent.Mark) -> Dictionary:
					return {"id": m.id, "life": m.life, "x": m.x, "y": m.y, "z": m.z, "crouch": m.crouch})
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
	var kind: int = ["shot", "hit", "kill", "scan", "scanned", "joined", "left"].find(d.get("type"))
	if kind < 0:
		return null
	var e: GameEvent = GameEvent.new([GameEvent.Kind.SHOT, GameEvent.Kind.HIT, GameEvent.Kind.KILL, GameEvent.Kind.SCAN,
		GameEvent.Kind.SCANNED, GameEvent.Kind.JOINED, GameEvent.Kind.LEFT][kind])
	e.only = int(_number(d, "only"))
	e.by = int(_number(d, "by"))
	e.target = int(_number(d, "target"))
	e.scoped = _flag(d, "scoped")
	e.bullets = int(_number(d, "bullets"))
	e.head = _flag(d, "head")
	e.amount = int(_number(d, "amount"))
	e.by_name = _text(d, "byName")
	e.target_name = _text(d, "targetName")
	e.name = _text(d, "name")
	e.wait = _number(d, "wait")
	e.from = _point(d.get("from"))
	e.to = _point(d.get("to"))
	if (e.kind in [GameEvent.Kind.SHOT, GameEvent.Kind.HIT] and e.from.is_empty()) or (e.kind == GameEvent.Kind.SHOT and e.to.is_empty()):
		return null
	e.accepted = d.get("marks") is Array
	if e.accepted:
		for found: Variant in d.marks:
			if not found is Dictionary:
				return null
			var mark: GameEvent.Mark = GameEvent.Mark.new()
			mark.id = int(_number(found, "id"))
			mark.life = int(_number(found, "life"))
			mark.x = _number(found, "x")
			mark.y = _number(found, "y")
			mark.z = _number(found, "z")
			mark.crouch = _number(found, "crouch")
			e.marks.append(mark)
	return e


static func _number(d: Dictionary, key: String) -> float:
	var v: Variant = d.get(key)
	return float(v) if _is_number(v) else 0.0


static func _flag(d: Dictionary, key: String) -> bool:
	return d.get(key) is bool and d[key]


static func _text(d: Dictionary, key: String) -> String:
	return d[key] if d.get(key) is String else ""


## 3つの数でなければ空。
static func _point(v: Variant) -> PackedFloat64Array:
	if not v is Array or (v as Array).size() != 3 or not (v as Array).all(_is_number):
		return PackedFloat64Array()
	return PackedFloat64Array(v)

class_name Wire
extends RefCounted
## 部屋の人どうしが送り合う知らせの形。
## 欄の名前を知っているのはこのファイルだけ。

## 部屋に入るときに比べる版。違う版の人は入るときに断る。作り方と、変えるときに書く所は wire_version.gd にある
static var VERSION: String = WireVersion.make()
## 欄に入るべきもの。ID は1以上、COUNT は0以上の整数、POINT は3つの数。数はどれも有限
enum Is { ID, COUNT, NUMBER, FLAG, TEXT, POINT }

## 部屋の親から届く、1人分の状態に必ずある欄
const PLAYER_FIELDS: Dictionary[String, Is] = {
	"id": Is.ID, "name": Is.TEXT, "bot": Is.FLAG, "color": Is.COUNT, "x": Is.NUMBER, "y": Is.NUMBER, "z": Is.NUMBER,
	"yaw": Is.NUMBER, "pitch": Is.NUMBER, "crouch": Is.NUMBER, "sliding": Is.FLAG, "hp": Is.COUNT, "alive": Is.FLAG,
	"kills": Is.COUNT, "deaths": Is.COUNT, "totalKills": Is.COUNT, "totalDeaths": Is.COUNT, "life": Is.ID, "guard": Is.NUMBER, "respawnIn": Is.NUMBER,
}
## 試合のようすに必ずある、ラウンドの欄
const ROUND_FIELDS: Dictionary[String, Is] = {"number": Is.ID, "resting": Is.FLAG, "left": Is.NUMBER}
## 出来事の種類ごとに必ずある欄。scan の marks は、まだ使えなかったときに null になる(欄そのものは必ずある)ので別に見る
const EVENT_FIELDS: Dictionary[String, Dictionary] = {
	"shot": {"by": Is.ID, "from": Is.POINT, "to": Is.POINT, "scoped": Is.FLAG, "bullets": Is.COUNT},
	"hit": {"by": Is.ID, "target": Is.ID, "head": Is.FLAG, "amount": Is.COUNT, "from": Is.POINT},
	"kill": {"by": Is.ID, "target": Is.ID, "byName": Is.TEXT, "targetName": Is.TEXT},
	"scan": {"only": Is.ID, "wait": Is.NUMBER},
	"scanned": {"only": Is.ID},
	"joined": {"name": Is.TEXT},
	"left": {"name": Is.TEXT},
	"absorb": {"by": Is.ID, "corpse": Is.ID, "healed": Is.COUNT, "from": Is.POINT},
	"skill": {"only": Is.ID, "wait": Is.NUMBER, "skill": Is.TEXT, "accepted": Is.FLAG, "ask": Is.COUNT},
}
## 1つの知らせに載せる、連射で増えた分の着弾点の上限。人・ボット・分身の全員が同時に撃っても、知らせの大きさの上限を超えないようにする。
## 既定の数値では届かない。デバッグで人数や弾を大きく増やして超えた分は、弾の線だけを省く(命中と体力は変わらない)
const MORE_LIMIT: int = 300
const MARK_FIELDS: Dictionary[String, Is] = {"id": Is.ID, "life": Is.ID, "x": Is.NUMBER, "y": Is.NUMBER, "z": Is.NUMBER, "crouch": Is.NUMBER}
## その場に残った体の1つに必ずある欄
const CORPSE_FIELDS: Dictionary[String, Is] = {"id": Is.ID, "x": Is.NUMBER, "y": Is.NUMBER, "z": Is.NUMBER, "yaw": Is.NUMBER, "color": Is.COUNT, "left": Is.NUMBER}
## 桁落ちせずに表せる整数の上限
const LARGEST_WHOLE: float = 9007199254740991.0
## 詰めた知らせを開いた大きさの上限。相手がおかしなものを送ってきても、これ以上は開かない
const UNPACKED_MAX: int = 1 << 20
## 参加者が知らせてよい高さの上限(m)。デバッグで跳ぶ力や重力を変えた部屋では、もっと高く上がれる
const HIGHEST: float = 20.0
const HIGHEST_TUNED: float = 1000.0
const BYE: Dictionary = {"type": "bye"}
const FULL: Dictionary = {"type": "full"}
const WRONG_VERSION: Dictionary = {"type": "version"}


## 参加者から届いた知らせ。type ごとに使う欄だけが入る。
class GuestMessage extends RefCounted:
	var type: String
	var version: String = ""
	var name: String = ""
	var skin: int = Skins.PLAIN
	var pose: Pose = null
	var life: int = 0
	var view_time: float = 0.0
	var scoped: bool = false
	var shotgun: bool = false
	var skill: Skill.Kind = Skill.Kind.SCAN
	## 入れ替わる分身の番号
	var target: int = 0
	## スキルの頼みの番号。答えに同じ番号を付けて返す
	var ask: int = 0
	## 投票で選んだマップの番号
	var map: int = 0


# ---- 参加者から部屋の親へ ----

static func hello(name: String, skin: int = Skins.PLAIN) -> Dictionary:
	var made: Dictionary = {"type": "hello", "version": VERSION, "name": PlayerName.clean(name)}
	if skin != Skins.PLAIN: # いつもの姿でないときだけに付ける欄
		made.skin = skin
	return made


## type は state か scan か skill。
static func with_pose(type: String, pose: Pose) -> Dictionary:
	var made: Dictionary = {"type": type, "x": pose.x, "y": pose.y, "z": pose.z, "yaw": pose.yaw, "pitch": pose.pitch,
		"crouch": pose.crouch, "sliding": pose.sliding, "stepOffset": pose.step_offset, "life": pose.life}
	if not pose.on_ground: # 空中にいるときだけに付ける欄
		made.airborne = true
	if pose.scoping: # スコープを覗いているときだけに付ける欄
		made.scoping = true
	if not pose.hook.is_empty(): # グラップルのワイヤーを撃ち込んでいる間だけに付ける欄
		made.hook = Array(pose.hook)
	if pose.warp != 0: # 入れ替えで飛んだことがあるときだけに付ける欄
		made.warp = pose.warp
	return made


## サーチのほかのスキルを使う。サーチは前からある "scan" で送る。
static func skill(pose: Pose, kind: Skill.Kind, target: int = 0, ask: int = 0) -> Dictionary:
	var made: Dictionary = with_pose("skill", pose).merged({"skill": Skill.KEYS[kind], "ask": ask})
	if kind == Skill.Kind.SWAP:
		made.target = target
	return made


static func fire(pose: Pose, view_time: float, scoped: bool, shotgun: bool = false) -> Dictionary:
	var made: Dictionary = with_pose("fire", pose).merged({"viewTime": view_time, "scoped": scoped})
	if shotgun: # ショットガンのときだけに付ける欄
		made.shotgun = true
	return made


## type は reload か unguard か respawn か refill。
static func with_life(type: String, life: int) -> Dictionary:
	return {"type": type, "life": life}


static func vote(map: int) -> Dictionary:
	return {"type": "vote", "map": map}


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
			parsed.skin = int(m.skin) if _is_skin(m.get("skin")) else Skins.PLAIN # おかしな値でも、いつもの姿で入れる
			return parsed
		"state", "scan", "fire", "skill":
			parsed.pose = _parse_pose(m)
			if parsed.pose == null:
				return null
			if parsed.type == "skill":
				if not Skill.is_key(m.get("skill")) or not _is(m.get("ask"), Is.COUNT):
					return null
				parsed.skill = Skill.from_key(m.skill)
				parsed.ask = int(m.ask)
				if parsed.skill == Skill.Kind.SWAP:
					if not _is(m.get("target"), Is.ID):
						return null
					parsed.target = int(m.target)
			if parsed.type == "fire":
				if not _within(m.get("viewTime"), 0.0, 1e9) or not m.get("scoped") is bool or not m.get("shotgun", false) is bool or (m.scoped and m.get("shotgun", false)):
					return null
				parsed.view_time = m.viewTime
				parsed.scoped = m.scoped
				parsed.shotgun = m.get("shotgun", false)
			return parsed
		"reload", "unguard", "respawn", "refill":
			if not _whole(m.get("life")):
				return null
			parsed.life = int(m.life)
			return parsed
		"vote":
			if not _is_map(m.get("map")):
				return null
			parsed.map = int(m.map)
			return parsed
	return null


static func _parse_pose(m: Dictionary) -> Pose:
	var step_offset: Variant = m.get("stepOffset")
	if step_offset == null:
		step_offset = 0.0
	if not _within(m.get("x"), -Arena.HALF, Arena.HALF) or not _within(m.get("y"), 0.0, HIGHEST_TUNED if Tuning.is_changed() else HIGHEST) or not _within(m.get("z"), -Arena.HALF, Arena.HALF) \
			or not _within(m.get("yaw"), -1e6, 1e6) or not _within(m.get("pitch"), -1.6, 1.6) or not _whole(m.get("life")) \
			or not _within(m.get("crouch"), 0.0, 1.0) or not m.get("sliding") is bool or not _within(step_offset, -0.6, 0.6) \
			or not m.get("airborne", false) is bool or not m.get("scoping", false) is bool:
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
	pose.on_ground = not m.get("airborne", false)
	pose.scoping = m.get("scoping", false)
	pose.life = int(m.life)
	if m.has("hook"):
		if not _is_hook(m.hook, pose):
			return null
		pose.hook = PackedFloat64Array(m.hook)
	if m.has("warp"):
		if not _is(m.warp, Is.COUNT):
			return null
		pose.warp = int(m.warp)
	return pose


## ワイヤーの先は、体から届く所だけ。ワイヤーは伸ばせるが、届く距離(Grapple.REACH)より長くはならない。
static func _is_hook(v: Variant, pose: Pose) -> bool:
	if not _is(v, Is.POINT):
		return false
	var far: float = (v[0] - pose.x) ** 2 + (v[1] - pose.y) ** 2 + (v[2] - pose.z) ** 2
	return far <= (Grapple.REACH + Rules.HEIGHT) ** 2 # 届く距離は目から測り、pose は足元


static func _is_number(v: Variant) -> bool:
	return v is float or v is int


static func _within(v: Variant, low: float, high: float) -> bool:
	return _is_number(v) and is_finite(v) and v >= low and v <= high


static func _whole(v: Variant) -> bool:
	return _is_number(v) and is_finite(v) and v == floorf(v)


# ---- 部屋の親から参加者へ ----

## tuned は、デバッグの画面で既定から変えた決まりの数値。
static func welcome(id: int, snapshot: Snapshot, tuned: Dictionary = {}, room_rules: RoomRules = null) -> Dictionary:
	var made: Dictionary = {"type": "welcome", "id": id, "snapshot": from_snapshot(snapshot), "canRespawn": true}
	if not tuned.is_empty(): # 既定から変えたときだけに付ける欄
		made.rules = tuned
	if room_rules != null and not room_rules.to_dict().is_empty(): # 既定と違うルールの部屋だけに付ける欄
		made.room = room_rules.to_dict()
	return made


## 部屋のルールが変わった知らせ。既定と違うものだけを入れる。
static func room(room_rules: RoomRules) -> Dictionary:
	return {"type": "roomRules", "room": room_rules.to_dict()}


## 入室の返事・roomRules の知らせ・一覧の知らせに入っている、部屋のルール。欄がなければ既定のルール。
static func to_room(m: Dictionary) -> RoomRules:
	return RoomRules.from_dict(m.get("room"))


## 試合の途中で、決まりの数値が変わった知らせ。
static func rules(tuned: Dictionary) -> Dictionary:
	return {"type": "rules", "rules": tuned}


## 入室の返事か rules の知らせに入っている、既定から変えた数値。なければ空。読めない項目は除き、範囲の外は端に寄せる。
static func to_rules(m: Dictionary) -> Dictionary:
	return Tuning.read(m.rules).values if m.get("rules") is Dictionary else {}


## 入室の返事をくれた親が、待たずに復活する知らせ(respawn)を受け取れるか。返事にこの欄がなければ、受け取れないと見なす。
static func can_respawn(m: Dictionary) -> bool:
	return _flag(m, "canRespawn")


static func state_of_match(snapshot: Snapshot, events: Array[GameEvent]) -> Dictionary:
	return {"type": "snapshot", "snapshot": from_snapshot(snapshot), "events": _from_events(events)}


static func _from_events(events: Array[GameEvent]) -> Array:
	var left: int = MORE_LIMIT
	var made: Array = []
	for event: GameEvent in events:
		var row: Dictionary = from_event(event)
		if row.has("more"):
			row.more = (row.more as Array).slice(0, left * 3)
			left -= roundi((row.more as Array).size() / 3.0)
			if (row.more as Array).is_empty():
				row.erase("more")
		made.append(row)
	return made


## 試合のようすと入室の返事を、小さく詰める。人数が増えても、1つの知らせの上限(PeerJS は約16KB で、超えると接続が切れる)と、親の回線に収めるため。
## 親は1回だけ詰めて、同じものを全員に送る。type と events は、godot/web/peer.js が混雑で捨ててよいかを見るので外に残す(撃破が載っていれば捨てない)。
static func pack(message: Dictionary) -> Dictionary:
	var packed: Dictionary = {"type": message.type}
	if message.has("events"):
		packed.events = message.events.filter(func(e: Dictionary) -> bool: return e.type == "kill").map(func(_e: Dictionary) -> Dictionary: return {"type": "kill"})
	packed.z = Marshalls.raw_to_base64(JSON.stringify(_short(message)).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))
	return packed


## 詰めた知らせを開く。詰めていないものはそのまま、開けないものは空で返す。
static func unpack(message: Dictionary) -> Dictionary:
	if not message.has("z"):
		return message
	if not message.z is String:
		return {}
	var bytes: PackedByteArray = Marshalls.base64_to_raw(message.z)
	if bytes.is_empty():
		return {}
	var json: JSON = JSON.new() # parse_string と違い、読めなくてもエラーを出さない
	if json.parse(bytes.decompress_dynamic(UNPACKED_MAX, FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8()) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


## 小数を4桁(0.1mm)までにした写し。時刻だけは、分身が出た時刻と比べるので丸めない。
static func _short(value: Variant) -> Variant:
	if value is float:
		return snappedf(value, 0.0001)
	if value is Array:
		return (value as Array).map(_short)
	if value is Dictionary:
		var made: Dictionary = {}
		for key: String in value:
			made[key] = value[key] if key == "time" else _short(value[key])
		return made
	return value


## 一覧を見ている人に知らせる、部屋のようす。この形を変えても、VERSION の印は変えなくてよい(部屋の中の通信には使わない)。
static func card(code: String, name: String, humans: int, map: int, clock: RoundClock, look: SkinLook = null, room_rules: RoomRules = null) -> Dictionary:
	var made: Dictionary = _with_looks({"type": "room", "version": VERSION, "code": code, "name": name, "humans": humans, "max": Rules.MAX_HUMANS,
		"map": map, "resting": clock.resting, "left": snappedf(clock.until_change(), 0.1)}, {"look": look})
	if room_rules != null and not room_rules.to_dict().is_empty(): # 既定と違うルールの部屋だけに付ける欄
		made.room = room_rules.to_dict()
	return made


## 相手の画面は信用しない。一覧に出せないものは null。
static func to_card(m: Dictionary) -> RoomCard:
	if m.get("type") != "room" or not m.get("code") is String or not m.get("name") is String or not m.get("version") is String \
			or not _is(m.get("humans"), Is.ID) or not _is(m.get("max"), Is.ID) or not _is(m.get("map"), Is.ID) or m.humans > m.max \
			or not m.get("resting") is bool or not _within(m.get("left"), 0.0, 86400.0):
		return null
	var made: RoomCard = RoomCard.new()
	made.code = Network.normalize_code(m.code)
	if made.code.is_empty():
		return null
	made.name = PlayerName.clean(m.name)
	made.same_version = m.version == VERSION
	if made.same_version and (not m.has("look") or _is_look(m.look)): # いつもの姿は欄が省かれて届く。違う版のスキンの番号は、ここの一覧と合わないことがある
		made.look = _to_look(m, "look")
	if made.same_version and (m.max != Rules.MAX_HUMANS or not Arena.has(int(m.map))): # 同じ版なら、上限とマップも同じはず
		return null
	if made.same_version: # 違う版のルールは、ここの選べるものと合わないことがある
		made.room = to_room(m)
	made.humans = int(m.humans)
	made.max_humans = int(m.max)
	made.map = int(m.map)
	made.resting = m.resting
	made.left = m.left
	return made


static func single_event(event: GameEvent) -> Dictionary:
	return {"type": "event", "event": from_event(event)}


static func from_snapshot(snapshot: Snapshot) -> Dictionary:
	var players: Array = []
	for p: Snapshot.PlayerView in snapshot.players:
		var row: Dictionary = {"id": p.id, "name": p.name, "bot": p.bot, "color": p.color, "x": p.x, "y": p.y, "z": p.z,
			"yaw": p.yaw, "pitch": p.pitch, "crouch": p.crouch, "sliding": p.sliding, "hp": p.hp, "alive": p.alive,
			"kills": p.kills, "deaths": p.deaths, "totalKills": p.total_kills, "totalDeaths": p.total_deaths, "life": p.life, "guard": p.guard, "respawnIn": p.respawn_in}
		if p.owner != 0: # 分身だけに付ける欄
			row.owner = p.owner
		if p.skin != Skins.PLAIN: # いつもの姿でないときだけに付ける欄
			row.skin = p.skin
		if p.tint != 0: # 色違いの人だけに付ける欄
			row.tint = p.tint
		if p.airborne: # 空中にいるときだけに付ける欄
			row.airborne = true
		if p.scoping: # スコープを覗いているときだけに付ける欄
			row.scoping = true
		if p.reload > 0.0: # リロードしているときだけに付ける欄
			row.reload = p.reload
		if not p.hook.is_empty(): # ここから4つは、スキルの効果が出ている人と、入れ替えで飛んだ人だけに付ける欄
			row.hook = Array(p.hook)
		if p.shield > 0.0:
			row.shield = p.shield
		if p.boost:
			row.boost = true
		if p.warp != 0:
			row.warp = p.warp
		if p.vote != 0: # 投票した人だけに付ける欄
			row.vote = p.vote
		if p.total_clone_kills != 0: # 敵の分身を倒した人だけに付ける欄
			row.cloneKills = p.clone_kills
			row.totalCloneKills = p.total_clone_kills
		if p.total_bounties != 0: # 懸賞金がかかった人を倒した人だけに付ける欄
			row.bounties = p.bounties
			row.totalBounties = p.total_bounties
		players.append(row)
	var clock: RoundClock = snapshot.clock
	var made: Dictionary = {"time": snapshot.time, "round": {"number": clock.number, "resting": clock.resting, "left": clock.left}, "players": players}
	if clock.voting: # 投票の間だけに付ける欄
		made.round.voting = true
	if clock.news_left > 0.0: # 投票で決まったマップを知らせる間だけに付ける欄
		made.round.newsLeft = clock.news_left
		made.round.wonVotes = snapshot.won_votes
		made.round.tiedMaps = snapshot.tied_maps
	if not snapshot.corpses.is_empty(): # 体が残っている間だけに付ける欄
		made.corpses = snapshot.corpses.map(_from_corpse)
	if snapshot.map != Arena.FIRST: # 最初のマップでないときだけに付ける欄
		made.map = snapshot.map
	return made


static func _from_corpse(c: Snapshot.CorpseView) -> Dictionary:
	var row: Dictionary = {"id": c.id, "x": c.x, "y": c.y, "z": c.z, "yaw": c.yaw, "color": c.color, "left": c.left}
	if c.skin != Skins.PLAIN:
		row.skin = c.skin
	if c.tint != 0:
		row.tint = c.tint
	if c.headless: # 頭のない体だけに付ける欄
		row.headless = true
	return row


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


static func _is_skin(v: Variant) -> bool:
	return _is(v, Is.ID) and v < Skins.KEYS.size()


static func _is_tint(v: Variant) -> bool:
	return _is(v, Is.COUNT) and v < Skins.TINTS


## [スキン, 色違い]。いつもの姿のもとの色なら空で、欄を付けない。
static func _from_look(look: SkinLook) -> Array:
	return [] if look == null or (look.skin == Skins.PLAIN and look.tint == 0) else [look.skin, look.tint]


static func _is_look(v: Variant) -> bool:
	return v is Array and (v as Array).size() == 2 and (_is_skin(v[0]) or _whole(v[0]) and v[0] == Skins.PLAIN) and _is_tint(v[1])


## 欄がなければ、いつもの姿のもとの色。
static func _to_look(d: Dictionary, key: String) -> SkinLook:
	return SkinLook.new(int(d[key][0]), int(d[key][1])) if d.has(key) else SkinLook.new()


static func _is_map(v: Variant) -> bool:
	return _is(v, Is.ID) and Arena.has(int(v))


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
	if not _has(value, {"time": Is.NUMBER}) or not _has(value.get("round"), ROUND_FIELDS) or not (value as Dictionary).get("players") is Array:
		return null
	var snapshot: Snapshot = Snapshot.new()
	snapshot.time = value.time
	snapshot.clock.number = int(value.round.number)
	snapshot.clock.resting = value.round.resting
	snapshot.clock.left = value.round.left
	snapshot.clock.voting = snapshot.clock.resting and _flag(value.round, "voting")
	snapshot.clock.news_left = _number(value.round, "newsLeft")
	if snapshot.clock.news_left > 0.0:
		if not _has(value.round, {"wonVotes": Is.COUNT, "tiedMaps": Is.ID}):
			return null
		snapshot.won_votes = int(value.round.wonVotes)
		snapshot.tied_maps = int(value.round.tiedMaps)
	if value.has("map"):
		if not _is_map(value.map):
			return null
		snapshot.map = int(value.map)
	for d: Variant in value.players:
		if not _has(d, PLAYER_FIELDS) or (d.has("owner") and not _is(d.owner, Is.ID)) or (d.has("skin") and not _is_skin(d.skin)) or not _is_tint(d.get("tint", 0)) or (d.has("vote") and not _is_map(d.vote)) \
				or ((d.has("cloneKills") or d.has("totalCloneKills")) and not _has(d, {"cloneKills": Is.COUNT, "totalCloneKills": Is.COUNT})) \
				or ((d.has("bounties") or d.has("totalBounties")) and not _has(d, {"bounties": Is.COUNT, "totalBounties": Is.COUNT})) \
				or not d.get("airborne", false) is bool or not d.get("scoping", false) is bool or not _within(d.get("reload", 0.0), 0.0, 1e3) or not _within(d.get("shield", 0.0), 0.0, 1e3) \
				or (d.has("hook") and not _is(d.hook, Is.POINT)) or (d.has("warp") and not _is(d.warp, Is.COUNT)):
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
		p.airborne = _flag(d, "airborne")
		p.scoping = _flag(d, "scoping")
		p.reload = _number(d, "reload")
		p.hp = int(d.hp)
		p.alive = d.alive
		p.kills = int(d.kills)
		p.deaths = int(d.deaths)
		p.total_kills = int(d.totalKills)
		p.total_deaths = int(d.totalDeaths)
		p.life = int(d.life)
		p.guard = d.guard
		p.respawn_in = d.respawnIn
		p.owner = int(_number(d, "owner"))
		p.skin = int(_number(d, "skin"))
		p.tint = int(_number(d, "tint"))
		p.vote = int(_number(d, "vote"))
		p.clone_kills = int(_number(d, "cloneKills"))
		p.total_clone_kills = int(_number(d, "totalCloneKills"))
		p.bounties = int(_number(d, "bounties"))
		p.total_bounties = int(_number(d, "totalBounties"))
		p.hook = _point(d.get("hook"))
		p.shield = _number(d, "shield")
		p.boost = _flag(d, "boost")
		p.warp = int(_number(d, "warp"))
		snapshot.players.append(p)
	if value.has("corpses"):
		if not value.corpses is Array:
			return null
		for d: Variant in value.corpses:
			if not _has(d, CORPSE_FIELDS) or (d.has("skin") and not _is_skin(d.skin)) or not _is_tint(d.get("tint", 0)) or (d.has("headless") and not _is(d.headless, Is.FLAG)):
				return null
			var c: Snapshot.CorpseView = Snapshot.CorpseView.new()
			c.id = int(d.id)
			c.x = d.x
			c.y = d.y
			c.z = d.z
			c.yaw = d.yaw
			c.color = int(d.color)
			c.skin = int(_number(d, "skin"))
			c.tint = int(_number(d, "tint"))
			c.headless = _flag(d, "headless")
			c.left = d.left
			snapshot.corpses.append(c)
	return snapshot


static func from_event(e: GameEvent) -> Dictionary:
	match e.kind:
		GameEvent.Kind.SHOT:
			var shot: Dictionary = {"type": "shot", "by": e.by, "from": Array(e.from), "to": Array(e.to), "scoped": e.scoped, "bullets": e.bullets}
			if e.shotgun: # ショットガンのときだけに付ける欄
				shot.shotgun = true
			if not e.more.is_empty(): # 弾が2発以上出たときだけに付ける欄。数が多いので、to からのずれを 1cm 単位の整数にし、x, y, z の順に並べて小さくする
				shot.more = []
				for at: PackedFloat64Array in e.more:
					for axis: int in 3:
						(shot.more as Array).append(roundi((at[axis] - e.to[axis]) * 100.0))
			return shot
		GameEvent.Kind.HIT:
			var hit: Dictionary = {"type": "hit", "by": e.by, "target": e.target, "head": e.head, "amount": e.amount, "from": Array(e.from)}
			if e.hits > 1: # 2発以上当たったときだけに付ける欄
				hit.hits = e.hits
			return hit
		GameEvent.Kind.KILL:
			var kill: Dictionary = {"type": "kill", "by": e.by, "target": e.target, "byName": e.by_name, "targetName": e.target_name}
			if e.target_clone: # 分身を倒したときだけに付ける欄
				kill.targetClone = true
			if e.gained > 0: # 点が入ったときだけに付ける欄
				kill.gained = e.gained
			if e.bounty: # 懸賞金のかかった1位を倒したときだけに付ける欄
				kill.bounty = true
			return _with_looks(kill, {"byLook": e.by_look, "targetLook": e.target_look})
		GameEvent.Kind.SCAN:
			var marks: Variant = null # まだ使えなかったときは null
			if e.accepted:
				marks = e.marks.map(func(m: GameEvent.Mark) -> Dictionary:
					return {"id": m.id, "life": m.life, "x": m.x, "y": m.y, "z": m.z, "crouch": m.crouch})
			return {"type": "scan", "only": e.only, "wait": e.wait, "marks": marks}
		GameEvent.Kind.SCANNED:
			return {"type": "scanned", "only": e.only}
		GameEvent.Kind.ABSORB:
			return {"type": "absorb", "by": e.by, "corpse": e.corpse, "healed": e.healed, "from": Array(e.from)}
		GameEvent.Kind.SKILL:
			var used: Dictionary = {"type": "skill", "only": e.only, "wait": e.wait, "skill": Skill.KEYS[e.skill], "accepted": e.accepted, "ask": e.ask}
			if not e.to.is_empty(): # 入れ替えで飛ぶ先
				used.to = Array(e.to)
				used.target = e.target
				used.warp = e.warp
			return used
		GameEvent.Kind.JOINED:
			return _with_looks({"type": "joined", "name": e.name}, {"byLook": e.by_look})
		_:
			return _with_looks({"type": "left", "name": e.name}, {"byLook": e.by_look})


## 見た目の欄を足す。いつもの姿のもとの色でないときだけに付ける。
static func _with_looks(row: Dictionary, looks: Dictionary[String, SkinLook]) -> Dictionary:
	for key: String in looks:
		if not _from_look(looks[key]).is_empty():
			row[key] = _from_look(looks[key])
	return row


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
	e.shotgun = _flag(d, "shotgun")
	e.bullets = int(_number(d, "bullets"))
	e.head = _flag(d, "head")
	e.amount = int(_number(d, "amount"))
	e.by_name = _text(d, "byName")
	e.target_name = _text(d, "targetName")
	if e.kind in [GameEvent.Kind.KILL, GameEvent.Kind.JOINED, GameEvent.Kind.LEFT]:
		for key: String in ["byLook", "targetLook"]:
			if d.has(key) and not _is_look(d[key]):
				return null
		e.by_look = _to_look(d, "byLook")
		if e.kind == GameEvent.Kind.KILL:
			e.target_look = _to_look(d, "targetLook")
	e.target_clone = _flag(d, "targetClone")
	if d.has("gained"):
		if not _is(d.gained, Is.COUNT):
			return null
		e.gained = int(d.gained)
	e.bounty = _flag(d, "bounty")
	e.healed = int(_number(d, "healed"))
	e.corpse = int(_number(d, "corpse"))
	e.name = _text(d, "name")
	e.wait = _number(d, "wait")
	e.from = _point(d.get("from"))
	e.to = _point(d.get("to"))
	if d.has("more"):
		if not d.more is Array or (d.more as Array).size() > MORE_LIMIT * 3 or (d.more as Array).size() % 3 != 0 or not (d.more as Array).all(_is.bind(Is.NUMBER)):
			return null
		for i: int in range(0, (d.more as Array).size(), 3):
			e.more.append(PackedFloat64Array([e.to[0] + d.more[i] / 100.0, e.to[1] + d.more[i + 1] / 100.0, e.to[2] + d.more[i + 2] / 100.0]))
	if e.kind == GameEvent.Kind.SKILL:
		if not Skill.is_key(d.skill):
			return null
		e.skill = Skill.from_key(d.skill)
		e.accepted = d.accepted
		e.ask = int(d.ask)
		if e.skill == Skill.Kind.SWAP and e.accepted:
			if not _has(d, {"to": Is.POINT, "target": Is.ID, "warp": Is.COUNT}):
				return null
			e.warp = int(d.warp)
		return e
	if d.has("hits"):
		if not _is(d.hits, Is.ID):
			return null
		e.hits = int(d.hits)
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

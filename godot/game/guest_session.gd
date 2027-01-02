class_name GuestSession
extends Session
## 招待されて入った人の試合。操作を部屋の親に送り、届いた結果を画面に渡すだけで、判定はしない。

const HOST_TIMEOUT: float = 8.0
const UNSTABLE_AFTER: float = 2.0
const WELCOME_TIMEOUT: float = 10.0

var _network: Network
var _name: String
var _skin: int = Skins.PLAIN
## 部屋の親とのつながり。0 なら、まだつながっていない
var _link: int = 0
## 部屋の親から最後に試合のようすが届いてからの秒。ほかの知らせだけでは戻さないので、同期が止まれば気づける
var _silent: float = 0.0
var _over: bool = false
var _status: String = ""


func _init(name: String, p_code: String, network: Network) -> void:
	is_host = false
	can_respawn = false # 部屋の親ができると答えるまで
	code = p_code
	_name = name
	_network = network
	_network.failed.connect(_fail)
	_network.joined.connect(_on_joined)
	_network.received.connect(_on_received)
	_network.closed.connect(_on_closed)


func open() -> void:
	_network.join(code)


func wait(dt: float) -> void:
	_network.poll()
	if _link != 0 and my_id == 0:
		_silent += dt
		if _silent > WELCOME_TIMEOUT:
			_fail("部屋から応答がありません。もう一度やり直してください。")


func tick(dt: float) -> void:
	_silent += dt
	_network.poll()
	if _silent > HOST_TIMEOUT:
		_end("部屋を作った人からの応答がなくなりました。")
	elif not _over:
		_show_status("通信が不安定です…" if _silent > UNSTABLE_AFTER else "")


func wear(skin: int) -> void:
	_skin = skin


func send_pose(pose: Pose) -> void:
	_network.send(_link, Wire.with_pose("state", pose))


func fire(pose: Pose, view_time: float, scoped: bool, shotgun: bool = false) -> void:
	_network.send(_link, Wire.fire(pose, view_time, scoped, shotgun))


func reload(life: int) -> void:
	_network.send(_link, Wire.with_life("reload", life))


func refill(life: int) -> void:
	_network.send(_link, Wire.with_life("refill", life))


func unguard(life: int) -> void:
	_network.send(_link, Wire.with_life("unguard", life))


func respawn(life: int) -> void:
	_network.send(_link, Wire.with_life("respawn", life))


func scan(pose: Pose) -> void:
	_network.send(_link, Wire.with_pose("scan", pose))


func use_skill(pose: Pose, kind: Skill.Kind, target: int = 0, ask: int = 0) -> void:
	_network.send(_link, Wire.skill(pose, kind, target, ask))


func vote(number: int) -> void:
	_network.send(_link, Wire.vote(number))


func leave() -> void:
	_over = true
	_network.leave()


func _on_joined(link: int) -> void:
	_link = link
	_network.send(link, Wire.hello(_name, _skin))


func _on_closed(_closed_link: int) -> void:
	if my_id == 0:
		_fail("部屋に入る前に接続が切れました。")
	else:
		_end("部屋を作った人との接続が切れました。")


func _on_received(_from: int, raw: Dictionary) -> void:
	if _over:
		return
	var m: Dictionary = Wire.unpack(raw)
	if my_id == 0:
		_on_answer(m)
		return
	match m.get("type"):
		"snapshot":
			var snapshot: Snapshot = _read_with(my_id, m.get("snapshot"))
			if snapshot == null or not m.get("events") is Array: # 出来事がなくても、空の並びは必ず届く
				return
			_silent = 0.0
			snapshot_ready.emit(snapshot)
			for event: Variant in m.events:
				_happen(event)
		"event":
			_happen(m.get("event"))
		"rules":
			_take_rules(m)
		"roomRules":
			_use_room(Wire.to_room(m))
		"bye":
			_end("部屋を作った人が退出しました。")


## 入れるかどうかの返事。
func _on_answer(m: Dictionary) -> void:
	match m.get("type"):
		"full":
			_fail("この部屋は満員です(最大%d人)。" % Rules.MAX_HUMANS)
		"version":
			_fail("ゲームの版が違います。ページを再読み込みしてください。")
		"welcome":
			var id: int = Wire.to_id(m.get("id"))
			var snapshot: Snapshot = _read_with(id, m.get("snapshot"))
			if snapshot == null: # 壊れた返事では入らない。正しい返事が来なければ、待つ時間が切れて理由が出る
				return
			my_id = id
			can_respawn = Wire.can_respawn(m)
			_silent = 0.0
			_use_room(Wire.to_room(m))
			_take_rules(m) # 体と武器を用意する前に、部屋の決まりに合わせる
			entered.emit()
			snapshot_ready.emit(snapshot)


## 部屋の親が決めた数値に合わせる。
func _take_rules(m: Dictionary) -> void:
	Tuning.apply(Wire.to_rules(m))
	rules_changed.emit()


## 試合のようすを読む。形が壊れているものと、本人(id)がいないものは null。
func _read_with(id: int, raw: Variant) -> Snapshot:
	var snapshot: Snapshot = Wire.to_snapshot(raw)
	return snapshot if snapshot != null and id != 0 and snapshot.find(id) != null else null


func _happen(raw: Variant) -> void:
	var event: GameEvent = Wire.to_event(raw)
	if event != null:
		event_happened.emit(event)


func _show_status(text: String) -> void:
	if text != _status:
		_status = text
		status_changed.emit(text)


func _fail(message: String) -> void:
	if not _over:
		leave()
		failed.emit(message)


func _end(reason: String) -> void:
	if not _over:
		leave()
		ended.emit(reason)

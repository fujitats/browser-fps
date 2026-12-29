class_name GuestSession
extends Session
## 招待されて入った人の試合。操作を部屋の親に送り、届いた結果を画面に渡すだけで、判定はしない。JS 版 js/session.js の createGuestSession と同じ。

const HOST_TIMEOUT: float = 8.0
const UNSTABLE_AFTER: float = 2.0
const WELCOME_TIMEOUT: float = 10.0

var _network: Network
var _name: String
## 部屋の親とのつながり。0 なら、まだつながっていない
var _link: int = 0
## 部屋の親から最後に知らせが届いてからの秒
var _silent: float = 0.0
var _over: bool = false
var _status: String = ""


func _init(name: String, p_code: String, network: Network) -> void:
	is_host = false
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


func send_pose(pose: Pose) -> void:
	_network.send(_link, Wire.with_pose("state", pose))


func fire(pose: Pose, view_time: float, scoped: bool) -> void:
	_network.send(_link, Wire.fire(pose, view_time, scoped))


func reload(life: int) -> void:
	_network.send(_link, Wire.with_life("reload", life))


func unguard(life: int) -> void:
	_network.send(_link, Wire.with_life("unguard", life))


func scan(pose: Pose) -> void:
	_network.send(_link, Wire.with_pose("scan", pose))


func leave() -> void:
	_over = true
	_network.leave()


func _on_joined(link: int) -> void:
	_link = link
	_network.send(link, Wire.hello(_name))


func _on_closed(_closed_link: int) -> void:
	if my_id == 0:
		_fail("部屋に入る前に接続が切れました。")
	else:
		_end("部屋を作った人との接続が切れました。")


func _on_received(_from: int, m: Dictionary) -> void:
	if _over:
		return
	if my_id == 0:
		_on_answer(m)
		return
	_silent = 0.0
	match m.get("type"):
		"snapshot":
			_show(m.get("snapshot"))
			if m.get("events") is Array:
				for event: Variant in m.events:
					_happen(event)
		"event":
			_happen(m.get("event"))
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
			my_id = int(m.id) if m.get("id") is float or m.get("id") is int else 0
			if my_id == 0:
				return
			_silent = 0.0
			entered.emit()
			_show(m.get("snapshot"))


func _show(raw: Variant) -> void:
	var snapshot: Snapshot = Wire.to_snapshot(raw)
	if snapshot != null:
		snapshot_ready.emit(snapshot)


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

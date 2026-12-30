class_name Play
extends RefCounted
## 自分の画面から見た1試合。操作を体と武器に伝え、判定する側から届いた結果を受け取る。表示と音は知らない。

signal event_happened(event: GameEvent)
signal shot(scoped: bool)
signal reload_started
## 体と武器を1回進めた後。体の動きの変わり目を読む音のために知らせる
signal moved(dt: float)
signal hurt

const POSE_INTERVAL: float = 1.0 / 30.0
const PITCH_LIMIT: float = 1.5

var session: Session
var controls: Controls = Controls.new()
var buffer: SnapshotBuffer = SnapshotBuffer.new()
var body: PlayerBody = PlayerBody.new()
var weapon: Weapon = Weapon.new()
var yaw: float = 0.0
var pitch: float = 0.0
var life: int = 0
var hp: int = Rules.MAX_HP
var alive: bool = false
## 復活後の無敵か。決めるのは判定する側で、ここは届いた状態の写し
var guarded: bool = false
## サーチの待ち時間、表示の残り、見つけた位置
var scan_wait: float = 0.0
var scan_left: float = 0.0
var kill_log: KillLog = KillLog.new()
var _marks: Array[GameEvent.Mark] = []
## 復活したときに押されていた跳ぶキー。離すまで数えない
var _jump_spent: bool = false
var _since_pose: float = 0.0
var _now: float = 0.0


## now は画面の時計(秒)。
func _init(p_session: Session, now: float = 0.0) -> void:
	session = p_session
	_now = now
	session.snapshot_ready.connect(_on_snapshot)
	session.event_happened.connect(_on_event)


## now は画面の時計(秒)。
func tick(dt: float, now: float) -> void:
	_now = now
	weapon.update(dt)
	scan_wait = maxf(0.0, scan_wait - dt)
	scan_left = maxf(0.0, scan_left - dt)
	kill_log.update(dt)
	_jump_spent = _jump_spent and controls.jump
	if alive:
		body.step(_move_input(), dt)
		if controls.firing:
			_shoot()
	moved.emit(dt)
	_since_pose += dt
	if _since_pose >= POSE_INTERVAL:
		_since_pose = 0.0
		session.send_pose(_pose())
	session.tick(dt)


func look(turn: float, tilt: float) -> void:
	yaw += turn
	pitch = clampf(pitch + tilt, -PITCH_LIMIT, PITCH_LIMIT)


func reload() -> void:
	if alive and weapon.start_reload():
		session.reload(life)
		reload_started.emit()


## 左右どちらかのボタンを押したとき。復活後の無敵はここで終わる。
func click() -> void:
	if guarded:
		session.unguard(life)


## 倒されているときに Space を押したとき。
func respawn() -> void:
	if not alive and life > 0 and session.can_respawn:
		session.respawn(life)


## 使えるかどうかは判定する側が決める。表示も待ち時間も、その答えが届いてから始める。
func scan() -> void:
	if alive and scan_wait <= 0.0:
		session.scan(_pose())


## 表示中の位置。倒れた相手や、復活して別の場所にいる相手の分は消す。
func shown_marks() -> Array[GameEvent.Mark]:
	var shown: Array[GameEvent.Mark] = []
	if scan_left <= 0.0 or buffer.latest() == null:
		return shown
	for m: GameEvent.Mark in _marks:
		var p: Snapshot.PlayerView = buffer.latest().find(m.id)
		if p != null and p.alive and p.life == m.life:
			shown.append(m)
	return shown


## サーチの結果を1行で。いちばん近い相手の、今の視線から見た向きと距離を伝える。
## 人数は書かない。分身も数えると得点の表の人数と合わず、除くと影の数と合わないので、どちらでも分身がいると分かる
func scan_summary(marks: Array[GameEvent.Mark]) -> String:
	if marks.is_empty():
		return "いま見つかる相手はいません"
	var best: GameEvent.Mark = null
	var best_far: float = INF
	for m: GameEvent.Mark in marks:
		var far: float = sqrt((m.x - body.x) ** 2 + (m.y - body.y) ** 2 + (m.z - body.z) ** 2)
		if far < best_far:
			best = m
			best_far = far
	var quarter: int = floori((yaw - atan2(-(best.x - body.x), -(best.z - body.z))) / (PI / 2.0) + 0.5)
	var side: String = ["前", "右", "後ろ", "左"][posmod(quarter, 4)]
	return "いちばん近い相手は%s %dm" % [side, roundi(best_far)]


func _move_input() -> MoveInput:
	var input: MoveInput = MoveInput.new()
	input.forward = float(controls.forward) - float(controls.back)
	input.side = float(controls.right) - float(controls.left)
	input.yaw = yaw
	input.pitch = pitch
	input.jump = controls.jump and not _jump_spent
	input.sprint = controls.sprint and not controls.firing and not controls.scoping # 撃っている間と覗いている間は歩きに戻る
	input.crouch = controls.crouch
	return input


func _pose() -> Pose:
	return Pose.of(body, yaw, pitch, life)


func _shoot() -> void:
	if weapon.ammo == 0:
		reload()
		return
	var scoped: bool = controls.scoping
	if weapon.try_fire(0.0, scoped) == 0:
		return
	session.fire(_pose(), buffer.view_time(_now), scoped)
	shot.emit(scoped)
	if scoped: # 必ず空になるので、続けてリロードする
		controls.firing = false
		reload()


func _on_snapshot(snapshot: Snapshot) -> void:
	buffer.push(snapshot, _now)
	var me: Snapshot.PlayerView = snapshot.find(session.my_id)
	if me == null:
		return
	if me.life != life: # 出現・復活: 判定する側が決めた位置に移る
		body = PlayerBody.at(me.x, me.y, me.z)
		yaw = me.yaw
		pitch = 0.0
		life = me.life
		weapon.refill()
		scan_left = 0.0
		# 倒される前から押していたボタンでは撃たず、覗かない。押し直したクリックで無敵が終わる
		controls.firing = false
		controls.scoping = false
		_jump_spent = controls.jump # 復活に使った Space で跳ばない
	elif me.hp < hp:
		hurt.emit()
	hp = me.hp
	alive = me.alive
	guarded = me.guard > 0.0


func _on_event(event: GameEvent) -> void:
	if event.kind == GameEvent.Kind.SCAN:
		scan_wait = event.wait
		if not event.accepted:
			return
		_marks = event.marks
		scan_left = Rules.SCAN_SHOW_TIME
	elif event.kind == GameEvent.Kind.KILL:
		kill_log.add(event.by_name, event.target_name)
	elif event.kind == GameEvent.Kind.JOINED:
		kill_log.add_text("%s が参加しました" % event.name)
	elif event.kind == GameEvent.Kind.LEFT:
		kill_log.add_text("%s との接続が切れました(退出)" % event.name)
	event_happened.emit(event)

class_name Play
extends RefCounted
## 自分の画面から見た1試合。操作を体と武器に伝え、判定する側から届いた結果を受け取る。表示と音は知らない。

signal event_happened(event: GameEvent)
signal shot(scoped: bool)
signal shotgun_fired
signal reload_started
## 体と武器を1回進めた後。体の動きの変わり目を読む音のために知らせる
signal moved(dt: float)
## 撃たれて体力が減った。体力の上限を変えて減っただけのときは出ない
signal hurt
## マップが決まったか、変わった。当たり判定のマップ(Arena)は、もう切り替わっている
signal map_changed(number: int)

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
## ラウンドの合間か。体は止まり、投票のほかは何もできない
var resting: bool = false
## 合間のうち、次のマップの投票を受け付けている間か
var voting: bool = false
## サーチの待ち時間、表示の残り、見つけた位置
var scan_wait: float = 0.0
var scan_left: float = 0.0
## いまのマップの番号。試合のようすが届くまでは 0
var map: int = 0
var kill_log: KillLog = KillLog.new()
## 倒されずに続けて倒した数
var streak: KillStreak = KillStreak.new()
var _marks: Array[GameEvent.Mark] = []
## 復活したときに押されていた跳ぶキー。離すまで数えない
var _jump_spent: bool = false
## ショットガンの合図を覚えておく残り秒。直前の射撃との間隔が足りなければ、撃てるようになった時点で撃つ
var _shotgun_left: float = 0.0
var _since_pose: float = 0.0
var _now: float = 0.0


## now は画面の時計(秒)。
func _init(p_session: Session, now: float = 0.0) -> void:
	session = p_session
	_now = now
	session.snapshot_ready.connect(_on_snapshot)
	session.event_happened.connect(_on_event)
	session.rules_changed.connect(_fit_rules)


## now は画面の時計(秒)。
func tick(dt: float, now: float) -> void:
	_now = now
	weapon.update(dt)
	scan_wait = maxf(0.0, scan_wait - dt)
	scan_left = maxf(0.0, scan_left - dt)
	kill_log.update(dt)
	_jump_spent = _jump_spent and controls.jump
	controls.update(dt)
	if resting: # 押したままのボタンで、次のラウンドの初めに撃たない
		_drop_triggers()
	elif alive:
		body.step(_move_input(), dt)
		if _shotgun_left > 0.0:
			_shoot_shotgun()
			_shotgun_left -= dt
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
	if _can_act() and weapon.start_reload():
		session.reload(life)
		reload_started.emit()


## 右ボタンを離したとき。短く押しただけなら、ショットガンを撃つ。
func release_aim() -> void:
	if controls.release_aim() and _can_act():
		_shotgun_left = Rules.FIRE_INTERVAL
		_shoot_shotgun()


## 一時停止などで、入力を捨てるとき。撃てるのを待っていたショットガンもやめる。
func release_all() -> void:
	controls.release_all()
	_shotgun_left = 0.0


## 左右どちらかのボタンを押したとき。復活後の無敵はここで終わる。
func click() -> void:
	if guarded and not resting:
		session.unguard(life)


## 倒されているときに Space を押したとき。
func respawn() -> void:
	if not alive and life > 0 and not resting and session.can_respawn:
		session.respawn(life)


## 使えるかどうかは判定する側が決める。表示も待ち時間も、その答えが届いてから始める。
func scan() -> void:
	if _can_act() and scan_wait <= 0.0:
		session.scan(_pose())


func vote(number: int) -> void:
	if voting and Arena.has(number):
		session.vote(number)


func _can_act() -> bool:
	return alive and not resting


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


func _move_input() -> MoveInput:
	var input: MoveInput = MoveInput.new()
	input.forward = float(controls.forward) - float(controls.back)
	input.side = float(controls.right) - float(controls.left)
	input.yaw = yaw
	input.pitch = pitch
	input.jump = controls.jump and not _jump_spent
	input.sprint = controls.sprint and not controls.firing and not controls.scoping and not controls.aiming # 撃っている間と、右ボタンを押している間は歩きに戻る
	input.crouch = controls.crouch
	return input


func _pose() -> Pose:
	var pose: Pose = Pose.of(body, yaw, pitch, life)
	pose.scoping = controls.scoping
	return pose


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


func _shoot_shotgun() -> void:
	if weapon.reloading: # 待つのは連射の間隔だけ。リロードが終わった直後に、込めたばかりの弾を使い切らない
		_shotgun_left = 0.0
		return
	if weapon.ammo == 0:
		_shotgun_left = 0.0
		reload()
		return
	if weapon.try_fire(0.0, true) == 0:
		return
	_shotgun_left = 0.0
	session.fire(_pose(), buffer.view_time(_now), false, true)
	shotgun_fired.emit()
	reload() # スコープの一発と同じく、必ず空になる


## 押していたボタンを忘れる。撃つのも覗くのも、押し直してから。
func _drop_triggers() -> void:
	controls.firing = false
	controls.drop_aim()
	_shotgun_left = 0.0


func _on_snapshot(snapshot: Snapshot) -> void:
	if snapshot.map != map:
		map = snapshot.map
		Arena.use(map)
		buffer.forget()
		map_changed.emit(map)
	buffer.push(snapshot, _now)
	resting = snapshot.clock.resting
	voting = snapshot.clock.voting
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
		_drop_triggers()
		_jump_spent = controls.jump # 復活に使った Space で跳ばない
	hp = me.hp
	alive = me.alive
	guarded = me.guard > 0.0


## 決まりの数値が変わった。体と武器の途中の状態を合わせる。
func _fit_rules() -> void:
	body.fit_rules()
	weapon.fit_rules()
	scan_wait = minf(scan_wait, Rules.SCAN_INTERVAL)
	scan_left = minf(scan_left, Rules.SCAN_SHOW_TIME)


func _on_event(event: GameEvent) -> void:
	if event.kind == GameEvent.Kind.SCAN:
		scan_wait = event.wait
		if not event.accepted:
			return
		_marks = event.marks
		scan_left = Rules.SCAN_SHOW_TIME
	elif event.kind == GameEvent.Kind.HIT:
		if event.target == session.my_id and event.amount > 0:
			hurt.emit()
	elif event.kind == GameEvent.Kind.KILL:
		kill_log.add(event.by_name, event.target_name)
		streak.hear(event, session.my_id)
		if event.by == session.my_id: # サーチの分は、判定する側から別に届く
			body.reset_waits()
	elif event.kind == GameEvent.Kind.ABSORB:
		if event.by == session.my_id:
			weapon.fill()
			session.refill(life)
	elif event.kind == GameEvent.Kind.JOINED:
		kill_log.add_text("%s が参加しました" % event.name)
	elif event.kind == GameEvent.Kind.LEFT:
		kill_log.add_text("%s との接続が切れました(退出)" % event.name)
	event_happened.emit(event)

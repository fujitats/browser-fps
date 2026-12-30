class_name SoloSession
extends Session
## 1人遊びの試合への参加。試合の正本をこの画面で動かす。

const SNAPSHOT_INTERVAL: float = 1.0 / 30.0
## 1回の更新で、次のマップのボットの道を作るのに使う秒
const PREPARE_BUDGET: float = 0.002

var _world: GameWorld
var _since_snapshot: float = SNAPSHOT_INTERVAL


func _init(name: String, bots: int = Rules.SOLO_BOTS, random: RandomSource = null, first_map: int = Arena.FIRST) -> void:
	Arena.use(first_map)
	Nav.prepare() # ボットのいない部屋でも、最初の分身が出るときに画面が止まらないよう、道を先に作っておく
	_world = GameWorld.new(random)
	my_id = _world.add(PlayerName.clean(name)).id
	for i: int in bots:
		_world.add("ボット%d" % (i + 1), true)


func tick(dt: float) -> void:
	var number: int = _world.clock.number
	_world.update(dt)
	if _world.clock.number != number:
		_on_round_started()
	Nav.prepare_ahead(Arena.after(_world.map), PREPARE_BUDGET)
	_since_snapshot += dt
	_deliver(false)


## たまった出来事と試合のようすを配る。now なら、配る間隔を待たない。
func _deliver(now: bool) -> void:
	var events: Array[GameEvent] = _world.take_events()
	var public_events: Array[GameEvent] = []
	for e: GameEvent in events:
		if e.only == 0:
			public_events.append(e)
		else:
			_tell(e)
	# 1人だけへの知らせがあったときも、すぐに配る。復活や撃破で待ち時間が消えた知らせだけが、復活や撃破より先に画面に出ないようにする
	if not now and _since_snapshot < SNAPSHOT_INTERVAL and events.is_empty():
		return
	_since_snapshot = 0.0
	_publish(_world.snapshot(), public_events)


## 次のラウンドが始まったとき。マップの切り替えを呼ぶのは、ここだけ。
func _on_round_started() -> void:
	next_map()


## 1人だけに届ける知らせ。
func _tell(event: GameEvent) -> void:
	if event.only == my_id:
		event_happened.emit(event)


func _publish(snapshot: Snapshot, events: Array[GameEvent]) -> void:
	snapshot_ready.emit(snapshot)
	for e: GameEvent in events:
		event_happened.emit(e)


func send_pose(pose: Pose) -> void:
	_world.move(my_id, pose)


func fire(pose: Pose, view_time: float, scoped: bool) -> void:
	_world.shoot_from(my_id, pose, view_time, scoped)


func reload(life: int) -> void:
	_world.reload(my_id, life)


func unguard(life: int) -> void:
	_world.drop_guard(my_id, life)


func respawn(life: int) -> void:
	_world.respawn(my_id, life)


func set_bot_level(level: BotStrength.Level) -> void:
	_world.bot_level = level


func set_round_seconds(seconds: float) -> void:
	_world.clock.set_length(seconds)


## 次のマップの道は試合中に少しずつ作ってあるので、ふつうは止まらない。始めてすぐに呼ぶか、次でないマップを選ぶと、作り終えるまで数秒止まる。
func change_map(number: int) -> void:
	if _world.change_map(number):
		Nav.prepare()
		_deliver(true) # 前のマップでの操作が続かないよう、すぐに全員へ知らせる


func next_map() -> void:
	change_map(Arena.after(_world.map))


func scan(pose: Pose) -> void:
	_world.scan_from(my_id, pose)

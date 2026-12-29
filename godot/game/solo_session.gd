class_name SoloSession
extends RefCounted
## 1人遊びの試合への参加。オンライン対戦を足すときは、同じ関数と知らせを持つものを別に作って差し替える。

signal snapshot_ready(snapshot: Snapshot)
signal event_happened(event: GameEvent)

const SNAPSHOT_INTERVAL: float = 1.0 / 30.0

var my_id: int
var _world: GameWorld
var _since_snapshot: float = SNAPSHOT_INTERVAL


func _init(name: String, bots: int = Rules.SOLO_BOTS, random: RandomSource = null) -> void:
	_world = GameWorld.new(random)
	my_id = _world.add(PlayerName.clean(name)).id
	for i: int in bots:
		_world.add("ボット%d" % (i + 1), true)


func tick(dt: float) -> void:
	_world.update(dt)
	_since_snapshot += dt
	var public_events: Array[GameEvent] = []
	for e: GameEvent in _world.take_events():
		if e.only == 0:
			public_events.append(e)
		elif e.only == my_id:
			event_happened.emit(e)
	if _since_snapshot < SNAPSHOT_INTERVAL and public_events.is_empty():
		return
	_since_snapshot = 0.0
	snapshot_ready.emit(_world.snapshot())
	for e: GameEvent in public_events:
		event_happened.emit(e)


func send_pose(pose: Pose) -> void:
	_world.move(my_id, pose)


func fire(pose: Pose, view_time: float, scoped: bool) -> void:
	_world.shoot_from(my_id, pose, view_time, scoped)


func reload(life: int) -> void:
	_world.reload(my_id, life)


## 左右どちらかのクリックをしたので、復活後の無敵を終える。
func unguard(life: int) -> void:
	_world.drop_guard(my_id, life)


func scan(pose: Pose) -> void:
	_world.scan_from(my_id, pose)

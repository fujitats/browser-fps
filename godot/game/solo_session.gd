class_name SoloSession
extends Session
## 1人遊びの試合への参加。試合の正本をこの画面で動かす。

const SNAPSHOT_INTERVAL: float = 1.0 / 30.0

var _world: GameWorld
var _since_snapshot: float = SNAPSHOT_INTERVAL
## 決まりのボットの数。変わったときだけ、試合のボットを増減する
var _ruled_bots: int = 0


func _init(name: String, bots: int = Rules.SOLO_BOTS, random: RandomSource = null, first_map: int = Arena.FIRST) -> void:
	Arena.use(first_map)
	Nav.prepare_all() # 試合中に、分身が出たりマップが替わったりしても止まらないよう、先に読んでおく
	_world = GameWorld.new(random)
	my_id = _world.add(PlayerName.clean(name)).id
	_world.set_bot_count(bots)
	_ruled_bots = _bots_in_rules()


func tick(dt: float) -> void:
	var number: int = _world.clock.number
	_world.update(dt)
	_since_snapshot += dt
	_deliver(_world.clock.number != number) # 次のラウンドが始まったら、前のマップでの操作が続かないよう、すぐに全員へ知らせる


## たまった出来事と試合のようすを配る。now なら、配る間隔を待たない。
func _deliver(now: bool) -> void:
	var events: Array[GameEvent] = _world.take_events()
	var public_events: Array[GameEvent] = []
	for e: GameEvent in events:
		if e.only == 0:
			public_events.append(e)
		else:
			_tell(e)
	# 1人だけへの知らせがあったときも、すぐに配る。復活や吸収で待ち時間が消えた知らせだけが、復活や吸収より先に画面に出ないようにする
	if not now and _since_snapshot < SNAPSHOT_INTERVAL and events.is_empty():
		return
	_since_snapshot = 0.0
	_publish(_world.snapshot(), public_events)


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


func fire(pose: Pose, view_time: float, scoped: bool, shotgun: bool = false) -> void:
	_world.shoot_from(my_id, pose, view_time, scoped, shotgun)


func reload(life: int) -> void:
	_world.reload(my_id, life)


func refill(life: int) -> void:
	_world.refill(my_id, life)


func unguard(life: int) -> void:
	_world.drop_guard(my_id, life)


func respawn(life: int) -> void:
	_world.respawn(my_id, life)


func wear(skin: int) -> void:
	_world.wear(my_id, skin)


func set_bot_level(level: BotStrength.Level) -> void:
	_world.bot_level = level


func change_rules(values: Dictionary) -> void:
	Tuning.apply(values)
	_world.fit_rules()
	if _ruled_bots != _bots_in_rules():
		_ruled_bots = _bots_in_rules()
		_world.set_bot_count(_ruled_bots)
	rules_changed.emit()


func _bots_in_rules() -> int:
	return Rules.SOLO_BOTS


func set_room(next: RoomRules) -> void:
	_use_room(next)


func _fit_room() -> void:
	var left: float = _world.clock.left
	_world.fit_rules()
	_world.clock.keep_at_least(minf(left, RoundClock.SHORTENED_SECONDS))


func set_round_seconds(seconds: float) -> void:
	_world.clock.set_length(seconds)


func change_map(number: int) -> void:
	if _world.change_map(number):
		_deliver(true) # 前のマップでの操作が続かないよう、すぐに全員へ知らせる


func vote(number: int) -> void:
	_world.vote(my_id, number)


func next_map() -> void:
	change_map(Arena.after(_world.map))


func scan(pose: Pose) -> void:
	_world.scan_from(my_id, pose)


func use_skill(pose: Pose, kind: Skill.Kind, target: int = 0, ask: int = 0) -> void:
	_world.use_skill(my_id, pose, kind, target, ask)

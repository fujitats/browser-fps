class_name GoldenMatch
extends RefCounted
## 正解の記録のうち、試合を動かすもの。使うのは GoldenRecorder だけ。
## ボットのスキルと特別な動きは止める。使うと判断が増えて、狙い・道・撃ち方の食い違いを見つけにくくなる。それらは test_bot_skills.gd で確かめる。

const DT: float = 1.0 / 60.0
const HUMAN: String = "自分"


static func _world(seed: int) -> GameWorld:
	var world: GameWorld = GameWorld.new(SeededRandom.new(seed))
	world.bots_use_skills = false
	return world


## 向かい合って、10m先の胴か頭を狙う姿勢。
static func _facing(x: float, life: int, head: bool = false) -> Pose:
	var body: Body = Body.new()
	body.x = x
	body.z = -18.0
	return Pose.of(body, -PI / 2.0 if x < 0.0 else PI / 2.0, 0.0 if head else atan2(-0.7, 10.0), life)


static func _updates(world: GameWorld, count: int) -> void:
	for i: int in count:
		world.update(DT)


## 部屋の親が配るものの、実際の試合での形。出来事は種類ごとに1つずつ。
static func host_messages() -> Dictionary:
	var world: GameWorld = _world(31)
	var a: Fighter = world.add("親")
	var b: Fighter = world.add("参加者")
	world.add("ボット1", true)
	_updates(world, 3)
	world.move(b.id, _facing(5.0, b.life))
	_updates(world, 1)
	for i: int in 2: # 2回目は、まだ使えないという返事になる
		world.scan_from(a.id, _facing(-5.0, a.life))
	world.shoot_from(a.id, _facing(-5.0, a.life, true), world.time, true) # 倒した知らせも出るよう、頭を狙う
	var events: Array[GameEvent] = world.take_events()
	for kind: GameEvent.Kind in [GameEvent.Kind.JOINED, GameEvent.Kind.LEFT]:
		var e: GameEvent = GameEvent.new(kind)
		e.name = b.name
		events.append(e)
	var seen: Dictionary[String, Dictionary] = {}
	for e: GameEvent in events:
		var sent: Dictionary = Wire.from_event(e)
		seen["%s %s" % [sent.type, sent.has("marks") and sent.marks == null]] = sent
	return {"snapshot": Wire.from_snapshot(world.snapshot()), "events": seen.values()}


# ---- 復活後の無敵 ----

## a が b を倒し、復活した b と決まった手順でやり取りする。1手ごとに [手, 引数, 2人の無敵の残り, b の体力, b が生きているか]。
static func guard() -> Array:
	var revive: Array = [["place", 0], ["hit", 1], ["wait", 182], ["place", 0]] # 倒されて、復活したところまで
	return [
		revive + [["hit", 0], ["others", 0], ["wait", 285], ["hit", 0], ["wait", 20], ["hit", 0]], # 5秒の直前は当たらず、過ぎると当たる
		revive + [["click", 1], ["hit", 0], ["wait", 15], ["click", 0], ["hit", 0]],
		revive + [["shoot", 1], ["hit", 0], ["wait", 15], ["shoot", 0], ["hit", 0]],
		revive + [["hit", 0], ["empty", 0], ["wait", 15], ["shoot", 0], ["hit", 0]], # 弾がなくて撃てなくても終わる
	].map(func(script: Array) -> Array:
		var world: GameWorld = _world(21)
		var a: Fighter = world.add("a")
		var b: Fighter = world.add("b")
		return script.map(func(step: Array) -> Array:
			_guard_action(world, a, b, step[0], step[1])
			return step + [world.guard_left(a), world.guard_left(b), b.hp, int(b.alive)]))


## click と shoot の value が 1 なら、倒される前の命の知らせ。hit の value が 1 なら、スコープで頭を狙って一発で倒す。
static func _guard_action(world: GameWorld, a: Fighter, b: Fighter, action: String, value: int) -> void:
	match action:
		"wait":
			for i: int in value:
				_step_two(world)
		"place": # 向かい合わせに置く
			world.move(a.id, _facing(-5.0, a.life))
			world.move(b.id, _facing(5.0, b.life))
			_step_two(world)
		"hit":
			world.shoot_from(a.id, _facing(-5.0, a.life, value == 1), world.time, value == 1)
			if value == 1: # 弾を使い切るので装填する
				world.reload(a.id, a.life)
		"click":
			world.drop_guard(b.id, b.life - value)
		"shoot":
			world.shoot_from(b.id, _facing(5.0, b.life - value), world.time, false)
		"empty":
			b.weapon.ammo = 0
		"others": # 無敵を終わらせない操作
			b.weapon.ammo = 1
			world.move(b.id, _facing(5.0, b.life))
			world.reload(b.id, b.life)
			world.scan_from(b.id, _facing(5.0, b.life))
		_:
			push_error("知らない手です: " + action)


## 2人だけのやり取りにするため、分身は消す。
static func _step_two(world: GameWorld) -> void:
	world.update(DT)
	for p: Fighter in world.players.values():
		if p.owner != 0:
			world.players.erase(p.id)


## 時刻は足し算でずれるので、倒す時を1更新ずつずらす。
## [倒すまでの更新回数, 倒された直後の復活までの残り, 復活した直後の無敵の残り, 復活から299回更新して撃たれた後の体力, 300回目の後の体力]
static func guard_edges() -> Array:
	return range(241).map(func(frames: int) -> Array:
		var world: GameWorld = _world(22)
		var a: Fighter = world.add("a")
		var b: Fighter = world.add("b")
		_updates(world, frames)
		world._damage(a, b, false, Rules.MAX_HP)
		var row: Array = [frames, world.snapshot().players[1].respawn_in]
		while not b.alive:
			world.update(DT)
		row.append(world.guard_left(b))
		_updates(world, 299)
		world._damage(a, b, false, 25)
		row.append(b.hp)
		_updates(world, 1)
		world._damage(a, b, false, 25)
		row.append(b.hp)
		return row)


# ---- 試合まるごと ----

## 見通しが壁の角をちょうど通ると、見えるかどうかが小数の丸めで決まり、動かす環境で答えが変わることがある。そのときは種を変える。
static func matches() -> Array:
	return [_match(2, 3, 60), _match(56, 3, 60), _match(3, 5, 40),
		_match(4, 3, 40, [-13, 3.3, -3]), _match(43, 3, 60, [-9, 6.6, 4.3]), _match(6, 3, 40, [-11.2, 8.4, 0])] # 2階、屋上、屋上の箱の上(いちばん高い所。ボットは登れない)


## 人は種で決まる操作をし、ボットは同じ乱数の列で考える。perch なら、人はこの [x, y, z] に立ったままで、ボットが追ってくる。
static func _match(seed: int, bots: int, seconds: int, perch: Array = []) -> Dictionary:
	var world: GameWorld = _world(seed)
	var script: SeededRandom = SeededRandom.new(seed + 1000)
	var me: Fighter = world.add(HUMAN)
	for i: int in bots:
		world.add("ボット%d" % (i + 1), true)
	var steps: Array = []
	var events: Array = []
	var samples: Array = []
	var clone_scored: bool = false
	var body: PlayerBody = null
	var life: int = 0
	var input: MoveInput = MoveInput.new()
	var shoot: int = 0 # 0: 撃たない、1: 近くの敵を撃つ、2: スコープで撃つ、3: サーチ
	var left: int = 0
	var recorder: SoundRecorder = SoundRecorder.new()
	var ears: Soundscape = Soundscape.new(recorder)
	var play: Play = Play.new(SoloSession.new("", 0)) # 音のきっかけに、自分の体と様子を渡すための入れ物
	for i: int in seconds * 60:
		recorder.frame = i
		left -= 1
		if left < 0:
			left = 10 + floori(script.next() * 40.0)
			var step: Array = [i, left + 1, 1 if script.next() < 0.7 else -1, floori(script.next() * 3.0) - 1, script.next() * 6.28 - 3.14, script.next() * 0.6 - 0.3,
				script.next() < 0.3, script.next() < 0.5, script.next() < 0.2, floori(script.next() * 4.0)]
			steps.append(step)
			input.forward = step[2] if perch.is_empty() else 0
			input.side = step[3] if perch.is_empty() else 0
			input.yaw = step[4]
			input.pitch = step[5]
			input.jump = step[6] and perch.is_empty()
			input.sprint = step[7]
			input.crouch = step[8]
			shoot = step[9]
		if me.life != life:
			life = me.life
			body = PlayerBody.at(me.x, me.y, me.z) if perch.is_empty() else PlayerBody.at(perch[0], perch[1], perch[2])
		if me.alive:
			body.step(input, DT)
			world.move(me.id, Pose.of(body, input.yaw, input.pitch, life))
			if shoot == 3:
				if left == 5:
					world.scan_from(me.id, Pose.of(body, input.yaw, input.pitch, life))
			elif shoot > 0 and left % 6 == 0:
				_shoot_nearest(world, me, body, shoot == 2)
			if me.weapon.ammo == 0:
				world.reload(me.id, life)
		play.body = body
		play.life = life
		play.alive = me.alive
		play.hp = me.hp
		play.controls.scoping = shoot == 2
		play.skill_wait = maxf(0.0, play.skill_wait - DT)
		ears.own(play, DT)
		world.update(DT)
		for e: GameEvent in world.take_events():
			if e.only == 0 or e.only == me.id:
				ears.event(e, me.id)
			if e.kind == GameEvent.Kind.SCAN and e.only == me.id:
				play.skill_wait = e.wait
			clone_scored = clone_scored or (e.kind == GameEvent.Kind.KILL and not e.target_clone and e.by_name == Clone.NAME % HUMAN)
			events.append([i, (GameEvent.Kind.find_key(e.kind) as String).to_lower()] + _numbers(e))
		ears.settle()
		ears.others(world.snapshot().players, me.id, i / 60.0)
		_nudge(ears._my_steps)
		for other: Soundscape.Other in ears._others.values():
			_nudge(other.steps)
		if i % 30 == 29:
			samples.append(world.players.values().map(func(p: Fighter) -> Array:
				return [p.x, p.y, p.z, p.yaw, p.pitch, p.hp, p.kills, p.deaths, p.weapon.ammo, world.guard_left(p)]))
	var sounds: Array = recorder.heard.map(func(row: Array) -> Array: return row.slice(0, 2) + row.slice(2).map(GoldenRecorder.num))
	recorder.free()
	return {"seed": seed, "bots": bots, "perch": null if perch.is_empty() else perch, "steps": steps, "events": events, "samples": samples, "sounds": sounds,
		"frames": seconds * 60, "cloneScored": clone_scored}


## 歩幅がちょうど1コマの進みの倍数だと、最後の桁の違いで足音が1コマずれるので、ためた半歩を少しだけ増やす。
static func _nudge(steps: Soundscape.Steps) -> void:
	if steps._walked == 1.05:
		steps._walked += 0.013


static func _shoot_nearest(world: GameWorld, me: Fighter, body: PlayerBody, scoped: bool) -> void:
	var foe: Fighter = null
	var best: float = INF
	for p: Fighter in world.players.values():
		var far: float = sqrt((p.x - body.x) ** 2 + (p.z - body.z) ** 2)
		if p != me and p.alive and far < best:
			foe = p
			best = far
	var yaw: float = 0.0
	var pitch: float = 0.0
	if foe != null:
		yaw = atan2(-(foe.x - body.x), -(foe.z - body.z))
		pitch = atan2(foe.y + 1.0 - body.eye_height(), best)
	world.shoot_from(me.id, Pose.of(body, yaw, pitch, me.life), world.time - 0.1, scoped)


static func _numbers(e: GameEvent) -> Array:
	match e.kind:
		GameEvent.Kind.SHOT:
			var shot: Array = [e.by, e.bullets, int(e.scoped)] + Array(e.to)
			for at: PackedFloat64Array in e.more:
				shot.append_array(Array(at))
			return shot
		GameEvent.Kind.HIT:
			return [e.by, e.target, int(e.head), e.amount] + Array(e.from) + ([e.hits] if e.hits > 1 else [])
		GameEvent.Kind.KILL:
			return [e.by, e.target]
		GameEvent.Kind.SCAN:
			var row: Array = [e.only, e.wait, e.marks.size() if e.accepted else -1]
			for m: GameEvent.Mark in e.marks:
				row.append_array([m.id, m.life, m.x, m.y, m.z, m.crouch])
			return row
	return [e.only]

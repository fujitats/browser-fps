class_name BotBrain
extends RefCounted
## ボットの考え方。世界の中の自分の体を動かし、撃てるときは世界に射撃を頼む。基本の判断の上に、
## スキルや特別な動き(まとめ撃ち・ブリンク・スライディング・サーチ・シールド)を足す。
## 強さで変わる数値は BotStrength が、動き方の決まりは BotMoves が持つ。

## 動く相手への道を引き直す間隔
const REPLAN_SECONDS: float = 0.5
## 角で一瞬隠れただけの相手を、まだ狙っている扱いにする時間
const KEEP_SECONDS: float = 0.4
## 相手が見える距離(m)
static var SIGHT_RANGE: float = 35.0
## これより多くの体がいるときは、狙っていない相手を探すのを LOOK_EVERY 回に1回にする。人数の2乗で重くなるのを抑える。
## 見つけるのが遅れるのは長くて 0.05 秒で、撃ち始めるまでの間(BotStrength.reaction)より短い
const CROWD: int = 32
const LOOK_EVERY: int = 4

## まとめ撃ちを使う、残りの弾の下限と、相手までの遠さの上限(m)
const FULL_SHOT_AMMO: int = 8
const FULL_SHOT_RANGE: float = 25.0
## 構え終わったときにこれより近ければ、まとめ撃ちは頭への一発ではなく、体へのショットガンにする(m)
const SHOTGUN_RANGE: float = 6.0
## まとめ撃ちの前に、頭を狙って構える秒
const FULL_SHOT_AIM: float = 0.35
## これより近ければ、間合いを詰めない
const CLOSE_RANGE: float = 7.0
## これより遠ければ、撃ちながら近づく
const FAR_RANGE: float = 14.0
## 体力が上限のこの割合以下か、リロード中なら、逃げる向きに動く。分身は上限が低いので、割合で見る
const HURT_SHARE: float = 0.5
## 体力がこれ以下なら、相手が見えない間に、CORPSE_RANGE m までの体を吸収しに行く。胴に1発当たった後(75)から行き、戻る分(Corpse.HEAL)は上限で余らない
const HUNGRY: float = 0.75
const CORPSE_RANGE: float = 20.0
## 滑る・ブリンクする先に、これだけ空きが要る(m)
const CLEAR_RUN: float = 5.0
## 撃ち合いで滑るときに、相手への向きからそらす角度(ラジアン)
const SLIDE_ASIDE: float = 0.6

## 動かしている体。think の間だけ持つ(互いに持ち合うと、試合を終えてもメモリに残る)
var _bot: Fighter = null

var _seen: float = 0.0
## 途切れずに見えている時間
var _sight: float = 0.0
var _hidden: float = 0.0
var _hold_left: float = 0.0
var _approach_left: float = 0.0
var _strafe: float = 1.0
var _strafe_left: float = 0.0
var _hop: bool = false
## 狙っている相手。0 ならいない
var _target_id: int = 0
var _last_x: float = 0.0
var _last_y: float = 0.0
var _last_z: float = 0.0
## 直前に何かに止められたか
var _blocked: bool = false
## 直前に、道からの横のずれを合わせようとしたか
var _aligning: bool = false
var _path: Array[Nav.PathPoint] = []
var _plan_age: float = 0.0
var _stuck: float = 0.0
## 相手の高さまで行けないときの、最も近づける所
var _dead_end: Nav.PathPoint = null
## その行き止まりに着いて、横に動きながら撃っている間
var _cornered: bool = false
var _moves: BotMoves = BotMoves.new()
## まとめ撃ちの構えの残り秒。0 なら構えていない
var _aim_left: float = 0.0
## 滑ったりブリンクしたりして、道から離れたかもしれない
var _strayed: bool = false

# この更新での動き
var _vx: float = 0.0
var _vz: float = 0.0
var _jump: bool = false

# _look が見つけた相手と、狙う高さ
var _found: Fighter = null
var _found_dist: float = 0.0
var _found_aim_y: float = 0.0
## 混んでいるときに、次に全員を見るまでの回数
var _look_left: int = 0
## 吸収しに向かっている体の番号。0 ならない
var _corpse_id: int = 0
## 一度向かった体。たどり着けなければ、もう向かわない
var _tried_corpses: Dictionary[int, bool] = {}
## 前に視線を遮った箱。相手の番号と狙う高さごと
var _walls: Dictionary[int, MapBox] = {}


func _init() -> void:
	Nav.prepare()


func reset_waits() -> void:
	_moves.reset_waits()


func fit_rules() -> void:
	_moves.fit_rules()


func think(world: GameWorld, bot: Fighter, dt: float) -> void:
	_bot = bot
	_vx = 0.0
	_vz = 0.0
	_jump = false
	_plan_age += dt
	_hold_left -= dt
	_approach_left -= dt
	# 低い通路に出た分身は、抜けたところで立つ。滑っている間の姿勢は BotMoves に任せる
	if _bot.crouch > 0.0 and not _moves.busy and BodyPhysics.fits(_bot.x, _bot.y, _bot.z, 0.0):
		_bot.crouch = 0.0
	_look(world)
	if _strayed and not _moves.busy and _bot.on_ground:
		_strayed = false
		_rejoin()
	if _found != null:
		_fight(world, dt)
	elif _target_id != 0 and _hidden < KEEP_SECONDS:
		_aim_left = 0.0
		_wait_for_target(world.random, dt)
	else:
		_aim_left = 0.0
		_search(world, dt)
	_bot.scoping = _aim_left > 0.0
	_blocked = _moves.step(_bot, _vx, _vz, _jump, dt)
	_bot = null
	_found = null


## 見える相手のうち、いちばん近い人を探す。体の数が多いと、試合の計算の大半をここが占める。
func _look(world: GameWorld) -> void:
	var eye: PackedFloat64Array = PackedFloat64Array([_bot.x, _bot.eye_height(), _bot.z])
	var side: int = _bot.side()
	# 狙っていた相手がまだ見えれば、それより遠い人は調べなくても答えは変わらない。胴と頭の遠さの差(0.5m まで)だけ余裕を持つ
	_found = null
	_found_dist = SIGHT_RANGE
	var last: Fighter = world.players.get(_target_id)
	if last != null and last.alive and last.side() != side:
		_look_at(last, eye)
	var limit: float = minf(SIGHT_RANGE, _found_dist + 0.5)
	_look_left -= 1
	if world.players.size() > CROWD:
		if _look_left > 0:
			return
		_look_left = LOOK_EVERY if _look_left == 0 else 1 + _bot.id % LOOK_EVERY # 初めは、みんなが同じ回に見ないようにずらす
	_found = null
	_found_dist = SIGHT_RANGE
	for p: Fighter in world.players.values():
		if not p.alive or (p.owner if p.owner != 0 else p.id) == side:
			continue
		var dx: float = p.x - eye[0]
		var dz: float = p.z - eye[2]
		var near: float = minf(limit, _found_dist)
		if dx * dx + dz * dz < near * near:
			_look_at(p, eye)


## p が見えて、今まで見つけた人より近ければ、見つけた人にする。
func _look_at(p: Fighter, eye: PackedFloat64Array) -> void:
	# 胴が見えれば胴を、隠れていて頭だけ見えていれば頭を狙う。低い姿勢ならその高さを狙う
	var neck: float = Body.neck_of(p.crouch)
	var dx: float = p.x - eye[0]
	var dz: float = p.z - eye[2]
	for i: int in 2:
		var aim: float = neck - 0.3 if i == 0 else neck + 0.2
		var dy: float = p.y + aim - eye[1]
		var dist: float = sqrt(dx * dx + dy * dy + dz * dz)
		if dist >= _found_dist:
			return
		if dist > 0.0 and _is_blocked(p.id * 2 + i, eye, PackedFloat64Array([dx / dist, dy / dist, dz / dist]), dist):
			continue
		_found = p
		_found_dist = dist
		_found_aim_y = p.y + aim
		return


## 壁に遮られているか。続けて同じ箱に遮られることが多いので、前に遮った箱から調べる。
func _is_blocked(key: int, eye: PackedFloat64Array, dir: PackedFloat64Array, dist: float) -> bool:
	var wall: MapBox = _walls.get(key)
	if wall != null and BodyPhysics.ray_box(eye, dir, wall.x0, wall.y0, wall.z0, wall.x1, wall.y1, wall.z1) < dist:
		return true
	wall = BodyPhysics.blocker(eye, dir, dist)
	if wall != null:
		_walls[key] = wall
	return wall != null


func _fight(world: GameWorld, dt: float) -> void:
	if _corpse_id != 0: # 撃ち合いの後で、また向かえるようにする
		_tried_corpses.erase(_corpse_id)
		_corpse_id = 0
	var random: RandomSource = world.random
	var p: Fighter = _found
	if _target_id != p.id:
		_target_id = p.id
		_seen = 0.0
		_aim_left = 0.0
	_seen += dt
	_sight += dt
	_hidden = 0.0
	_last_x = p.x
	_last_y = p.y
	_last_z = p.z
	_bot.yaw = atan2(-(p.x - _bot.x), -(p.z - _bot.z))
	_bot.pitch = atan2(_found_aim_y - _bot.eye_height(), _distance(p.x, p.z))
	_strafe_left -= dt
	if _strafe_left <= 0.0:
		_strafe = -1.0 if random.next() < 0.5 else 1.0
		_strafe_left = 0.4 + random.next()
		_hop = random.next() < 0.25
	# 高さが違う相手へは、撃ちながら階段や木箱を使って同じ高さへ向かう。上り始めたら途中でやめない
	# 狭い隙間からしか見えない相手へも、道を通って近づく
	var travel: bool = _approach_left > 0.0 or absf(p.y - _bot.y) > (0.8 if _path.is_empty() else 0.3)
	if not travel:
		_path.clear()
	elif _plan_age > REPLAN_SECONDS:
		_plan(_last_x, _last_y, _last_z)
	# 行き止まりのそばまで来たら、横へ動いて撃つ。境目で行き来して止まらないよう、大きく離れるまで戻らない
	_cornered = _dead_end != null and _distance(_dead_end.x, _dead_end.z) < (6.0 if _cornered else 3.0)
	if _cornered:
		_path.clear()
	if not (travel and _follow(dt)): # 同じ高さか、これ以上近づく道がないとき
		var forward: float = 0.6 if _found_dist > FAR_RANGE and _hold_left <= 0.0 else 0.0
		if _cornered and _blocked: # 壁に当たったら折り返す
			_strafe = -_strafe
		_sidestep(forward)
		# ときどき跳んで狙いを外す。近づく途中で木箱などに止められたら跳び越える
		_jump = not _moves.busy and (_hop or (forward > 0.0 and _blocked)) # 滑る・ブリンクの途中では跳ばない
		if _bot.on_ground:
			_hop = false
	# 見つけてから反応するまで少し待ち、狙いをぶらして、間隔を空けて撃つ
	var strength: BotStrength = world.strength_of(_bot)
	if world.bots_use_skills:
		_use_fight_skills(world, strength, dt)
	if _aim_left <= 0.0 and not world.is_shielded(_bot) and _seen > strength.reaction and random.next() < dt * strength.fire_rate:
		var yaw: float = _bot.yaw + (random.next() - 0.5) * strength.aim_error * 2.0
		var pitch: float = _bot.pitch + (random.next() - 0.5) * strength.aim_error
		world.fire(_bot, yaw, pitch, world.time, false)
	if _bot.weapon.ammo == 0:
		_bot.weapon.start_reload()


## 撃ち合いの間に使うもの。構えている間と、ほかの動きをしている間は、次を始めない。
func _use_fight_skills(world: GameWorld, strength: BotStrength, dt: float) -> void:
	var random: RandomSource = world.random
	var weapon: Weapon = _bot.weapon
	if _aim_left > 0.0:
		_aim_left -= dt
		if _aim_left <= 0.0 and _head_in_sight():
			_full_shot(world, strength)
		return
	if world.is_shielded(_bot): # 撃つと盾が消えるので、消えるまでは撃たない
		return
	if weapon.reloading and world.time >= _bot.skill_ready_at and random.next() < dt * strength.shield_rate:
		world.use_skill(_bot.id, Pose.of(_bot, _bot.yaw, _bot.pitch, _bot.life), Skill.Kind.SHIELD)
		return
	if _moves.busy:
		return
	if _seen > strength.reaction and not weapon.reloading and weapon.ammo >= FULL_SHOT_AMMO and _found_dist < FULL_SHOT_RANGE \
			and random.next() < dt * strength.full_shot_rate and _head_in_sight():
		_aim_left = FULL_SHOT_AIM
		world.drop_guard(_bot.id, _bot.life) # 人が右クリックしたときと同じ
		return
	var weak: bool = _bot.hp <= _bot.max_hp() * HURT_SHARE or weapon.reloading
	if _bot.on_ground and _moves.can_blink and (weak or _found_dist > CLOSE_RANGE) and random.next() < dt * strength.blink_rate:
		if weak:
			_blink_away()
		else:
			_blink(1.0, 0.0)
	elif _bot.on_ground and _moves.can_slide and _found_dist > CLOSE_RANGE and random.next() < dt * strength.slide_rate:
		var yaw: float = _bot.yaw + _strafe * SLIDE_ASIDE
		if _clear(-sin(yaw), -cos(yaw)):
			_moves.slide(-sin(yaw), -cos(yaw))
			_strayed = true


## 残りの弾をまとめて、頭へ撃つ。すぐ近くなら、体の真ん中へショットガンを撃つ。ぶれと弾の数の決まりは、通常の射撃や人の一発と同じ。
func _full_shot(world: GameWorld, strength: BotStrength) -> void:
	var yaw: float = _bot.yaw + (world.random.next() - 0.5) * strength.aim_error * 2.0
	if _found_dist < SHOTGUN_RANGE:
		world.fire(_bot, yaw, _bot.pitch + (world.random.next() - 0.5) * strength.aim_error, world.time, false, true)
		return
	var pitch: float = atan2(_head_of(_found) - _bot.eye_height(), _distance(_found.x, _found.z)) + (world.random.next() - 0.5) * strength.aim_error
	world.fire(_bot, yaw, pitch, world.time, true)


static func _head_of(p: Fighter) -> float:
	return p.y + Body.neck_of(p.crouch) + 0.2


func _head_in_sight() -> bool:
	return _sees_through(_found.x - _bot.x, _head_of(_found) - _bot.eye_height(), _found.z - _bot.z, _bot.eye_height())


## 自分のいる所の高さ y から (dx, dy, dz) だけ先まで、遮るものがないか。
func _sees_through(dx: float, dy: float, dz: float, y: float) -> bool:
	var dist: float = sqrt(dx * dx + dy * dy + dz * dz)
	return dist > 0.0 and BodyPhysics.ray_map(PackedFloat64Array([_bot.x, y, _bot.z]), PackedFloat64Array([dx / dist, dy / dist, dz / dist]), dist) >= dist


## (x, z) の向きに、滑ったりブリンクしたりできる空きがあるか。x, z は長さ 1。
func _clear(x: float, z: float) -> bool:
	for height: float in [0.5, 1.5]:
		if not _sees_through(x * CLEAR_RUN, 0.0, z * CLEAR_RUN, _bot.y + height):
			return false
	return true


## 移動キー(forward, side)の向きへブリンクする。先が空いていなければ何もしない。
func _blink(forward: float, side: float) -> bool:
	var s: float = sin(_bot.yaw)
	var c: float = cos(_bot.yaw)
	if not _clear(-s * forward + c * side, -c * forward - s * side):
		return false
	_moves.blink(_bot.yaw, _bot.pitch, forward, side)
	_strayed = true
	return true


## 横か後ろの、空いているほうへ逃げる。
func _blink_away() -> void:
	if not _blink(0.0, _strafe) and not _blink(0.0, -_strafe):
		_blink(-1.0, 0.0)


## 角に隠れたら、横に動く向きを返して、見える所へ戻る。階段などを上る途中なら、そのまま進む。
func _wait_for_target(random: RandomSource, dt: float) -> void:
	if _hidden == 0.0:
		_strafe = -_strafe
		_strafe_left = 0.4 + random.next()
		_hold_left = 1.5 # 近づいたせいで隠れたのかもしれないので、しばらくは前に出ない
		if _sight < 0.3:
			_approach_left = 2.0
		_sight = 0.0
	_hidden += dt
	if not _follow(dt):
		_sidestep(0.0)


func _search(world: GameWorld, dt: float) -> void:
	var random: RandomSource = world.random
	_skip_passed()
	if world.bots_use_skills and _bot.owner == 0:
		_seek_corpse(world)
	if _target_id != 0: # 見失ったら、最後に見た所まで追う
		_target_id = 0
		_plan(_last_x, _last_y, _last_z)
	if _follow(dt):
		_turn_to(atan2(-_vx, -_vz), dt)
		_bot.pitch = 0.0
		if world.bots_use_skills:
			_use_travel_skills(world, world.strength_of(_bot), dt)
	else: # 着いても見つからなければ、巡回に戻る
		_corpse_id = 0
		var i: int = floori(random.next() * (Arena.waypoints.size() / 3.0)) * 3
		_plan(Arena.waypoints[i], Arena.waypoints[i + 1], Arena.waypoints[i + 2])
	if _bot.weapon.ammo < 4:
		_bot.weapon.start_reload()


## 体力が減っていれば、近くに残っている体のほうへ向かう。見失った相手を追うより先にする。
func _seek_corpse(world: GameWorld) -> void:
	if _corpse_id != 0 and world.corpses.find(_corpse_id) != null:
		return
	_corpse_id = 0
	if not Corpses.ABSORBED or _bot.hp > Rules.MAX_HP * HUNGRY:
		return
	var best: Corpse = null
	var best_far: float = INF
	for corpse: Corpse in world.corpses.all:
		var flat: float = corpse.distance_to(_bot)
		var rise: float = absf(corpse.y - _bot.y)
		if sqrt(flat ** 2 + rise ** 2) > CORPSE_RANGE or not corpse.on_ground or _tried_corpses.has(corpse.id):
			continue
		var far: float = flat + rise * 3.0 # どれに行くかを選ぶときだけ、高さの違いを、回り道になるので重く見る
		if far < best_far:
			best = corpse
			best_far = far
	if best == null:
		return
	_corpse_id = best.id
	_tried_corpses[best.id] = true
	_target_id = 0
	_plan(best.x, best.y, best.z)


## 相手を探して移動する間に使うもの。
func _use_travel_skills(world: GameWorld, strength: BotStrength, dt: float) -> void:
	var random: RandomSource = world.random
	if _corpse_id == 0 and world.time >= _bot.skill_ready_at and random.next() < dt * strength.scan_rate:
		_scan(world)
		return
	if _moves.sliding:
		if _moves.along_slide(_vx, _vz) < 0.9: # 道が曲がったら、立って道に戻る
			_moves.stand()
		return
	if not _moves.busy and _moves.can_slide and _bot.on_ground and random.next() < dt * strength.slide_rate:
		_slide_along_path()


## サーチを使い、見つけた中でいちばん近い相手のいた所へ向かう。
func _scan(world: GameWorld) -> void:
	var best: GameEvent.Mark = null
	var best_far: float = INF
	for m: GameEvent.Mark in world.scan_from(_bot.id, Pose.of(_bot, _bot.yaw, _bot.pitch, _bot.life)).marks:
		var far: float = _distance(m.x, m.z) + absf(m.y - _bot.y) * 3.0 # 高さの違いは、回り道になるので重く見る
		if far < best_far:
			best = m
			best_far = far
	if best != null:
		_plan(best.x, best.y, best.z)


## 道の先がまっすぐ空いていれば滑る。
func _slide_along_path() -> void:
	var length: float = sqrt(_vx * _vx + _vz * _vz)
	if length == 0.0:
		return
	var x: float = _vx / length
	var z: float = _vz / length
	var ahead: float = 0.0
	for p: Nav.PathPoint in _path:
		var dx: float = p.x - _bot.x
		var dz: float = p.z - _bot.z
		if p.jump or absf(p.y - _bot.y) > 0.05 or absf(dx * z - dz * x) > 0.4:
			break
		ahead = dx * x + dz * z
	if ahead >= CLEAR_RUN:
		_moves.slide(x, z)
		_strayed = true


## 滑っている間に通り過ぎた地点は、着いたことにする。
func _skip_passed() -> void:
	while _moves.sliding and _path.size() > 1 and _moves.along_slide(_path[0].x - _bot.x, _path[0].z - _bot.z) <= 0.0:
		_path.pop_front()
		_stuck = 0.0


## 道から離れたので、同じ行き先への道を引き直す。
func _rejoin() -> void:
	if not _path.is_empty():
		var goal: Nav.PathPoint = _path[-1]
		_path.clear()
		_plan(goal.x, goal.y, goal.z)


func _distance(x: float, z: float) -> float:
	var dx: float = x - _bot.x
	var dz: float = z - _bot.z
	return sqrt(dx * dx + dz * dz)


func _plan(x: float, y: float, z: float) -> void:
	# 次の地点へ向かう途中なら、そこから先を引き直す。来た道へ戻る動きを防ぐ
	var via: Nav.PathPoint = null
	if not _path.is_empty() and _distance(_path[0].x, _path[0].z) < 1.5:
		via = _path[0]
	var path: Array[Nav.PathPoint]
	if via != null:
		path = Nav.find_path(via.x, via.y, via.z, x, y, z)
	else:
		path = Nav.find_path(_bot.x, _bot.y, _bot.z, x, y, z)
	var end: Nav.PathPoint = path[-1]
	_dead_end = end if absf(end.y - y) > Rules.STEP_HEIGHT else null
	if via != null:
		path[0] = via
	else:
		_stuck = 0.0
	_path = path
	_plan_age = 0.0


## 道の次の地点へ1歩ぶん進む向きと、跳ぶかどうかを決める。着いたか、進めずにあきらめたら false。
func _follow(dt: float) -> bool:
	while not _path.is_empty() and Nav.arrived(_bot, _path[0].x, _path[0].y, _path[0].z):
		_path.pop_front()
		_stuck = 0.0
	if _path.is_empty():
		return false
	_stuck += dt
	if _stuck > 1.5:
		_path.clear()
		return false
	var next: Nav.PathPoint = _path[0]
	var velocity: PackedFloat64Array = Nav.toward(_bot, next.x, next.z, Nav.HOP_SPEED if next.jump else Rules.SPRINT_SPEED, dt)
	_vx = velocity[0]
	_vz = velocity[1]
	_aligning = _blocked and not next.jump and not _aligning # 合わせる向きがふさがっていても進めるように、ふつうの進み方と交互に試す
	if _aligning: # 箱の角すれすれを通る道で、わずかにずれて引っかかった。先に横のずれをなくす
		var dx: float = next.x - _bot.x
		var dz: float = next.z - _bot.z
		var along_x: bool = absf(dx) > absf(dz)
		if (dz if along_x else dx) != 0.0:
			_vx = 0.0 if along_x else clampf(dx / dt, -Rules.SPRINT_SPEED, Rules.SPRINT_SPEED)
			_vz = clampf(dz / dt, -Rules.SPRINT_SPEED, Rules.SPRINT_SPEED) if along_x else 0.0
	_jump = next.jump and next.y - _bot.y > Rules.STEP_HEIGHT
	return true


## 相手のほうを向いたまま、横に動く。狙いながらなので、走る速さの半分くらいにする。
func _sidestep(forward: float) -> void:
	var side: float = _strafe * 0.5
	var s: float = sin(_bot.yaw)
	var c: float = cos(_bot.yaw)
	_vx = (c * side - s * forward) * Rules.SPRINT_SPEED
	_vz = (-s * side - c * forward) * Rules.SPRINT_SPEED


func _turn_to(yaw: float, dt: float) -> void:
	var turn: float = atan2(sin(yaw - _bot.yaw), cos(yaw - _bot.yaw))
	_bot.yaw += turn * minf(1.0, dt * 10.0)

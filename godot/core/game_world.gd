class_name GameWorld
extends RefCounted
## 試合の正本。命中・体力・得点・復活・サーチを決めるのはここだけ。

## 満員(人とボットで7人)でも、全員が違う色になる
const COLORS: Array[int] = [0xe2574c, 0x4c8fe2, 0x58c46b, 0xe2b44c, 0xb06ce0, 0x4cd0d0, 0xe27ab0, 0x9aa7bd,
	0xf2f2f2, 0x8a4b2a, 0x2f4fa8]
const HISTORY_SECONDS: float = 1.0
const MAX_REWIND: float = 0.4
## リロードの終わりがこの秒数以内なら、終わったことにして撃てる。人の射撃の知らせが、通信の揺らぎで早く届いた分
const RELOAD_GRACE: float = 0.25


class PastFrame extends RefCounted:
	var time: float
	var poses: Dictionary[int, Pose] = {}


## 弾1発が届いた所。
class Impact extends RefCounted:
	var to: PackedFloat64Array
	var dist: float
	var victim: Fighter = null
	var head: bool = false


class Fall extends RefCounted:
	var pose: Pose
	## この倒された分の得点が入る前の順位。出す分身の数になる
	var place: int


var random: RandomSource
var players: Dictionary[int, Fighter] = {}
var time: float = 0.0
var clock: RoundClock = RoundClock.new()
## 倒されて、その場に残っている体
var corpses: Corpses = Corpses.new()
## いまのマップの番号。変えるときは change_map() を使う
var map: int = Arena.number
## 直前の投票で、いちばん多かった票の数と、その票数で並んだマップの数。締め切ったときに決まり、後から人が抜けても変わらない
var won_votes: int = 0
var tied_maps: int = 0
## 通常のボットの強さ。試合の途中で変えると、すぐに効く
var bot_level: BotStrength.Level = BotStrength.DEFAULT
## ボットがスキルや特別な動き(まとめ撃ち・ブリンク・スライディング・サーチ)を使うか。
## false にするのは、正解の記録(tests/golden/golden.json)との突き合わせだけ。記録の試合は、スキルを使わない基本の動きで行う
var bots_use_skills: bool = true
## いまの体力が、本人の上限がいくつのときのものか
var _max_hp: int = Rules.MAX_HP
var _events: Array[GameEvent] = []
var _history: Array[PastFrame] = []
var _next_id: int = 1
## 倒された人と、その時の所と順位。次の更新の終わりに分身を出す
var _fallen: Dictionary[int, Fall] = {}


func _init(p_random: RandomSource = null) -> void:
	random = p_random if p_random != null else RandomSource.new()


## strength は、試合の設定によらず強さを決めたいボットにだけ渡す。
func add(name: String, bot: bool = false, strength: BotStrength = null) -> Fighter:
	var player: Fighter = _make(name, bot, strength)
	player.color = _free_color(player.id)
	players[player.id] = player
	wear(player.id, Skins.PLAIN)
	_spawn(player)
	return player


func _make(name: String, bot: bool, strength: BotStrength) -> Fighter:
	var player: Fighter = Fighter.new()
	player.id = _next_id
	_next_id += 1
	player.name = name
	player.bot = bot
	player.strength = strength
	player.weapon = Weapon.new(1 if bot else 4)
	return player


func strength_of(player: Fighter) -> BotStrength:
	return player.strength if player.strength != null else BotStrength.of(bot_level)


## 分身も一緒にいなくなる。
func remove(id: int) -> void:
	players.erase(id)
	for clone: Fighter in clones_of(id):
		players.erase(clone.id)


## その人の分身を、古い順に。
func clones_of(id: int) -> Array[Fighter]:
	return players.values().filter(func(p: Fighter) -> bool: return p.owner == id)


## 倒された分身を片付け、この更新までに倒された人の分身を、離れた出現地点に出す。
## 更新の途中で人の並びが変わらないよう、全員が動き終えてから行う。
func _settle_clones() -> void:
	for p: Fighter in players.values():
		if p.owner != 0 and not p.alive:
			players.erase(p.id)
	for id: int in _fallen:
		if players.has(id): # 倒された直後に部屋を抜けた人には出さない
			_add_clones(players[id], _fallen[id].pose, mini(_fallen[id].place, Clone.LIMIT))
	_fallen.clear()


## 1人が同時に持てるのは順位の数まで。新しい分身だけでその数になるので、前の分身は残っていてもすべて消える。
func _add_clones(owner: Fighter, at: Pose, count: int) -> void:
	for old: Fighter in clones_of(owner.id):
		players.erase(old.id)
	var others: Array[Fighter] = players.values().filter(func(p: Fighter) -> bool: return p.alive)
	for spot: Body in CloneSpots.find(at, count, others, random):
		_add_clone(owner, spot)


func _add_clone(owner: Fighter, at: Body) -> void:
	var clone: Fighter = _make(Clone.NAME % owner.name, true, Clone.strength())
	clone.owner = owner.id
	clone.born_at = time
	clone.color = owner.color
	clone.skin = owner.skin
	clone.tint = owner.tint
	clone.x = at.x
	clone.y = at.y
	clone.z = at.z
	clone.yaw = atan2(at.x, at.z) # 復活と同じく、マップの中心を向く
	clone.hp = clone.max_hp()
	clone.life = 1
	clone.brain = BotBrain.new()
	players[clone.id] = clone


## 通常のボットを count 体にする。減らすときは、後から入ったボットから外す。
func set_bot_count(count: int) -> void:
	var bots: Array[Fighter] = players.values().filter(func(p: Fighter) -> bool: return p.bot and p.owner == 0)
	while bots.size() > count:
		remove((bots.pop_back() as Fighter).id)
	while bots.size() < count:
		bots.append(add("ボット%d" % (bots.size() + 1), true))


## 決まりの数値(Rules など)が変わったとき、試合の途中の状態を新しい決まりに合わせる。
## 体力は満タンに対する割合を保ち、待ち時間の残りは新しい長さまでにし、多すぎる分身は古いものから消す。
func fit_rules() -> void:
	clock.fit_rules()
	corpses.fit_rules()
	for p: Fighter in players.values():
		if p.alive:
			p.fit_hp(_max_hp)
		p.respawn_at = minf(p.respawn_at, time + Rules.RESPAWN_DELAY)
		p.guard_until = minf(p.guard_until, time + Rules.GUARD_TIME)
		p.skill_ready_at = minf(p.skill_ready_at, time + Skill.interval(p.skill_used))
		p.shield_until = minf(p.shield_until, time + Shield.TIME)
		p.boost_until = minf(p.boost_until, time + Boost.TIME)
		p.weapon.fit_rules()
		if p.brain != null:
			p.brain.fit_rules()
		if p.owner == 0:
			var clones: Array[Fighter] = clones_of(p.id)
			for i: int in clones.size() - Clone.LIMIT:
				players.erase(clones[i].id)
	_max_hp = Rules.MAX_HP


func human_count() -> int:
	var count: int = 0
	for p: Fighter in players.values():
		count += int(not p.bot)
	return count


func _free_color(id: int) -> int:
	for color: int in COLORS:
		var used: bool = false
		for p: Fighter in players.values():
			used = used or p.color == color
		if not used:
			return color
	return COLORS[id % COLORS.size()]


## スキンを決める。同じスキンの人が先にいれば、後から着た人が色違いになる。
## ボットは、いつもの姿のもとの色だけ。いつもの姿の人がもとの色なら、その人のほうを色違いにして、ボットと見分けられるようにする。
## 決めるのはここだけで、結果を試合のようすに載せるので、全員の画面で同じ色になる。
func wear(id: int, skin: int) -> void:
	var player: Fighter = players[id]
	player.skin = Skins.PLAIN if player.bot else skin
	player.tint = 0
	var used: Array[int] = []
	for p: Fighter in players.values():
		if p != player and p.owner == 0 and p.skin == player.skin:
			used.append(p.tint)
			if player.bot and not p.bot and p.tint == 0:
				wear(p.id, p.skin)
	if not player.bot:
		player.tint = Skins.free_tint(used)
	for clone: Fighter in clones_of(id): # 本人と見分けが付かないように、いまいる分身も同じ見た目にする
		clone.skin = player.skin
		clone.tint = player.tint


## ほかの人から最も遠い出現地点に出す。
func _spawn(player: Fighter) -> void:
	var best: Vector2i = Arena.spawns[0]
	var best_score: float = -1.0
	for s: Vector2i in Arena.spawns:
		var nearest: float = 1000.0
		for p: Fighter in players.values():
			if p != player and p.alive:
				nearest = minf(nearest, sqrt((p.x - s.x) * (p.x - s.x) + (p.z - s.y) * (p.z - s.y)))
		var score: float = nearest + random.next() * 4.0
		if score > best_score:
			best = s
			best_score = score
	player.x = best.x
	player.y = 0.0
	player.z = best.y
	player.vy = 0.0
	player.on_ground = true
	player.yaw = atan2(best.x, best.y)
	player.pitch = 0.0
	player.crouch = 0.0
	player.sliding = false
	player.step_offset = 0.0
	player.scoping = false
	player.warp = 0
	_end_effects(player)
	player.hp = Rules.MAX_HP
	player.alive = true
	player.guard_until = 0.0
	if player.life > 0: # 初めての出現では無敵にしない
		player.guard_until = time + Rules.GUARD_TIME
	player.life += 1
	if player.bot: # 倒される前にたどっていた道は捨てる
		player.brain = BotBrain.new()
	player.weapon.refill()
	player.fills_owed = 0
	_reset_skills(player)


## 出ているスキルの効果を消す。
static func _end_effects(player: Fighter) -> void:
	player.hook = PackedFloat64Array()
	player.shield_until = 0.0
	player.boost_until = 0.0


## 復活した人と、体を吸収した人の能力を、すべてすぐ使えるようにする。画面の待ち時間も消えるよう、スキルは本人に残り0秒を知らせる(使えなかった SCAN と同じ形)。
## 本人の待ち時間は返事が届いてから始まり、ここより後に終わる。期限が過ぎていても、使っていれば知らせる。
## 人のブリンクとスライディングの待ち時間は本人の画面の体が持つので、本人の側(Play)が、復活と吸収の知らせを受けて消す。
func _reset_skills(player: Fighter) -> void:
	if player.bot:
		player.brain.reset_waits()
	if player.skill_ready_at == 0.0: # 前に消してから使っていない
		return
	player.skill_ready_at = 0.0
	var ready: GameEvent = GameEvent.new(GameEvent.Kind.SCAN)
	ready.only = player.id
	_events.append(ready)


## 試合を続けたまま、マップを切り替える。全員を新しいマップの出現地点に出し直し、分身は消す。得点・倒された数・時刻はそのまま。
## 出し直しは復活と同じで、体力と弾は満タン、サーチはすぐ使え、少しの間は無敵になる。倒れていた人も出てくる。
## ない番号なら何もせず false を返す。同じ番号なら、同じマップで出し直す。
func change_map(number: int) -> bool:
	if not Arena.has(number):
		return false
	Arena.use(number)
	map = number
	# 前のマップで撃った弾は、新しいマップの画面には出さない。倒した記録は残す
	_events = _events.filter(func(e: GameEvent) -> bool: return e.kind != GameEvent.Kind.SHOT and e.kind != GameEvent.Kind.HIT)
	_fallen.clear()
	corpses.clear()
	_history.clear()
	for p: Fighter in players.values():
		p.alive = false # 前にいた位置を、出す場所選びに使わない
		if p.owner != 0:
			players.erase(p.id)
	for p: Fighter in players.values():
		_spawn(p)
	return true


## 生きていて、知らせが今の命のものなら、その人を返す。復活前の古い知らせと、ラウンドの結果を見せている間の知らせは null にして捨てる。
func _current(id: int, life: int) -> Fighter:
	var p: Fighter = players.get(id)
	return p if p != null and p.alive and life == p.life and not clock.resting else null


## 復活した後の無敵の残り秒。0 なら無敵ではない。分身は、出た直後から無敵にならない。
## time は足し算でわずかにずれるので、5秒を超える分と、期限に残るかすかな分は消す。
func guard_left(player: Fighter) -> float:
	var left: float = player.guard_until - time
	return minf(Rules.GUARD_TIME, left) if player.alive and left > 1e-6 else 0.0


## 本人がクリックしたので無敵を終える。
func drop_guard(id: int, life: int) -> void:
	var p: Fighter = _current(id, life)
	if p != null:
		p.guard_until = 0.0


## 倒された本人が、時間を待たずに復活する。life が違えば、復活した後に届いた古い知らせなので捨てる。
func respawn(id: int, life: int) -> void:
	var p: Fighter = players.get(id)
	if p != null and not p.alive and life == p.life and not clock.resting:
		_spawn(p)


## 人の位置・向き・姿勢を受け取る。
func move(id: int, pose: Pose) -> void:
	var p: Fighter = _current(id, pose.life)
	if p != null and pose.warp == p.warp: # 入れ替えで飛ぶ前に送られた、古い位置は捨てる
		_put(p, pose)


static func _put(p: Fighter, pose: Pose) -> void:
	p.x = pose.x
	p.y = pose.y
	p.z = pose.z
	p.yaw = pose.yaw
	p.pitch = pose.pitch
	p.crouch = pose.crouch
	p.sliding = pose.sliding
	p.step_offset = pose.step_offset
	p.on_ground = pose.on_ground
	p.scoping = pose.scoping
	p.hook = pose.hook


func reload(id: int, life: int) -> void:
	var p: Fighter = _current(id, life)
	if p != null:
		p.weapon.start_reload()


## 体を吸収した人が、自分の画面で弾を込めた。通信の途中にある射撃と順番が入れ替わらず、残りの弾が本人の画面とずれない。吸収1回につき1回だけ受け付ける。
func refill(id: int, life: int) -> void:
	var p: Fighter = _current(id, life)
	if p != null and p.fills_owed > 0:
		p.fills_owed -= 1
		p.weapon.fill()


## 人が撃つ。撃った位置を射撃と一緒に受け取るので、位置の知らせが届いていなくても正しい場所から判定する。
func shoot_from(id: int, pose: Pose, view_time: float, scoped: bool, shotgun: bool = false) -> bool:
	var p: Fighter = _current(id, pose.life)
	if p == null:
		return false
	if pose.warp == p.warp:
		move(id, pose)
		return fire(p, pose.yaw, pose.pitch, view_time, scoped, shotgun)
	if pose.warp != p.warp - 1:
		return false
	# 入れ替わったと知る前に撃った弾は、撃った場所から飛ばす
	var here: Pose = Pose.of(p, p.yaw, p.pitch, p.life)
	here.scoping = p.scoping
	_put(p, pose)
	var fired: bool = fire(p, pose.yaw, pose.pitch, view_time, scoped, shotgun)
	_put(p, here)
	return fired


## サーチ。生きている相手なら、どれだけ離れていても全員を見せる。結果は使った人だけに届く知らせにする。位置は押した瞬間のもので、その後の動きは渡さない。
## 本人に届くものと同じ結果を返す。倒れていて使えなければ null。
func scan_from(id: int, pose: Pose) -> GameEvent:
	var user: Fighter = _current(id, pose.life)
	if user == null:
		return null
	move(id, pose)
	var result: GameEvent = GameEvent.new(GameEvent.Kind.SCAN)
	result.only = user.id
	_events.append(result)
	result.wait = user.skill_ready_at - time
	if result.wait > 0.0: # まだ使えない。残りの待ち時間だけを返す
		return result
	user.skill_ready_at = time + Rules.SCAN_INTERVAL
	user.skill_used = Skill.Kind.SCAN
	result.wait = Rules.SCAN_INTERVAL
	result.accepted = true
	for p: Fighter in players.values():
		if p.is_ally(user) or not p.alive:
			continue
		var mark: GameEvent.Mark = GameEvent.Mark.new()
		mark.id = p.id
		mark.life = p.life
		mark.x = p.x
		mark.y = p.y
		mark.z = p.z
		mark.crouch = p.crouch
		result.marks.append(mark)
		if not p.bot: # 見られた人には、見られたことだけを知らせる。誰がどこから見たかは渡さない
			var seen: GameEvent = GameEvent.new(GameEvent.Kind.SCANNED)
			seen.only = p.id
			_events.append(seen)
	return result


## スキルを使う。使えたかと待ち時間は、使った人だけに届く知らせにし、同じものを返す。倒れていて使えなければ null。
## グラップルの動きは本人の画面の体が持つので、ここで決めるのは使えるかどうかだけ。target は、入れ替わる分身の番号。ask は、本人が付けた頼みの番号で、答えにそのまま返す。
func use_skill(id: int, pose: Pose, kind: Skill.Kind, target: int = 0, ask: int = 0) -> GameEvent:
	if kind == Skill.Kind.SCAN:
		return scan_from(id, pose)
	var user: Fighter = _current(id, pose.life)
	if user == null:
		return null
	move(id, pose)
	var result: GameEvent = GameEvent.new(GameEvent.Kind.SKILL)
	result.only = user.id
	result.skill = kind
	result.ask = ask
	_events.append(result)
	result.wait = user.skill_ready_at - time
	if result.wait > 0.0:
		return result
	var clone: Fighter = players.get(target)
	if kind == Skill.Kind.SWAP and (clone == null or clone.owner != user.id or not clone.alive): # 届くまでに倒された
		result.wait = 0.0
		return result
	result.wait = Skill.interval(kind)
	result.accepted = true
	user.skill_ready_at = time + result.wait
	user.skill_used = kind
	match kind:
		Skill.Kind.SHIELD:
			user.shield_from = time
			user.shield_until = time + Shield.TIME
		Skill.Kind.BOOST:
			user.boost_until = time + Boost.TIME
		Skill.Kind.SWAP:
			Swap.trade(user, clone)
			clone.brain = BotBrain.new() # 前の場所からの道と、見ていた相手を忘れる
			result.to = PackedFloat64Array([user.x, user.y, user.z])
			result.target = clone.id
			result.warp = clone.warp
	return result


func is_shielded(player: Fighter) -> bool:
	return shield_left(player) > 0.0


## シールドの残り秒。出していなければ 0。
func shield_left(player: Fighter) -> float:
	return player.shield_until - time if player.alive and time < player.shield_until - 1e-6 else 0.0


## その時刻の位置と姿勢。記録がないときと、復活をまたぐときは今のもの。
func _pose_at(player: Fighter, at: float) -> Pose:
	for i: int in range(_history.size() - 1, -1, -1):
		var a: PastFrame = _history[i]
		if a.time > at:
			continue
		var pa: Pose = a.poses.get(player.id)
		if pa == null or pa.life != player.life:
			break
		var pb: Pose = null
		if i + 1 < _history.size():
			pb = _history[i + 1].poses.get(player.id)
		if pb == null or pb.life != player.life or pb.warp != pa.warp:
			return pa
		var gap: float = _history[i + 1].time - a.time
		var k: float = (at - a.time) / (gap if gap != 0.0 else 1.0)
		var mid: Pose = Pose.new()
		mid.x = pa.x + (pb.x - pa.x) * k
		mid.y = pa.y + (pb.y - pa.y) * k
		mid.z = pa.z + (pb.z - pa.z) * k
		mid.crouch = pa.crouch + (pb.crouch - pa.crouch) * k
		mid.yaw = lerp_angle(pa.yaw, pb.yaw, k)
		return mid
	return Pose.of(player, player.yaw, player.pitch, player.life)


## scoped なら残弾をすべて使い、その威力を合わせた1発を撃つ(弾1発の威力は、通常の射撃より低い)。
## shotgun なら、同じく残弾をすべて使い、その威力(Shotgun.bullet_damage)を Shotgun.PELLETS 発に分けて散らす。scoped と一緒には使わない。
## 通常の射撃は、連射で広がるほど同時に出る弾が増え、威力をその数で分ける。
## view_time は撃った人の画面に映っていた時刻。相手をその時点の位置と姿勢に戻して判定する。
func fire(shooter: Fighter, yaw: float, pitch: float, view_time: float, scoped: bool, shotgun: bool = false) -> bool:
	if not shooter.alive:
		return false
	shooter.guard_until = 0.0 # 無敵のまま撃てないよう、クリックの知らせがなくてもここで終える。ボットもここを通る
	shooter.shield_until = minf(shooter.shield_until, time) # 盾を出したままは撃てない。撃った本人の画面ではもう消えているので、遅れなどで弾を出せなくても消す
	# ボットの射撃は通信を通らないので、人の手元と同じく猶予なし。正解の記録との突き合わせのときだけ、猶予を残す
	var grace: float = 0.0 if shooter.bot and bots_use_skills else RELOAD_GRACE
	var bullets: int = shooter.weapon.try_fire(grace, scoped or shotgun)
	if bullets == 0:
		return false
	var origin: PackedFloat64Array = PackedFloat64Array([shooter.x, shooter.eye_height(), shooter.z])
	var rewound: float = maxf(time - MAX_REWIND, minf(time, view_time))
	var targets: Dictionary[Fighter, Pose] = {}
	for p: Fighter in players.values():
		if p == shooter or not p.alive or (shooter.owner != 0 and p.is_ally(shooter)): # 分身の弾は、持ち主と、同じ持ち主の分身をすり抜ける
			continue
		if p.owner != 0 and view_time < p.born_at: # 撃った人の画面には、まだいなかった。遅れが MAX_REWIND を超える人もいるので、切り詰める前の時刻で見る
			continue
		targets[p] = _pose_at(p, rewound)
	var pellets: int = 1 if scoped else Shotgun.PELLETS if shotgun else Spread.pellets(shooter.weapon.shot_heat)
	var angle: float = Shotgun.SPREAD if shotgun else Spread.angle(shooter.weapon.shot_heat, shooter)
	var impacts: Array[Impact] = []
	var lead: int = 0
	for i: int in pellets:
		var impact: Impact = _trace(shooter, origin, Spread.scatter(yaw, pitch, angle, random), targets, rewound)
		impacts.append(impact)
		var best: Impact = impacts[lead]
		if (impact.victim != null and best.victim == null) or ((impact.victim == null) == (best.victim == null) and impact.dist < best.dist):
			lead = i
	var shot: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	shot.by = shooter.id
	shot.from = origin
	shot.to = impacts[lead].to
	for i: int in pellets:
		if i != lead:
			shot.more.append(impacts[i].to)
	shot.scoped = scoped
	shot.shotgun = shotgun
	shot.bullets = bullets
	_events.append(shot)
	var victims: Array[Fighter] = []
	var sums: Array[int] = []
	var hits: Array[int] = []
	var head_hits: Array[int] = []
	var landed: int = 0
	var heads: int = 0
	for impact: Impact in impacts:
		if impact.victim == null:
			continue
		var at: int = victims.find(impact.victim)
		if at < 0:
			at = victims.size()
			victims.append(impact.victim)
			sums.append(0)
			hits.append(0)
			head_hits.append(0)
		var damage: int = Shotgun.bullet_damage(impact.head, impact.dist) if shotgun else Rules.bullet_damage(impact.head, impact.dist, scoped)
		sums[at] += damage * (bullets if scoped or shotgun else 1)
		hits[at] += 1
		head_hits[at] += int(impact.head)
		if guard_left(impact.victim) <= 0.0: # 無敵の相手に当たった弾は効かず、知らせも出ないので数えない
			landed += 1
			heads += int(impact.head)
	var shares: Array[int] = Rules.share_damage(sums, pellets)
	var head: bool = heads * 2 >= landed # 射撃全体で、当たった弾の半分以上が頭なら、頭に当てたことにする(表示と音だけに使う)
	var wanted: int = Bounty.among(players.values()) # 1回の射撃で何人倒しても、倒した順で変わらないよう、得点が入る前に1度だけ決める
	for i: int in victims.size(): # 何発当たっても、知らせは1人に1つ
		_damage(shooter, victims[i], head, shares[i], hits[i], head_hits[i] * 2 >= hits[i], wanted)
	return true


## 弾1発の行き先。targets は、撃てる相手と、その時点 at の位置と姿勢。盾に当たった弾は、そこで止まる。
func _trace(shooter: Fighter, origin: PackedFloat64Array, dir: PackedFloat64Array, targets: Dictionary[Fighter, Pose], at: float) -> Impact:
	var impact: Impact = Impact.new()
	impact.dist = BodyPhysics.ray_map(origin, dir)
	for p: Fighter in targets:
		var past: Pose = targets[p]
		var hit: BodyPhysics.PlayerHit = BodyPhysics.ray_player(origin, dir, past.x, past.y, past.z, past.crouch)
		if p.owner == shooter.id and hit.dist == 0.0: # 持ち主の目が分身の体の中にある。中からは体が見えないので、弾もすり抜ける
			continue
		if hit.dist < impact.dist:
			impact.dist = hit.dist
			impact.victim = p
			impact.head = hit.head
			if at >= p.shield_from and at < p.shield_until and Shield.blocks(past.yaw, dir):
				impact.dist = maxf(0.0, hit.dist - Shield.DISTANCE + Rules.RADIUS)
				impact.victim = null
				impact.head = false
	impact.to = PackedFloat64Array([origin[0] + dir[0] * impact.dist, origin[1] + dir[1] * impact.dist, origin[2] + dir[2] * impact.dist])
	return impact


## headless は、これで倒れたら頭をなくすか。同時に何人かに当たった弾でも、その人に当たった分の半分以上が頭かどうかで、1人ずつ決める。
## wanted は、この射撃の前に懸賞金がかかっていた人の番号。省けば、今かかっている人。
func _damage(shooter: Fighter, victim: Fighter, head: bool, amount: int, hits: int = 1, headless: bool = head, wanted: int = Bounty.among(players.values())) -> void:
	if guard_left(victim) > 0.0:
		return
	victim.hp = maxi(0, victim.hp - amount)
	var hit: GameEvent = GameEvent.new(GameEvent.Kind.HIT)
	hit.by = shooter.id
	hit.target = victim.id
	hit.head = head
	hit.amount = amount
	hit.hits = hits
	hit.from = PackedFloat64Array([shooter.x, shooter.eye_height(), shooter.z])
	_events.append(hit)
	if victim.hp > 0:
		return
	if victim.owner == 0: # 分身の分身は出さない
		var fall: Fall = Fall.new()
		fall.pose = Pose.of(victim, victim.yaw, victim.pitch, victim.life)
		fall.place = Ranking.place_of(victim, players.values())
		_fallen[victim.id] = fall
	corpses.leave(victim, headless)
	victim.alive = false
	_end_effects(victim)
	victim.deaths += 1
	victim.total_deaths += 1
	victim.respawn_at = time + Rules.RESPAWN_DELAY
	var bounty: bool = victim.owner == 0 and victim.id == wanted
	var gained: int = 0
	var scorer: Fighter = players.get(shooter.side()) # 分身が倒した分は、持ち主の得点になる
	if scorer != null:
		if victim.owner == 0:
			scorer.kills += 1
			scorer.total_kills += 1
			if bounty:
				scorer.bounties += 1
				scorer.total_bounties += 1
			gained = Points.gain(false, bounty)
		elif not shooter.is_ally(victim): # 自分の分身を倒しても、得点にはならない
			scorer.clone_kills += 1
			scorer.total_clone_kills += 1
			gained = Points.gain(true, false)
	var kill: GameEvent = GameEvent.new(GameEvent.Kind.KILL)
	kill.by = shooter.id
	kill.target = victim.id
	kill.by_name = shooter.name
	kill.target_name = victim.name
	kill.by_look = SkinLook.of(shooter)
	kill.target_look = SkinLook.of(victim)
	kill.target_clone = victim.owner != 0
	kill.gained = gained
	kill.bounty = bounty
	_events.append(kill)


func update(dt: float) -> void:
	time += dt
	var voting: bool = clock.voting
	if clock.advance(dt):
		_start_round()
	elif clock.voting and not voting:
		for p: Fighter in players.values():
			p.vote = 0
	if not clock.resting: # ラウンドの合間は、全員がその場で止まる
		_act(dt)
	var frame: PastFrame = PastFrame.new()
	frame.time = time
	for p: Fighter in players.values():
		frame.poses[p.id] = Pose.of(p, p.yaw, p.pitch, p.life)
	_history.append(frame)
	while not _history.is_empty() and _history[0].time < time - HISTORY_SECONDS:
		_history.pop_front()


## 次のマップに投票する。締め切りまでは、何度でも選び直せる。ボットは投票しない。
func vote(id: int, number: int) -> void:
	var p: Fighter = players.get(id)
	if clock.voting and p != null and not p.bot and Arena.has(number):
		p.vote = number


## 次のラウンドを始める。ラウンドの記録を0にして、全員を、投票かルールで決まったマップに出し直す。全体の記録は残す。
func _start_round() -> void:
	for p: Fighter in players.values():
		p.kills = 0
		p.deaths = 0
		p.clone_kills = 0
		p.bounties = 0
	var votes: Array[int] = []
	votes.assign(players.values().map(func(p: Fighter) -> int: return p.vote))
	var first: Array[int] = MapVote.leaders(votes)
	won_votes = votes.count(first[0])
	tied_maps = first.size()
	change_map(MapVote.FIXED if MapVote.FIXED != 0 else MapVote.pick(votes, random))


func _act(dt: float) -> void:
	for p: Fighter in players.values():
		p.weapon.update(dt)
		if not p.alive:
			if p.owner == 0 and time >= p.respawn_at: # 分身は復活しない
				_spawn(p)
		elif p.bot:
			p.brain.think(self, p, dt)
	for absorbed: GameEvent in corpses.update(dt, players.values(), time):
		_events.append(absorbed)
		_reset_skills(players[absorbed.by])
	_settle_clones()


## たまった出来事を取り出して空にする。
func take_events() -> Array[GameEvent]:
	var taken: Array[GameEvent] = _events
	_events = []
	return taken


func snapshot() -> Snapshot:
	var s: Snapshot = Snapshot.new()
	s.time = time
	s.clock = clock.copy()
	s.map = map
	s.won_votes = won_votes
	s.tied_maps = tied_maps
	for p: Fighter in players.values():
		var v: Snapshot.PlayerView = Snapshot.PlayerView.new()
		v.id = p.id
		v.name = p.name
		v.bot = p.bot
		v.color = p.color
		v.skin = p.skin
		v.tint = p.tint
		v.x = p.x
		v.y = p.y
		v.z = p.z
		v.yaw = p.yaw
		v.pitch = p.pitch
		v.crouch = p.crouch
		v.sliding = p.sliding
		v.airborne = not p.on_ground
		v.scoping = p.scoping and p.alive and not clock.resting
		v.reload = maxf(0.0, p.weapon.reload_left) if p.alive else 0.0
		v.hp = p.hp
		v.alive = p.alive
		v.kills = p.kills
		v.deaths = p.deaths
		v.clone_kills = p.clone_kills
		v.bounties = p.bounties
		v.total_kills = p.total_kills
		v.total_deaths = p.total_deaths
		v.total_clone_kills = p.total_clone_kills
		v.total_bounties = p.total_bounties
		v.vote = p.vote if clock.voting else 0
		v.life = p.life
		v.guard = guard_left(p)
		v.owner = p.owner
		v.hook = p.hook
		v.shield = shield_left(p)
		v.boost = p.alive and time < p.boost_until
		v.warp = p.warp
		# 足し算の誤差で3秒を超え、「4秒後」と出ないようにする
		v.respawn_in = 0.0 if p.alive else clampf(p.respawn_at - time, 0.0, Rules.RESPAWN_DELAY)
		s.players.append(v)
	for corpse: Corpse in corpses.all:
		var c: Snapshot.CorpseView = Snapshot.CorpseView.new()
		c.id = corpse.id
		c.x = corpse.x
		c.y = corpse.y
		c.z = corpse.z
		c.yaw = corpse.yaw
		c.color = corpse.color
		c.skin = corpse.skin
		c.tint = corpse.tint
		c.headless = corpse.headless
		c.left = corpse.left
		s.corpses.append(c)
	return s

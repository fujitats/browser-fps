class_name Soundscape
extends RefCounted
## 1試合の音のきっかけ。届いた知らせと、自分と相手の動きの変わり目から、どの音をどこで鳴らすかを決める。

## 1歩で進む距離(m)
const STRIDE_WALK: float = 2.1
const STRIDE_SPRINT: float = 2.8
const STRIDE_CROUCH: float = 1.5
## これより高低差があれば、上や下の階として鳴らし分ける
const STOREY: float = 1.5
## 歩きか走りかは、この長さの平均の速さで決める。1コマの速さは、位置の更新の揺れで大きく変わる
const PACE_SECONDS: float = 0.25
## これより長く動かなければ、立ち止まったとみなす
const REST_SECONDS: float = 0.4
## これより遠い銃声は、遠くで録った音にする(m)
const FAR_SHOT: float = 30.0


## 進んだ距離をため、1歩ぶんになったら知らせる。ためた距離は止まっても捨てないので、小刻みに止まっても足音は消せない。
class Steps extends RefCounted:
	var left: bool = false
	## いまの歩き方の、1歩で進む距離
	var stride: float = STRIDE_WALK
	var _count: int = 0
	var _walked: float = STRIDE_WALK / 2.0 # 歩き出してすぐ鳴るように、半歩ためておく
	var _rest: float = 0.0
	## 最近の進んだ距離と、かかった秒
	var _far: PackedFloat64Array = PackedFloat64Array()
	var _time: PackedFloat64Array = PackedFloat64Array()

	## 足音が鳴る番なら、その音の頼みを返す。鳴らないなら null。
	func add(distance: float, dt: float, crouch: float) -> SoundCue:
		_far.append(distance)
		_time.append(dt)
		var far: float = 0.0
		var time: float = 0.0
		for i: int in _far.size():
			far += _far[i]
			time += _time[i]
		while _far.size() > 1 and time - _time[0] >= PACE_SECONDS:
			far -= _far[0]
			time -= _time[0]
			_far.remove_at(0)
			_time.remove_at(0)
		if distance < 1e-4:
			_rest += dt
			if _rest >= REST_SECONDS:
				_walked = maxf(_walked, STRIDE_WALK / 2.0)
				_far.clear() # 次の歩き出しの速さに、立ち止まっていた時間を混ぜない
				_time.clear()
			return null
		_rest = 0.0
		_walked += distance
		var sound: SoundCue.Name = SoundCue.Name.STEP_WALK
		stride = STRIDE_WALK
		if crouch > 0.5:
			sound = SoundCue.Name.STEP_CROUCH
			stride = STRIDE_CROUCH
		elif far / time > (Soundscape.walk_pace() + Rules.SPRINT_SPEED) / 2.0:
			sound = SoundCue.Name.STEP_SPRINT
			stride = STRIDE_SPRINT
		if _walked < stride:
			return null
		_walked = minf(_walked - stride, stride / 2.0) # 余りは次の1歩に回す
		left = not left
		_count += 1
		var cue: SoundCue = SoundCue.new(sound)
		cue.left = left
		return cue

	## これまでの歩数。次の1歩の途中まで数える。見た目の脚(Gait)を足音に合わせるため。
	func taken() -> float:
		return _count + _walked / stride


## 歩いているように見せる・鳴らす速さ(m/秒)。人は立って動けばいつも走るので、壁に沿って遅くなった人や、狙いながら横に動くボットに使う。
static func walk_pace() -> float:
	return Rules.SPRINT_SPEED * 2.0 / 3.0


## 前の更新での自分。
class Me extends RefCounted:
	var x: float
	var y: float
	var z: float
	var ear: PackedFloat64Array
	var vy: float
	var on_ground: bool
	var crouch: float
	var sliding: bool
	var blink_wait: float
	var life: int
	var alive: bool
	var hp: int
	## 体力の上限
	var full: int = Rules.MAX_HP
	var scoping: bool
	var skill_wait: float
	var hooked: bool
	var shield: float
	var boost: bool
	var warp: int
	var resting: bool


## 相手1人の、前のコマの様子。
class Other extends RefCounted:
	var x: float
	var y: float
	var z: float
	var life: int
	var crouch: float
	var sliding: bool = false
	var now: float
	var steps: Steps = Steps.new()
	var air: bool = false
	var fall: float = 0.0
	## 走りより速く動き続けている秒
	var rush: float = 0.0
	var slide: SoundMixer.Voice = null
	var slid: float = 0.0
	var hooked: bool = false
	var shield: float = 0.0
	var boost: bool = false
	var warp: int = 0
	## ワイヤーに引かれてから着地するまで。速く飛んでも、ブリンクとは聞き違えない
	var flung: bool = false


## まだ着弾の音を決めていない射撃。
class Landing extends RefCounted:
	var by: int
	var silent: bool = false
	var sound: SoundCue.Name = SoundCue.Name.IMPACT_WALL
	var at: PackedFloat64Array


var _sounds: Sounds
## いちばん新しい自分の射撃で、当たった合図をもう鳴らしたか
var _hit_rung: bool = false
var _me: Me = null
## 体力の上限が変わり、今の体力がまだ合わせ直されていないなら、変わる前の上限。なければ 0
var _old_full: int = 0
var _my_steps: Steps = Steps.new()
var _slide: SoundMixer.Voice = null
var _others: Dictionary[int, Other] = {}
## 全員のスキン。倒れた人の、後から届いた射撃にも使う
var _skins: Dictionary[int, int] = {}
var _my_skin: int = Skins.PLAIN
## 相手を一度でも見渡したか。試合に入ったときにいた人は、現れた音を鳴らさない
var _looked: bool = false
var _landings: Array[Landing] = []


func _init(sounds: Sounds) -> void:
	_sounds = sounds


## 着地の強さ。その場のジャンプで約0.3、3m 落ちると約0.6、7m で約0.9。しゃがんで受ければ弱まる。
static func landing(fall: float, crouch: float) -> float:
	return clampf((fall - 2.0) / 16.0, 0.0, 1.0) * (1.0 - 0.4 * crouch)


## 届いた試合のようすから、全員のスキンを覚える。描くより先に射撃が届くこともあるので、受け取るたびに、一緒に届いた出来事より先に呼ぶ。
func meet(players: Array[Snapshot.PlayerView], my_id: int) -> void:
	for p: Snapshot.PlayerView in players:
		_skins[p.id] = p.skin
		if p.id == my_id:
			_my_skin = p.skin


## stage は、自分が続けて倒した段階。
func event(e: GameEvent, my_id: int, stage: int = 1) -> void:
	var mine: bool = e.by == my_id
	match e.kind:
		GameEvent.Kind.SHOT:
			if mine:
				_hit_rung = false
			else:
				var shot: SoundCue = SoundCue.new(_shot_name(e.scoped, e.shotgun), e.from)
				shot.skin = _skins.get(e.by, Skins.PLAIN)
				shot.indoor = Footing.at(e.from[0], e.from[1] - Rules.EYE, e.from[2]).indoor
				_heard(shot, e.from)
				shot.far = _me != null and _distance(_me.ear, e.from) > FAR_SHOT
				_sounds.play(shot)
			var hit: Landing = Landing.new()
			hit.by = e.by
			hit.at = e.to
			hit.silent = sqrt((e.to[0] - e.from[0]) ** 2 + (e.to[1] - e.from[1]) ** 2 + (e.to[2] - e.from[2]) ** 2) >= Rules.RANGE - 0.01 # 空へ飛んだ弾
			_landings.append(hit)
		GameEvent.Kind.HIT:
			for i: int in range(_landings.size() - 1, -1, -1):
				if _landings[i].by == e.by:
					_landings[i].silent = _landings[i].silent or e.target == my_id # 自分が受けた分は HURT が鳴る
					_landings[i].sound = SoundCue.Name.IMPACT_HEAD if e.head else SoundCue.Name.IMPACT_BODY
					break
			if mine and not _hit_rung: # 合図は、何人に当たっても1回の射撃に1つ
				_hit_rung = true
				var cue: SoundCue = SoundCue.new(SoundCue.Name.HIT)
				cue.head = e.head
				_sounds.play(cue)
		GameEvent.Kind.KILL when mine:
			var kill: SoundCue = SoundCue.new(SoundCue.Name.CLONE_KILL if e.target_clone else SoundCue.Name.KILL)
			kill.stage = stage
			kill.bounty = e.bounty
			_sounds.play(kill)
		GameEvent.Kind.ABSORB when mine:
			_sounds.play_name(SoundCue.Name.ABSORB)
		GameEvent.Kind.ABSORB:
			_sounds.play(_heard(SoundCue.new(SoundCue.Name.ABSORB, e.from), PackedFloat64Array([e.from[0], e.from[1] + 0.5, e.from[2]])))
		GameEvent.Kind.SCAN when e.accepted:
			_sounds.play_name(SoundCue.Name.SCAN)
		GameEvent.Kind.SCANNED:
			_sounds.play_name(SoundCue.Name.SCANNED)


## 着弾の音を鳴らす。命中の知らせは射撃のすぐ後に続けて届くので、まとめて届いた知らせを全部渡し終えてから呼ぶ。
func settle() -> void:
	for hit: Landing in _landings:
		if not hit.silent:
			_sounds.play(_heard(SoundCue.new(hit.sound, hit.at), hit.at))
	_landings.clear()


## 自分の射撃。撃った瞬間に、判定を待たずに鳴らす。
func own_shot(scoped: bool, shotgun: bool = false) -> void:
	var sound: SoundCue.Name = _shot_name(scoped, shotgun)
	var cue: SoundCue = _underfoot(sound) if _me != null else SoundCue.new(sound)
	cue.skin = _my_skin
	_sounds.play(cue)


static func _shot_name(scoped: bool, shotgun: bool) -> SoundCue.Name:
	return SoundCue.Name.SHOTGUN if shotgun else SoundCue.Name.HEAVY_SHOT if scoped else SoundCue.Name.SHOT


static func _distance(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	return sqrt((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2)


## 離れた所で鳴る音に、聞く人との間に壁や床があるかを添える。through は、音の出どころのうち見る所。
func _heard(cue: SoundCue, through: PackedFloat64Array) -> SoundCue:
	if _me == null:
		return cue
	var way: PackedFloat64Array = PackedFloat64Array([through[0] - _me.ear[0], through[1] - _me.ear[1], through[2] - _me.ear[2]])
	var far: float = _distance(_me.ear, through)
	if far < 0.5:
		return cue
	for i: int in 3:
		way[i] /= far
	cue.blocked = BodyPhysics.ray_map(_me.ear, way) < far - 0.1 # 着弾は壁の表面なので、少し手前までを見る
	return cue


## 自分の動き。体を1回進めるたびに呼ぶ。
func own(play: Play, dt: float) -> void:
	var body: PlayerBody = play.body
	var last: Me = _me
	var me: Me = Me.new()
	me.x = body.x
	me.y = body.y
	me.z = body.z
	me.ear = PackedFloat64Array([body.x, body.eye_height(), body.z])
	me.vy = body.vy
	me.on_ground = body.on_ground
	me.crouch = body.crouch
	me.sliding = body.sliding
	me.blink_wait = body.blink_wait
	me.life = play.life
	me.alive = play.alive
	me.hp = play.hp
	me.scoping = play.controls.scoping
	me.skill_wait = play.skill_wait
	me.resting = play.resting
	me.hooked = not body.hook.is_empty()
	me.shield = play.shield_left
	me.boost = body.boost_left > 0.0
	me.warp = body.warp
	_me = me
	if last != null and me.resting != last.resting:
		_sounds.play_name(SoundCue.Name.ROUND_END if me.resting else SoundCue.Name.ROUND_START)
	if me.life > 0 and (last == null or me.life != last.life):
		_end_slide()
		_old_full = 0
		_sounds.play_name(SoundCue.Name.RESPAWN)
		return
	if last == null:
		return
	if last.skill_wait > 0.0 and me.skill_wait == 0.0:
		_sounds.play_name(SoundCue.Name.SCAN_READY)
	if not me.alive:
		if last.alive:
			_end_slide()
			_sounds.play_name(SoundCue.Name.DEATH)
		return
	if _hurt(last, me):
		var hurt: SoundCue = SoundCue.new(SoundCue.Name.HURT)
		hurt.amount = last.hp - me.hp
		_sounds.play(hurt)
	if me.scoping != last.scoping:
		var scope: SoundCue = SoundCue.new(SoundCue.Name.SCOPE)
		scope.out = not me.scoping
		_sounds.play(scope)
	_own_motion(last, me, dt)


## 撃たれて体力が減ったか。体力の上限が変わり、割合を保って減っただけなら違う。
## 参加者には、上限が先に、合わせ直した体力が後から届く。
func _hurt(last: Me, me: Me) -> bool:
	if me.full != last.full and _old_full == 0:
		_old_full = last.full
	if me.hp == last.hp:
		return false
	var fitted: bool = _old_full != 0 and absi(me.hp - maxi(1, roundi(float(last.hp) * me.full / _old_full))) <= 1
	_old_full = 0
	return me.hp < last.hp and not fitted


func _own_motion(last: Me, me: Me, dt: float) -> void:
	for sound: SoundCue.Name in _started(last, me):
		_sounds.play_name(sound)
	if me.warp > last.warp:
		_sounds.play_name(SoundCue.Name.SWAP)
		_end_slide()
		return
	if last.on_ground and not me.on_ground and me.vy > 0.0:
		_sounds.play(_underfoot(SoundCue.Name.JUMP))
	if me.blink_wait > last.blink_wait:
		_sounds.play_name(SoundCue.Name.BLINK)
	elif last.blink_wait > 0.0 and me.blink_wait == 0.0:
		_sounds.play_name(SoundCue.Name.BLINK_READY)
	if not last.on_ground and me.on_ground and last.vy < -2.0:
		var land: SoundCue = _underfoot(SoundCue.Name.LAND)
		land.strength = landing(-last.vy, me.crouch)
		_sounds.play(land)
	if me.sliding and not last.sliding:
		_slide = _sounds.play(_underfoot(SoundCue.Name.SLIDE))
	elif not me.sliding and last.sliding:
		_end_slide()
	elif not me.sliding and me.crouch > 0.0 and last.crouch == 0.0:
		_sounds.play_name(SoundCue.Name.CROUCH)
	elif me.crouch < 1.0 and last.crouch == 1.0:
		var rise: SoundCue = SoundCue.new(SoundCue.Name.CROUCH)
		rise.up = true
		_sounds.play(rise)
	if me.on_ground and not me.sliding:
		var step: SoundCue = _my_steps.add(sqrt((me.x - last.x) ** 2 + (me.z - last.z) ** 2), dt, me.crouch)
		if step != null:
			_sounds.play(step.on(_underfoot(step.name)))


## 前と今の様子の違いから、始まったスキルの音。last と now は Me か Other。
static func _started(last: RefCounted, now: RefCounted) -> Array[SoundCue.Name]:
	var made: Array[SoundCue.Name] = []
	if now.hooked != last.hooked:
		made.append(SoundCue.Name.GRAPPLE if now.hooked else SoundCue.Name.GRAPPLE_OFF)
	if now.shield > 0.0 and last.shield <= 0.0:
		made.append(SoundCue.Name.SHIELD)
	if now.boost and not last.boost:
		made.append(SoundCue.Name.BOOST)
	return made


## 自分の足元で鳴る音。
func _underfoot(sound: SoundCue.Name) -> SoundCue:
	var footing: Footing = Footing.at(_me.x, _me.y, _me.z)
	var cue: SoundCue = SoundCue.new(sound)
	cue.skin = _my_skin
	cue.floor_kind = footing.kind
	cue.indoor = footing.indoor
	return cue


func _end_slide() -> void:
	if _slide != null:
		_slide.stop()
	_slide = null


## 相手の足元で鳴る音。位置・床・聞こえ方を調べて添える。
func from(sound: SoundCue.Name, p: Snapshot.PlayerView) -> SoundCue:
	var footing: Footing = Footing.at(p.x, p.y, p.z)
	var cue: SoundCue = SoundCue.new(sound, _feet(p))
	cue.skin = p.skin
	cue.floor_kind = footing.kind
	cue.indoor = footing.indoor
	if _me == null:
		return cue
	_heard(cue, PackedFloat64Array([p.x, p.y + 0.9, p.z])) # 足元は低い箱でも隠れるので、壁や床に遮られているかは腰の高さで見る
	var rise: float = p.y - _me.y
	cue.level = int(signf(rise)) if absf(rise) > STOREY else 0
	return cue


static func _feet(p: Snapshot.PlayerView) -> PackedFloat64Array:
	return PackedFloat64Array([p.x, p.y + 0.2, p.z])


## 相手の動き。画面に映した位置から読むので、見た目と音がずれない。now は秒。
func others(players: Array[Snapshot.PlayerView], my_id: int, now: float) -> void:
	var gone: Array[int] = _others.keys()
	for p: Snapshot.PlayerView in players:
		if p.id == my_id or not p.alive:
			continue
		gone.erase(p.id)
		_other(p, now)
	for id: int in gone:
		_end_slide_of(_others[id])
		_others.erase(id)
	_looked = true


func _other(p: Snapshot.PlayerView, now: float) -> void:
	var last: Other = _others.get(p.id)
	var dt: float = now - last.now if last != null else 0.0
	if last != null and dt <= 0.0:
		return
	var flat: float = sqrt((p.x - last.x) ** 2 + (p.z - last.z) ** 2) if last != null else 0.0
	var rise: float = p.y - last.y if last != null else 0.0
	if last != null and last.life == p.life and last.warp != p.warp: # 入れ替えで飛んできた。動いて来たのではないので、足音などは鳴らさない
		_sounds.play(_heard(SoundCue.new(SoundCue.Name.SWAP, _feet(p)), PackedFloat64Array([p.x, p.y + 0.9, p.z])))
		_end_slide_of(last)
		var moved: Other = Other.new()
		moved.life = p.life
		_remember(moved, p, now)
		moved.sliding = false
		_others[p.id] = moved
		return
	# 復活や、通信が途切れた後の飛び移りは、動きとして扱わない
	if last == null or last.life != p.life or sqrt(flat * flat + rise * rise) > 2.5:
		if last != null:
			_end_slide_of(last)
		var fresh: Other = Other.new()
		fresh.life = p.life
		_remember(fresh, p, now)
		fresh.sliding = false # 滑っている途中で見つけたときも、次の更新で鳴らす
		_others[p.id] = fresh
		if _looked and (last == null or last.life != p.life):
			_sounds.play(from(SoundCue.Name.APPEAR, p))
		return
	var using: Other = Other.new()
	_remember_skills(using, p)
	for sound: SoundCue.Name in _started(last, using):
		_sounds.play(_heard(SoundCue.new(sound, _feet(p)), PackedFloat64Array([p.x, p.y + 0.9, p.z])))
	var gap: float = Footing.at(p.x, p.y, p.z).height
	last.flung = not p.hook.is_empty() or (last.flung and gap > 0.15)
	if not last.air and gap > 0.5:
		last.air = true
		last.fall = 0.0
		if rise / dt > 2.0:
			_sounds.play(from(SoundCue.Name.JUMP, p))
	elif last.air and gap < 0.15:
		last.air = false
		if last.fall > 2.0:
			var land: SoundCue = from(SoundCue.Name.LAND, p)
			land.strength = landing(last.fall, p.crouch)
			_sounds.play(land)
	if last.air:
		last.fall = maxf(last.fall, -rise / dt)

	# ブリンクの知らせは届かないので、続けて走りより速く動いたことで見分ける。高い所から落ちるときも速いので、下向きは数えない
	if sqrt(flat * flat + maxf(0.0, rise) ** 2) / dt > 16.0 and not last.flung:
		if last.rush < 0.04 and last.rush + dt >= 0.04:
			_sounds.play(SoundCue.new(SoundCue.Name.BLINK, _feet(p)))
		last.rush += dt
	else:
		last.rush = 0.0

	if p.sliding:
		# 遠くで滑り始めたときは鳴らないので、範囲に入るまで頼み直し、入ったところから残りの時間を鳴らす
		last.slid = last.slid + dt if last.sliding else 0.0
		if last.slide == null:
			var slide: SoundCue = from(SoundCue.Name.SLIDE, p)
			slide.elapsed = last.slid
			last.slide = _sounds.play(slide)
	elif last.sliding:
		_end_slide_of(last)
	elif p.crouch > 0.0 and last.crouch == 0.0:
		_sounds.play(from(SoundCue.Name.CROUCH, p))
	elif p.crouch < 1.0 and last.crouch == 1.0:
		var stand: SoundCue = from(SoundCue.Name.CROUCH, p)
		stand.up = true
		_sounds.play(stand)
	if last.slide != null:
		last.slide.move(_feet(p))
	if not last.air and not p.sliding:
		var step: SoundCue = last.steps.add(flat, dt, p.crouch)
		if step != null:
			_sounds.play(step.on(from(step.name, p)))
	_remember(last, p, now)


static func _remember(last: Other, p: Snapshot.PlayerView, now: float) -> void:
	last.x = p.x
	last.y = p.y
	last.z = p.z
	last.crouch = p.crouch
	last.sliding = p.sliding
	last.now = now
	_remember_skills(last, p)


static func _remember_skills(last: Other, p: Snapshot.PlayerView) -> void:
	last.hooked = not p.hook.is_empty()
	last.shield = p.shield
	last.boost = p.boost
	last.warp = p.warp


static func _end_slide_of(last: Other) -> void:
	if last.slide != null:
		last.slide.stop()
	last.slide = null

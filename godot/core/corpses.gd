class_name Corpses
extends RefCounted
## その場に残っている体の全部。置く・落ちる・消える・吸収されるは、ここだけで決める。
## 吸収できるのは、生きている人とボットならだれでも(倒した人、ほかの人、復活した本人、分身の持ち主)。分身はできない。
## 体力も弾も満タンで、スキルの待ち時間もない人が触れても、戻るものがないので体は残る。
## スキル・ブリンク・スライディングの待ち時間は、吸収の出来事を受けて GameWorld が消す。

## いちどに残す数。知らせが大きくなりすぎないよう、超えたら古いものから消す
const LIMIT: int = 16
## 体を吸収できるか。変えるのは RoomRules だけ
static var ABSORBED: bool = true

var all: Array[Corpse] = []
var _next_id: int = 1


## headless は、頭を撃たれて倒されたか。
func leave(player: Fighter, headless: bool = false) -> void:
	var corpse: Corpse = Corpse.of(player)
	corpse.headless = headless
	corpse.id = _next_id
	_next_id += 1
	all.append(corpse)
	if all.size() > LIMIT:
		all.pop_front()


func clear() -> void:
	all.clear()


func find(id: int) -> Corpse:
	for corpse: Corpse in all:
		if corpse.id == id:
			return corpse
	return null


## dt 秒進め、吸収された分の出来事を返す。time は試合の時刻で、スキルの待ち時間が残っているかを見る(渡さなければ、残っていないものとする)。1つの体は、いちばん近い1人だけが吸収する。
func update(dt: float, players: Array, time: float = INF) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
	var fed: Dictionary[Fighter, bool] = {} # この更新で吸収した人。スキルの待ち時間はもう消えるので、次の体を吸収する理由にしない
	for corpse: Corpse in all.duplicate():
		corpse.left -= dt
		corpse.age += dt
		if corpse.left <= 0.0:
			all.erase(corpse)
			continue
		if not corpse.on_ground:
			BodyPhysics.step_body(corpse, 0.0, 0.0, false, dt)
		if not corpse.is_ready():
			continue
		var taker: Fighter = null
		for p: Fighter in players:
			if can_absorb(p, INF if fed.has(p) else time) and corpse.touches(p) and (taker == null or corpse.distance_to(p) < corpse.distance_to(taker)):
				taker = p
		if taker != null:
			all.erase(corpse)
			fed[taker] = true
			events.append(_absorb(taker, corpse))
	return events


## 人のブリンクとスライディングの待ち時間は本人の画面だけが知っているので、ここでは見ない。
static func can_absorb(player: Fighter, time: float) -> bool:
	if not ABSORBED or not player.alive or player.owner != 0:
		return false
	var needs_ammo: bool = player.weapon.ammo < Rules.MAGAZINE and player.fills_owed == 0
	return player.hp < Rules.MAX_HP or needs_ammo or player.skill_ready_at > time


static func _absorb(taker: Fighter, corpse: Corpse) -> GameEvent:
	var event: GameEvent = GameEvent.new(GameEvent.Kind.ABSORB)
	event.by = taker.id
	event.corpse = corpse.id
	event.from = PackedFloat64Array([corpse.x, corpse.y, corpse.z])
	event.healed = mini(Corpse.HEAL, Rules.MAX_HP - taker.hp)
	taker.hp += event.healed
	if taker.bot:
		taker.weapon.fill()
	else: # 人の弾は本人の画面でも数えているので、本人が知らせを受けて込めた所(GameWorld.refill)で満タンにする
		taker.fills_owed += 1
	return event


## 決まりの数値が変わったとき、残りの秒を新しい長さまでにする。
func fit_rules() -> void:
	for corpse: Corpse in all:
		corpse.left = minf(corpse.left, Corpse.SECONDS)

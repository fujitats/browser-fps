class_name Corpses
extends RefCounted
## その場に残っている体の全部。置く・落ちる・消える・吸収されるは、ここだけで決める。
## 吸収できるのは、生きている人とボットならだれでも(倒した人、ほかの人、復活した本人、分身の持ち主)。分身はできない。
## 体力も弾も満タンの人が触れても、戻るものがないので体は残る。

## いちどに残す数。知らせが大きくなりすぎないよう、超えたら古いものから消す
const LIMIT: int = 16

var all: Array[Corpse] = []
var _next_id: int = 1


func leave(player: Fighter) -> void:
	var corpse: Corpse = Corpse.of(player)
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


## dt 秒進め、吸収された分の出来事を返す。1つの体は、いちばん近い1人だけが吸収する。
func update(dt: float, players: Array) -> Array[GameEvent]:
	var events: Array[GameEvent] = []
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
			if can_absorb(p) and corpse.touches(p) and (taker == null or corpse.distance_to(p) < corpse.distance_to(taker)):
				taker = p
		if taker != null:
			all.erase(corpse)
			events.append(_absorb(taker, corpse))
	return events


static func can_absorb(player: Fighter) -> bool:
	return player.alive and player.owner == 0 and (player.hp < Rules.MAX_HP or (player.weapon.ammo < Rules.MAGAZINE and player.fills_owed == 0))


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

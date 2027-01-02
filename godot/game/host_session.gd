class_name HostSession
extends SoloSession
## 部屋を作った人の試合。1人遊びと同じ試合をここで動かし、参加者の操作を受け取って、結果を全員に配る。

const GUEST_TIMEOUT: float = 8.0
## 断る知らせが届いてから切るまでの秒
const REFUSE_DELAY: float = 1.0
## 決まりの数値を変えて配る間隔(秒)。つまみを動かしている間に、送りすぎないようにする
const RULES_INTERVAL: float = 0.1
## 一覧に出している部屋のようすを、知らせ直す間隔(秒)
const CARD_INTERVAL: float = 2.0


class Guest extends RefCounted:
	## 試合の中の番号。0 なら、まだ名乗っていない
	var id: int = 0
	var silent: float = 0.0


## 開いている部屋の一覧に出すか。出さなければ、招待された人だけが入れる。open() の前に決める
var listed: bool = false
var _since_card: float = CARD_INTERVAL
var _told_humans: int = 0
var _network: Network
var _guests: Dictionary[int, Guest] = {}
## 次に変える数値と、それがあるか
var _next_rules: Dictionary = {}
var _rules_waiting: bool = false
var _since_rules: float = RULES_INTERVAL


func _init(name: String, bots: int, network: Network, random: RandomSource = null, first_map: int = Arena.FIRST) -> void:
	super(name, bots, random, first_map)
	_network = network
	_network.opened.connect(_on_opened)
	_network.failed.connect(failed.emit)
	_network.joined.connect(_on_joined)
	_network.received.connect(_on_received)
	_network.closed.connect(_drop)
	_network.status_changed.connect(status_changed.emit)
	_network.listing_changed.connect(listing_changed.emit)


func open() -> void:
	_network.host(Wire.BYE)


func wait(_dt: float) -> void:
	_network.poll()


func tick(dt: float) -> void:
	_network.poll()
	for link: int in _guests.keys():
		_guests[link].silent += dt
		if _guests[link].silent > GUEST_TIMEOUT:
			_network.close_link(link)
			_drop(link)
	_since_rules += dt
	if _rules_waiting and _since_rules >= RULES_INTERVAL:
		_use_next_rules()
	super(dt)
	_advertise(dt)


## 一覧を見ている人に、部屋のようすを知らせる。人の出入りは、すぐに知らせる。
func _advertise(dt: float) -> void:
	_since_card += dt
	if not listed or (_since_card < CARD_INTERVAL and _told_humans == _world.human_count()):
		return
	_since_card = 0.0
	_told_humans = _world.human_count()
	_network.advertise(Wire.card(code, _world.players[my_id].name, _told_humans, _world.map, _world.clock, SkinLook.of(_world.players[my_id]), room))


## 続けて変えたときは、間の数値を飛ばす。ここの試合にだけ先に効かせると、途中の数値で減った弾などが参加者とずれるので、
## 試合に効かせるのと配るのを、いつも同時にする。
func change_rules(values: Dictionary) -> void:
	_next_rules = values
	_rules_waiting = true
	if _since_rules >= RULES_INTERVAL:
		_use_next_rules()


## 全員に、すぐに送る。一覧を見ている人にも、待たずに知らせる。
func set_room(next: RoomRules) -> void:
	super(next)
	_since_card = CARD_INTERVAL
	for link: int in _guests:
		if _guests[link].id != 0:
			_network.send(link, Wire.room(room))


func _bots_in_rules() -> int:
	return Rules.ROOM_BOTS


func _use_next_rules() -> void:
	_rules_waiting = false
	_since_rules = 0.0
	super.change_rules(_next_rules)
	for link: int in _guests:
		if _guests[link].id != 0:
			_network.send(link, Wire.rules(Tuning.changed()))


func leave() -> void:
	_network.leave()


func _on_opened(p_code: String) -> void:
	code = p_code
	entered.emit()


func _on_joined(link: int) -> void:
	_guests[link] = Guest.new()


func _on_received(link: int, raw: Dictionary) -> void:
	var guest: Guest = _guests.get(link)
	var m: Wire.GuestMessage = Wire.parse_guest(raw)
	if guest == null or m == null:
		return
	guest.silent = 0.0
	if m.type == "hello":
		if guest.id == 0:
			_welcome(link, guest, m)
	elif guest.id != 0:
		match m.type:
			"state":
				_world.move(guest.id, m.pose)
			"fire":
				_world.shoot_from(guest.id, m.pose, m.view_time, m.scoped, m.shotgun)
			"reload":
				_world.reload(guest.id, m.life)
			"refill":
				_world.refill(guest.id, m.life)
			"unguard":
				_world.drop_guard(guest.id, m.life)
			"respawn":
				_world.respawn(guest.id, m.life)
			"scan":
				_world.scan_from(guest.id, m.pose)
			"skill":
				_world.use_skill(guest.id, m.pose, m.skill, m.target, m.ask)
			"vote":
				_world.vote(guest.id, m.map)


func _welcome(link: int, guest: Guest, m: Wire.GuestMessage) -> void:
	var wrong: bool = m.version != Wire.VERSION
	if wrong or _world.human_count() >= Rules.MAX_HUMANS:
		_guests.erase(link)
		_network.send(link, Wire.WRONG_VERSION if wrong else Wire.FULL)
		_network.close_link(link, REFUSE_DELAY)
		return
	var player: Fighter = _world.add(m.name)
	_world.wear(player.id, m.skin)
	guest.id = player.id
	_network.send(link, Wire.pack(Wire.welcome(player.id, _world.snapshot(), Tuning.changed(), room)))
	_announce(GameEvent.Kind.JOINED, player)


func _drop(link: int) -> void:
	var guest: Guest = _guests.get(link)
	_guests.erase(link)
	if guest == null or guest.id == 0:
		return
	var player: Fighter = _world.players[guest.id]
	_world.remove(guest.id)
	_announce(GameEvent.Kind.LEFT, player)


func _announce(kind: GameEvent.Kind, player: Fighter) -> void:
	var event: GameEvent = GameEvent.new(kind)
	event.name = player.name
	event.by_look = SkinLook.of(player)
	for link: int in _guests:
		if _guests[link].id != 0:
			_network.send(link, Wire.single_event(event))
	event_happened.emit(event)


## 1人だけに届ける知らせ。ほかの参加者には送らない。混雑で捨てられる試合のようすにも載せない。
func _tell(event: GameEvent) -> void:
	super(event)
	for link: int in _guests:
		if _guests[link].id == event.only:
			_network.send(link, Wire.single_event(event))


func _publish(snapshot: Snapshot, events: Array[GameEvent]) -> void:
	var message: Dictionary = {} if _guests.is_empty() else Wire.pack(Wire.state_of_match(snapshot, events))
	for link: int in _guests:
		var id: int = _guests[link].id
		if id != 0:
			# 自分が受けたダメージは、撃たれた向きを出せるように、吸収したことは、弾を込められるように、混んでいても届ける
			_network.send(link, message, events.any(func(e: GameEvent) -> bool:
				return (e.kind == GameEvent.Kind.HIT and e.target == id) or (e.kind == GameEvent.Kind.ABSORB and e.by == id)))
	super(snapshot, events)

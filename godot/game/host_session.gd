class_name HostSession
extends SoloSession
## 部屋を作った人の試合。1人遊びと同じ試合をここで動かし、参加者の操作を受け取って、結果を全員に配る。JS 版 js/session.js の createHostSession と同じ。

const GUEST_TIMEOUT: float = 8.0
## 断る知らせが届いてから切るまでの秒
const REFUSE_DELAY: float = 1.0


class Guest extends RefCounted:
	## 試合の中の番号。0 なら、まだ名乗っていない
	var id: int = 0
	var silent: float = 0.0
	## 圧縮した知らせ(Parcel)を読めるか。JS 版の人は読めない
	var can_unpack: bool = false


var _network: Network
var _guests: Dictionary[int, Guest] = {}


func _init(name: String, bots: int, network: Network, random: RandomSource = null) -> void:
	super(name, bots, random)
	_network = network
	_network.opened.connect(_on_opened)
	_network.failed.connect(failed.emit)
	_network.joined.connect(_on_joined)
	_network.received.connect(_on_received)
	_network.closed.connect(_drop)
	_network.status_changed.connect(status_changed.emit)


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
	super(dt)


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
				_world.shoot_from(guest.id, m.pose, m.view_time, m.scoped)
			"reload":
				_world.reload(guest.id, m.life)
			"unguard":
				_world.drop_guard(guest.id, m.life)
			"respawn":
				_world.respawn(guest.id, m.life)
			"scan":
				_world.scan_from(guest.id, m.pose)


func _welcome(link: int, guest: Guest, m: Wire.GuestMessage) -> void:
	var wrong: bool = m.version != Wire.VERSION
	if wrong or _world.human_count() >= Rules.MAX_HUMANS:
		_guests.erase(link)
		_network.send(link, Wire.WRONG_VERSION if wrong else Wire.FULL)
		_network.close_link(link, REFUSE_DELAY)
		return
	var player: Fighter = _world.add(m.name)
	guest.id = player.id
	guest.can_unpack = m.can_unpack
	var snapshot: Snapshot = _world.snapshot()
	_network.send(link, Parcel.fit(Wire.welcome(player.id, snapshot), snapshot, player.id, guest.can_unpack))
	_announce(GameEvent.Kind.JOINED, player.name)


func _drop(link: int) -> void:
	var guest: Guest = _guests.get(link)
	_guests.erase(link)
	if guest == null or guest.id == 0:
		return
	var name: String = _world.players[guest.id].name
	_world.remove(guest.id)
	_announce(GameEvent.Kind.LEFT, name)


func _announce(kind: GameEvent.Kind, name: String) -> void:
	var event: GameEvent = GameEvent.new(kind)
	event.name = name
	for link: int in _guests:
		if _guests[link].id != 0:
			_network.send(link, Wire.single_event(event))
	event_happened.emit(event)


## 1人だけに届ける知らせ。ほかの参加者には送らない。混雑で捨てられる試合のようすにも載せない。
func _tell(event: GameEvent) -> void:
	super(event)
	for link: int in _guests:
		if _guests[link].id == event.only:
			var message: Dictionary = Wire.single_event(event)
			_network.send(link, Parcel.pack(message, "event") if _guests[link].can_unpack else message)


func _publish(snapshot: Snapshot, events: Array[GameEvent]) -> void:
	var message: Dictionary = {} if _guests.is_empty() else Wire.state_of_match(snapshot, events)
	var shared: Dictionary[bool, Dictionary] = {} # 全員を入れて収まる形は、同じ版の参加者に同じものを送る
	for link: int in _guests:
		var guest: Guest = _guests[link]
		if guest.id == 0:
			continue
		if not shared.has(guest.can_unpack):
			var whole: Dictionary = Parcel.pack(message, "snapshot") if guest.can_unpack else message
			shared[guest.can_unpack] = whole if Parcel.size_of(whole) <= Parcel.LIMIT else {}
		# 自分が受けたダメージは、撃たれた向きを出せるように、混んでいても届ける
		var keep: bool = events.any(func(e: GameEvent) -> bool: return e.kind == GameEvent.Kind.HIT and e.target == guest.id)
		if not shared[guest.can_unpack].is_empty():
			_network.send(link, shared[guest.can_unpack], keep)
			continue
		# 収まらないときは、出来事を1つずつ分けて送る。それでも収まらなければ、遠くの分身を除く
		_network.send(link, Parcel.fit(message.merged({"events": []}, true), snapshot, guest.id, guest.can_unpack), keep)
		for event: GameEvent in events:
			_network.send(link, Wire.single_event(event))
	super(snapshot, events)

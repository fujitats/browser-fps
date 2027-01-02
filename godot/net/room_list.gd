class_name RoomList
extends RefCounted
## 開いている部屋の一覧。見ている間、部屋から届くようすで新しくし、閉じた部屋と返事のない部屋は消す。

## 部屋からの知らせがこの秒数なければ、もうないものとする。部屋は HostSession.CARD_INTERVAL ごとに知らせる
const SILENT_LIMIT: float = 10.0
## つながらなかったとき、やり直すまでの秒
const RETRY: float = 10.0

## 部屋とのつながりの番号ごとの、いちばん新しいようす。見つけた順に並ぶ
var cards: Dictionary[int, RoomCard] = {}
## まだ一度も、一通り探し終えていないか
var searching: bool = true
## 探せない理由。探せていれば空
var problem: String = ""
## 部屋はあるのに、この回線からはつながらなかった数
var missed: int = 0
var _network: Network
var _silent: Dictionary[int, float] = {}
var _retry: float = 0.0


func _init(network: Network) -> void:
	_network = network
	_network.joined.connect(func(link: int) -> void: _silent[link] = 0.0)
	_network.received.connect(_on_received)
	_network.closed.connect(_forget)
	_network.failed.connect(_on_failed)
	_network.searched.connect(_on_searched)
	_network.watch()


func close() -> void:
	_network.leave()


func update(dt: float) -> void:
	_network.poll()
	for link: int in _silent.keys():
		_silent[link] += dt
		if _silent[link] > SILENT_LIMIT:
			_network.close_link(link)
			_forget(link)
	for card: RoomCard in cards.values():
		card.left = maxf(0.0, card.left - dt) # 次の知らせが届くまでも、残り時間を進める
	if _retry > 0.0:
		_retry -= dt
		if _retry <= 0.0:
			_network.watch()


func _on_received(link: int, raw: Dictionary) -> void:
	var card: RoomCard = Wire.to_card(raw)
	if card == null or not _silent.has(link):
		return
	_silent[link] = 0.0
	cards[link] = card
	problem = ""


func _forget(link: int) -> void:
	_silent.erase(link)
	cards.erase(link)


func _on_failed(message: String) -> void:
	problem = message
	_retry = RETRY


func _on_searched(p_missed: int) -> void:
	searching = false
	missed = p_missed
	problem = ""

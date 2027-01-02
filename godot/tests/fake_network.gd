class_name FakeNetwork
extends Network
## ブラウザを使わない通信。同じ rooms を渡したものどうしがつながる。知らせは JSON を通すので、本物と同じ形で届く。

const CODE: String = "ABC234"
## 本物の通信の部品(PeerJS)が1回に送れない大きさ(バイト)。送ろうとすると、godot/web/peer.js がその接続を切る
const TOO_BIG: int = 16300

var rooms: Dictionary
## host で作る部屋の招待コード
var own_code: String = CODE
## 一覧に出しているようすと、それを知らせた回数。空なら出していない
var card: Dictionary = {}
var told: int = 0
## true なら、一覧に出す場所が空いていない
var board_full: bool = false
## 一覧を見るとき、部屋はあるのにつながらない数
var missed: int = 0
## 送った知らせ。[相手, 知らせ, 捨てないか, 送ったバイト数]
var sent: Array[Array] = []
## true の間は、届くはずのものが届かない
var silent: bool = false
var _links: Dictionary[int, FakeNetwork] = {}
var _queue: Array[Callable] = []
var _farewell: Dictionary = {}
## 一覧を見ている間の、見つけた部屋と、受け取った知らせの回数
var _watching: bool = false
var _seen: Dictionary[FakeNetwork, int] = {}
var _told_by: Dictionary[FakeNetwork, int] = {}


func _init(p_rooms: Dictionary) -> void:
	rooms = p_rooms


func host(farewell: Dictionary) -> void:
	_farewell = farewell
	rooms[own_code] = self
	_queue.append(opened.emit.bind(own_code))


func advertise(p_card: Dictionary) -> void:
	if card.is_empty():
		_queue.append(listing_changed.emit.bind(not board_full))
	if not board_full:
		card = JSON.parse_string(JSON.stringify(p_card))
		told += 1


func watch() -> void:
	_watching = true


## 見つけた部屋とのつながりの番号は、見つけた順に1から付ける。
func _look() -> void:
	for room: FakeNetwork in rooms.values():
		if room.card.is_empty():
			continue
		if not _seen.has(room):
			_seen[room] = _seen.size() + 1
			joined.emit(_seen[room])
		if _told_by.get(room, 0) != room.told:
			_told_by[room] = room.told
			received.emit(_seen[room], room.card)
	for room: FakeNetwork in _told_by.keys():
		if room.card.is_empty():
			_told_by.erase(room)
			closed.emit(_seen[room])
	searched.emit(missed)


func join(code: String) -> void:
	if not rooms.has(code):
		_queue.append(failed.emit.bind("部屋が見つかりません。"))
		return
	var other: FakeNetwork = rooms[code]
	var link: int = other._links.size() + 1
	other._links[link] = self
	_links[link] = other # 番号は、どちらから見ても同じにする
	other._queue.append(other.joined.emit.bind(link))
	_queue.append(joined.emit.bind(link))


func send(link: int, message: Dictionary, keep: bool = false) -> void:
	var text: String = JSON.stringify(message)
	var size: int = text.to_utf8_buffer().size()
	sent.append([link, message, keep, size])
	if _links.has(link):
		if size >= TOO_BIG:
			_queue.append(closed.emit.bind(link))
			close_link(link)
			return
		_links[link]._queue.append(_links[link].received.emit.bind(link, JSON.parse_string(text)))


func close_link(link: int, _after_seconds: float = 0.0) -> void:
	if _links.has(link):
		_links[link]._queue.append(_links[link].closed.emit.bind(link))
	_links.erase(link)


func leave() -> void:
	_watching = false
	_seen.clear()
	_told_by.clear()
	card = {}
	for link: int in _links.keys():
		if not _farewell.is_empty():
			send(link, _farewell)
		close_link(link)
	_queue.clear()


func poll() -> void:
	if silent:
		return
	var due: Array[Callable] = _queue
	_queue = []
	for event: Callable in due:
		event.call()
	if _watching:
		_look()


## link の相手に送った知らせのうち、type が同じもの。
func sent_to(link: int, type: String) -> Array:
	return sent.filter(func(row: Array) -> bool: return row[0] == link and row[1].type == type)

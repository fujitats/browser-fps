class_name FakeNetwork
extends Network
## ブラウザを使わない通信。同じ rooms を渡したものどうしがつながる。知らせは JSON を通すので、本物と同じ形で届く。

const CODE: String = "ABC234"
## 本物の通信の部品(PeerJS)が1回に送れない大きさ(バイト)。送ろうとすると、godot/web/peer.js がその接続を切る
const TOO_BIG: int = 16300

var rooms: Dictionary
## 送った知らせ。[相手, 知らせ, 捨てないか, 送ったバイト数]
var sent: Array[Array] = []
## true の間は、届くはずのものが届かない
var silent: bool = false
var _links: Dictionary[int, FakeNetwork] = {}
var _queue: Array[Callable] = []
var _farewell: Dictionary = {}


func _init(p_rooms: Dictionary) -> void:
	rooms = p_rooms


func host(farewell: Dictionary) -> void:
	_farewell = farewell
	rooms[CODE] = self
	_queue.append(opened.emit.bind(CODE))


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


## link の相手に送った知らせのうち、type が同じもの。
func sent_to(link: int, type: String) -> Array:
	return sent.filter(func(row: Array) -> bool: return row[0] == link and row[1].type == type)

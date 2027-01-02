class_name BrowserNetwork
extends Network
## ブラウザの中の通信(godot/web/net.js)を使う。接続の部品は godot/web/peer.js。

const UNAVAILABLE: String = "通信の部品を読み込めませんでした。通信状態を確認してください。"

var _net: JavaScriptObject = null
var _missing: bool = false


func _init() -> void:
	if OS.has_feature("web"):
		_net = JavaScriptBridge.get_interface("blockArenaNet")


func host(farewell: Dictionary) -> void:
	if _net == null:
		_missing = true
	else:
		_net.host(JSON.stringify(farewell))


func join(code: String) -> void:
	if _net == null:
		_missing = true
	else:
		_net.join(code)


func advertise(card: Dictionary) -> void:
	if _net != null:
		_net.advertise(JSON.stringify(card))


func watch() -> void:
	if _net == null:
		_missing = true
	else:
		_net.watch()


func send(link: int, message: Dictionary, keep: bool = false) -> void:
	if _net != null:
		_net.send(link, JSON.stringify(message), keep)


func close_link(link: int, after_seconds: float = 0.0) -> void:
	if _net != null:
		_net.close(link, after_seconds * 1000.0)


func leave() -> void:
	if _net != null:
		_net.leave()


func poll() -> void:
	if _missing:
		_missing = false
		failed.emit(UNAVAILABLE)
	if _net == null:
		return
	var text: String = str(_net.take())
	if text.is_empty():
		return
	for event: Array in JSON.parse_string(text):
		match event[0]:
			"opened":
				opened.emit(event[1])
			"failed":
				failed.emit(event[1])
			"joined":
				joined.emit(int(event[1]))
			"message":
				if event[2] is Dictionary: # それ以外は、このゲームの知らせではない
					received.emit(int(event[1]), event[2])
			"closed":
				closed.emit(int(event[1]))
			"status":
				status_changed.emit(event[1])
			"listed":
				listing_changed.emit(event[1])
			"searched":
				searched.emit(int(event[1]))

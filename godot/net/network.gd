class_name Network
extends RefCounted
## 部屋の人どうしをつなぐ通信の口。何を送るかは知らない。ブラウザでの中身は BrowserNetwork、テストでは偽物に差し替える。
## 起きたことは poll() の中でだけ知らせるので、試合の更新の途中に割り込まない。

## 部屋ができた。code は招待コード
signal opened(code: String)
signal failed(message: String)
## 相手とつながった。link は、この相手とのつながりの番号
signal joined(link: int)
signal received(link: int, message: Dictionary)
signal closed(link: int)
signal status_changed(text: String)

const CODE_LENGTH: int = 6
const CODE_LETTERS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"


## 部屋を作る。farewell は、部屋を閉じるときに全員へ送る知らせ。
func host(_farewell: Dictionary) -> void:
	pass


func join(_code: String) -> void:
	pass


## keep なら、混んでいても捨てない。
func send(link: int, message: Dictionary, keep: bool = false) -> void:
	send_json(link, JSON.stringify(message), keep)


## もう JSON にしてある知らせを送る。
func send_json(_link: int, _json: String, _keep: bool = false) -> void:
	pass


func close_link(_link: int, _after_seconds: float = 0.0) -> void:
	pass


func leave() -> void:
	pass


func poll() -> void:
	pass


## 打ち込まれた招待コードをそろえる。6文字にならなければ空。JS 版 js/net/peer.js の normalizeCode と同じ。
static func normalize_code(text: String) -> String:
	var code: String = ""
	for c: String in text.to_upper():
		if CODE_LETTERS.contains(c):
			code += c
	return code if code.length() == CODE_LENGTH else ""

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
## 作った部屋が、一覧に出ているかが変わった
signal listing_changed(shown: bool)
## 一覧を見ている間、開いている部屋を一通り探し終えた。missed は、部屋はあるのにつながらなかった数
signal searched(missed: int)

const CODE_LENGTH: int = 6
const CODE_LETTERS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"


## 部屋を作る。farewell は、部屋を閉じるときに全員へ送る知らせ。
func host(_farewell: Dictionary) -> void:
	pass


func join(_code: String) -> void:
	pass


## 作った部屋を一覧に出し、中身を card に替える。部屋を閉じると消える。
func advertise(_card: Dictionary) -> void:
	pass


## 一覧を見る。見つけた部屋ごとに joined が出て、その部屋のようすが received で届き、閉じると closed が出る。leave でやめる。
func watch() -> void:
	pass


## keep なら、混んでいても捨てない。
func send(_link: int, _message: Dictionary, _keep: bool = false) -> void:
	pass


func close_link(_link: int, _after_seconds: float = 0.0) -> void:
	pass


func leave() -> void:
	pass


func poll() -> void:
	pass


## 打ち込まれた招待コードをそろえる。6文字にならなければ空。godot/web/peer.js が作るコードの形に合わせる。
static func normalize_code(text: String) -> String:
	var code: String = ""
	for c: String in text.to_upper():
		if CODE_LETTERS.contains(c):
			code += c
	return code if code.length() == CODE_LENGTH else ""

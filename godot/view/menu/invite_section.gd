class_name InviteSection
extends VBoxContainer
## 一時停止の、友だちを部屋に招待するまとまり。

signal copy_pressed

const COPY: String = "招待URLをコピー"

var _code: Label = MenuParts.make_text("", "Code")
var _url: LineEdit = LineEdit.new()
## 部屋を作った人に出す、一覧に出ているかの知らせ
var _listing: Label = MenuParts.make_text("", "Small")
var _copy: Button


func _init() -> void:
	_copy = MenuParts.make_button(COPY, copy_pressed)
	_url.editable = false
	_listing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for item: Control in [MenuParts.make_gap(), MenuParts.make_heading("友だちに招待URLかコードを送る"), _code, _copy, _url, _listing]:
		add_child(item)
	visible = false


## 一時停止の画面に、相手に送るものを出す。code が空なら、1人遊びなので出さない。hosting は、自分が部屋を作ったか。
func show_room(room_code: String, url: String, hosting: bool = false) -> void:
	_listing.visible = hosting
	visible = not room_code.is_empty()
	_code.text = room_code
	_url.text = url
	_url.visible = false


## 作った部屋が一覧に出ているかを知らせる。wanted は、出すと決めて作ったか。
func show_listing(wanted: bool, shown: bool) -> void:
	_listing.text = "一覧には出していません。招待した人だけが入れます。" if not wanted \
			else "開いている部屋の一覧に出ています。誰でも入れます。" if shown \
			else "今は一覧に出せていません。出せるようになったら、自動で出ます。招待した人は入れます。"


## コピーできなければ、自分でコピーできるように URL を出して選んでおく。
func show_copied(ok: bool) -> void:
	_copy.text = "コピーしました" if ok else "Ctrl + C でコピーしてください"
	_url.visible = not ok
	if not ok:
		_url.grab_focus()
		_url.select_all()
	await get_tree().create_timer(2.5).timeout
	_copy.text = COPY

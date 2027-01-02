class_name Session
extends RefCounted
## 画面側から見た「試合への参加」。1人遊び・部屋の親・参加者が同じ形を持つので、画面はどれかを知らずに遊べる。
## open() の後、entered か failed が出るまで wait() を呼ぶ。entered が出たら tick() を呼ぶ。

signal entered
signal failed(message: String)
signal snapshot_ready(snapshot: Snapshot)
signal event_happened(event: GameEvent)
## 続けられなくなった。自分から退出したときは出ない
signal ended(reason: String)
## 画面に出し続ける、通信のようす。空なら何も出さない
signal status_changed(text: String)
## 作った部屋が、開いている部屋の一覧に出ているかが変わった
signal listing_changed(shown: bool)
## 決まりの数値(Tuning)が変わった。もう新しい数値になっている
signal rules_changed
## 部屋のルールが変わった。before は前のルール。もう新しいルール(room)になっている
signal room_changed(before: RoomRules)

var my_id: int = 0
var is_host: bool = true
## 招待コード。1人遊びでは空
var code: String = ""
## 倒されたとき、待たずに復活できるか。部屋の親が受け取れると返事をしたときだけできる
var can_respawn: bool = true
## 今の、部屋のルール
var room: RoomRules = RoomRules.new()


func open() -> void:
	entered.emit()


func wait(_dt: float) -> void:
	pass


func tick(_dt: float) -> void:
	pass


func send_pose(_pose: Pose) -> void:
	pass


func fire(_pose: Pose, _view_time: float, _scoped: bool, _shotgun: bool = false) -> void:
	pass


func reload(_life: int) -> void:
	pass


## 体を吸収した知らせを受けて、弾を込めた。
func refill(_life: int) -> void:
	pass


## 左右どちらかのクリックをしたので、復活後の無敵を終える。
func unguard(_life: int) -> void:
	pass


## 倒された後、待たずに復活する。
func respawn(_life: int) -> void:
	pass


func scan(_pose: Pose) -> void:
	pass


## サーチのほかのスキルを使う。使えたかは、SKILL の知らせで届く。target は、入れ替わる分身の番号。ask は頼みの番号で、答えに同じ番号が付いて戻る。
func use_skill(_pose: Pose, _kind: Skill.Kind, _target: int = 0, _ask: int = 0) -> void:
	pass


## 自分のスキンを決める。open() の前に呼ぶ。
func wear(_skin: int) -> void:
	pass


## 通常のボットの強さを変える。参加者の試合では何も起きない。決めるのは部屋の親だけ。
func set_bot_level(_level: BotStrength.Level) -> void:
	pass


## デバッグの画面で、決まりの数値を変える。values は既定と違うものだけで、ないものは既定に戻る。
## 決めるのは部屋の親だけ。参加者の試合では何も起きず、親が変えると、同じ数値が届く。部屋では、少し遅れて効くことがある。
func change_rules(_values: Dictionary) -> void:
	pass


## 部屋のルールを決める。決めるのは部屋の親だけ。参加者の試合では何も起きず、親が変えると、同じルールが届く。
func set_room(_room: RoomRules) -> void:
	pass


## 届いたか決めたルールを効かせて、知らせる。
func _use_room(next: RoomRules) -> void:
	var before: RoomRules = room
	room = next
	room.apply()
	_fit_room()
	rules_changed.emit()
	if not room.changes_from(before).is_empty():
		room_changed.emit(before)


## 試合の正本があれば、途中の状態を新しいルールに合わせる。
func _fit_room() -> void:
	pass


## ラウンドの長さ(秒)を変える。開発とテストのためのもので、参加者の試合では何も起きない。
func set_round_seconds(_seconds: float) -> void:
	pass


## マップを番号(1 から Arena.COUNT)で選んで切り替える。全員が新しいマップの出現地点に出直し、分身は消える。得点は変わらない。
## 決めるのは部屋の親だけ。参加者の試合では何も起きず、親が切り替えると、届いた試合のようすで同じマップになる。
func change_map(_number: int) -> void:
	pass


## 次のマップに投票する。投票の間だけ効き、締め切りまで何度でも選び直せる。受け取られたかは、届いた試合のようすで分かる。
func vote(_number: int) -> void:
	pass


## 次のマップに切り替える。最後の次は最初に戻る。
func next_map() -> void:
	pass


func leave() -> void:
	pass

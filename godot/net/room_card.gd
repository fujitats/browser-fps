class_name RoomCard
extends RefCounted
## 一覧に出す、開いている部屋1つのようす。

## 入るための招待コード
var code: String
## 部屋を作った人の名前
var name: String
## 部屋を作った人の見た目。分からなければ null
var look: SkinLook = null
## この画面と同じ版か。違うと入れない
var same_version: bool
## 部屋のルール。版が違って分からなければ、既定のもの
var room: RoomRules = RoomRules.new()
var humans: int
var max_humans: int
## マップの番号
var map: int
## ラウンドの合間(結果と投票)か
var resting: bool
## ラウンドか、次のラウンドまでの残り(秒)
var left: float


func is_full() -> bool:
	return humans >= max_humans


func can_enter() -> bool:
	return same_version and not is_full()

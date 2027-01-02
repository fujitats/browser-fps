class_name Controls
extends RefCounted
## 今押されている操作。キーやマウスのどれに当たるかは main.gd が決める。

var forward: bool = false
var back: bool = false
var left: bool = false
var right: bool = false
var jump: bool = false
var sprint: bool = false
var crouch: bool = false
var firing: bool = false
var scoping: bool = false
## 右ボタンを押しているか。押してすぐは、スコープとショットガンのどちらになるか、まだ決まっていない
var aiming: bool = false
var _aimed_for: float = 0.0


## 右ボタンを押した。連射中に押しても、左を押し直すまで全弾は撃たない。
func press_aim() -> void:
	firing = false
	aiming = true
	_aimed_for = 0.0


## 右ボタンを離した。覗く前に離したら、ショットガンを撃つ合図として true を返す。
func release_aim() -> bool:
	var tapped: bool = aiming and not scoping
	drop_aim()
	return tapped


## 押していなかったことにする。押し直すまで、覗きもショットガンもしない。
func drop_aim() -> void:
	aiming = false
	scoping = false


## 左ボタンを押した。右を押していれば、覗くのを待たずにスコープの一発にする。
func press_fire() -> void:
	firing = true
	scoping = scoping or aiming


## 時間を進める。右ボタンを Shotgun.HOLD 秒押し続けたら、スコープを覗く。
func update(dt: float) -> void:
	if not aiming:
		return
	_aimed_for += dt
	if _aimed_for >= Shotgun.HOLD - 1e-6:
		scoping = true


func release_all() -> void:
	forward = false
	back = false
	left = false
	right = false
	jump = false
	sprint = false
	crouch = false
	firing = false
	drop_aim()

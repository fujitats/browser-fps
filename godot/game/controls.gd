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


func release_all() -> void:
	forward = false
	back = false
	left = false
	right = false
	jump = false
	sprint = false
	crouch = false
	firing = false
	scoping = false

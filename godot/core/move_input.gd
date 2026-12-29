class_name MoveInput
extends RefCounted
## 1回の更新で使う操作。forward と side は -1〜1。

var forward: float = 0.0
var side: float = 0.0
var yaw: float = 0.0
var pitch: float = 0.0
var jump: bool = false
var sprint: bool = false
var crouch: bool = false

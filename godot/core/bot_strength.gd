class_name BotStrength
extends RefCounted
## ボットの強さ。ボットを作るときに渡す。

## 狙いのぶれの幅(ラジアン)
var aim_error: float
## 見つけてから撃ち始めるまでの秒
var reaction: float
## 撃とうとする割合(1秒あたり)
var fire_rate: float


func _init(p_aim_error: float, p_reaction: float, p_fire_rate: float) -> void:
	aim_error = p_aim_error
	reaction = p_reaction
	fire_rate = p_fire_rate


## 中。JS 版のボットと同じ強さ
static func medium() -> BotStrength:
	return BotStrength.new(0.07, 0.5, 3.0)

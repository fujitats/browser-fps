class_name KillStreak
extends RefCounted
## 倒されずに続けて倒した数。数えるのは本人(プレイヤーとボット)だけで、分身を倒しても増えも途切れもしない。

## 演出の段階の数。これより続けても、派手さは変わらない
const STAGES: int = 5

var count: int = 0
## いまの段階。1 から STAGES まで
var stage: int:
	get:
		return clampi(count, 1, STAGES)


## だれかが倒されるたびに呼ぶ。
func hear(kill: GameEvent, my_id: int) -> void:
	if kill.target == my_id:
		count = 0
	elif kill.by == my_id and not kill.target_clone:
		count += 1

class_name HitTally
extends RefCounted
## 1回の射撃で当てた分と、倒して入った点の合計。弾が何人かに分かれて当たると、知らせは相手ごとに届くので、撃った人に見せる数字はここで1つにまとめる。

var amount: int = 0
var hits: int = 0
## 倒して入った点(0.1 点が 1)
var gained: int = 0
## 倒したときの見た目。何人か倒したら最後の人のもの。ただし、懸賞金のかかった1位が混ざっていれば、そちらを残す
var style: KillStyle = null


func add(hit: GameEvent) -> void:
	amount += hit.amount
	hits += hit.hits


func add_kill(kill_style: KillStyle, points: int) -> void:
	gained += points
	if style == null or style.rings <= kill_style.rings:
		style = kill_style

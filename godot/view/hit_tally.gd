class_name HitTally
extends RefCounted
## 1回の射撃で当てた分と、戻った体力の合計。弾が何人かに分かれて当たると、知らせは相手ごとに届くので、撃った人に見せる数字はここで1つにまとめる。

var amount: int = 0
var hits: int = 0
var healed: int = 0


func add(hit: GameEvent) -> void:
	amount += hit.amount
	hits += hit.hits

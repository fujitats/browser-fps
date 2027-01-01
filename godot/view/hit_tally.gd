class_name HitTally
extends RefCounted
## 1回の射撃で当てた分の合計。弾が何人かに分かれて当たると、知らせは相手ごとに届くので、撃った人に見せる数字はここで1つにまとめる。

var amount: int = 0
var hits: int = 0
var _head_hits: int = 0
## 頭に当てたことにするか。当たった弾の半分以上なら
var head: bool:
	get:
		return hits > 0 and _head_hits * 2 >= hits


func add(hit: GameEvent) -> void:
	amount += hit.amount
	hits += hit.hits
	_head_hits += hit.hits if hit.head else 0

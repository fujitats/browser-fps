class_name MapVote
extends RefCounted
## 投票から次のマップを決める決まり。票は、選んだマップの番号の並びで受け取る。0 は投票していない人。

## 部屋のルールで決まっているマップの番号。0 でなければ投票をせず、いつもこのマップになる。変えるのは RoomRules だけ
static var FIXED: int = 0


## マップの番号ごとの票の数。登録されているマップは、0票でも入る。
static func count(votes: Array[int]) -> Dictionary[int, int]:
	var counts: Dictionary[int, int] = {}
	for number: int in Arena.numbers():
		counts[number] = votes.count(number)
	return counts


## 票がいちばん多いマップ。同数ならそのすべて。誰も投票していなければ、どのマップも0票の同数なので、全部になる。
static func leaders(votes: Array[int]) -> Array[int]:
	var counts: Dictionary[int, int] = count(votes)
	var most: int = counts.values().max()
	var first: Array[int] = []
	first.assign(counts.keys().filter(func(number: int) -> bool: return counts[number] == most))
	return first


static func pick(votes: Array[int], random: RandomSource) -> int:
	var first: Array[int] = leaders(votes)
	return first[0] if first.size() == 1 else first[floori(random.next() * first.size())]

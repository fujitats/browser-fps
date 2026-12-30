class_name Ranking
extends RefCounted
## 順位の決め方。得点の表の並びと、倒されたときに出る分身の数は、どちらもここで決める。


## 同じ人は比べない。撃破が多い人が上、同じなら倒された数が少ない人が上、それも同じなら先に入った人が上。同じ順位の人はいない。
static func is_ahead(kills_a: int, deaths_a: int, id_a: int, kills_b: int, deaths_b: int, id_b: int) -> bool:
	if kills_a != kills_b:
		return kills_a > kills_b
	return deaths_a < deaths_b if deaths_a != deaths_b else id_a < id_b


## 得点の表の上から何番目か(1 から)。分身は数えない。
static func place_of(who: Fighter, players: Array[Fighter]) -> int:
	var place: int = 1
	for p: Fighter in players:
		if p != who and p.owner == 0:
			place += int(is_ahead(p.kills, p.deaths, p.id, who.kills, who.deaths, who.id))
	return place

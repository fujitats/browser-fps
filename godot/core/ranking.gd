class_name Ranking
extends RefCounted
## 順位の決め方。ラウンドの順位と全体の順位は、数える記録が違うだけで、同じ決め方をする。
## 倒されたときに出る分身の数は、ラウンドの順位で決まる。


## 同じ人は比べない。撃破が多い人が上、同じなら倒された数が少ない人が上、それも同じなら先に入った人が上。同じ順位の人はいない。
static func is_ahead(kills_a: int, deaths_a: int, id_a: int, kills_b: int, deaths_b: int, id_b: int) -> bool:
	if kills_a != kills_b:
		return kills_a > kills_b
	return deaths_a < deaths_b if deaths_a != deaths_b else id_a < id_b


## このラウンドの順位で、上から何番目か(1 から)。分身は数えない。
static func place_of(who: Fighter, players: Array[Fighter]) -> int:
	var place: int = 1
	for p: Fighter in players:
		if p != who and p.owner == 0:
			place += int(is_ahead(p.kills, p.deaths, p.id, who.kills, who.deaths, who.id))
	return place


## このラウンドの順位の順。分身が倒した分は持ち主に付くので、分身は入れない。
static func by_round(players: Array[Snapshot.PlayerView]) -> Array[Snapshot.PlayerView]:
	var sorted: Array[Snapshot.PlayerView] = _without_clones(players)
	sorted.sort_custom(func(a: Snapshot.PlayerView, b: Snapshot.PlayerView) -> bool:
		return is_ahead(a.kills, a.deaths, a.id, b.kills, b.deaths, b.id))
	return sorted


## 試合全体の順位の順。
static func by_total(players: Array[Snapshot.PlayerView]) -> Array[Snapshot.PlayerView]:
	var sorted: Array[Snapshot.PlayerView] = _without_clones(players)
	sorted.sort_custom(func(a: Snapshot.PlayerView, b: Snapshot.PlayerView) -> bool:
		return is_ahead(a.total_kills, a.total_deaths, a.id, b.total_kills, b.total_deaths, b.id))
	return sorted


static func _without_clones(players: Array[Snapshot.PlayerView]) -> Array[Snapshot.PlayerView]:
	return players.filter(func(p: Snapshot.PlayerView) -> bool: return p.owner == 0)

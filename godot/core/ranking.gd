class_name Ranking
extends RefCounted
## 順位の決め方。ラウンドの順位と全体の順位は、数える記録が違うだけで、同じ決め方をする。
## 倒されたときに出る分身の数は、ラウンドの順位で決まる。


## 小さい人ほど上。ポイントが多い人、同じなら撃破が多い人、それも同じなら倒された数が少ない人、すべて同じなら先に入った人が上。同じ順位の人はいない。
static func _key(points: int, kills: int, deaths: int, id: int) -> Array[int]:
	return [-points, -kills, deaths, id]


## このラウンドの順位で、上から何番目か(1 から)。分身は数えない。
static func place_of(who: Fighter, players: Array[Fighter]) -> int:
	var place: int = 1
	var mine: Array[int] = _round_key(who)
	for p: Fighter in players:
		if p != who and p.owner == 0:
			place += int(_round_key(p) < mine)
	return place


static func _round_key(p: Fighter) -> Array[int]:
	return _key(Points.of(p.kills, p.deaths, p.clone_kills), p.kills, p.deaths, p.id)


## このラウンドの順位の順。分身が倒した分は持ち主に付くので、分身は入れない。
static func by_round(players: Array[Snapshot.PlayerView]) -> Array[Snapshot.PlayerView]:
	var sorted: Array[Snapshot.PlayerView] = _without_clones(players)
	sorted.sort_custom(func(a: Snapshot.PlayerView, b: Snapshot.PlayerView) -> bool:
		return _key(a.round_points(), a.kills, a.deaths, a.id) < _key(b.round_points(), b.kills, b.deaths, b.id))
	return sorted


## 試合全体の順位の順。
static func by_total(players: Array[Snapshot.PlayerView]) -> Array[Snapshot.PlayerView]:
	var sorted: Array[Snapshot.PlayerView] = _without_clones(players)
	sorted.sort_custom(func(a: Snapshot.PlayerView, b: Snapshot.PlayerView) -> bool:
		return _key(a.total_points(), a.total_kills, a.total_deaths, a.id) < _key(b.total_points(), b.total_kills, b.total_deaths, b.id))
	return sorted


static func _without_clones(players: Array[Snapshot.PlayerView]) -> Array[Snapshot.PlayerView]:
	return players.filter(func(p: Snapshot.PlayerView) -> bool: return p.owner == 0)

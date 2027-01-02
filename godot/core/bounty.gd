class_name Bounty
extends RefCounted
## 1位の懸賞金の決まり。ラウンドの1位が2位を LEAD 以上離している間だけかかり、その本人を倒した人は、いつもの撃破の点に Points.BOUNTY が加わる。
## 離していない1位(開始直後の、入った順だけの1位も)と、1位の分身にはかからない。

## 懸賞金がかかる、2位との差(0.1 点が 1)
const LEAD: int = 10
## 懸賞金をかけるか。変えるのは RoomRules だけ
static var OFFERED: bool = true


## 懸賞金がかかっている人の番号。だれにもかかっていなければ 0。points は、分身を除く全員の、番号とラウンドのポイント。
static func holder(points: Dictionary[int, int]) -> int:
	if not OFFERED:
		return 0
	var first: int = 0
	var second: int = 0
	for id: int in points:
		if first == 0 or points[id] > points[first]:
			second = first
			first = id
		elif second == 0 or points[id] > points[second]:
			second = id
	return first if second != 0 and points[first] - points[second] >= LEAD else 0


## 判定する側で、いまかかっている人。
static func among(players: Array[Fighter]) -> int:
	var points: Dictionary[int, int] = {}
	for p: Fighter in players:
		if p.owner == 0:
			points[p.id] = p.round_points()
	return holder(points)


## 画面に届いた写しで、いまかかっている人。
static func shown(players: Array[Snapshot.PlayerView]) -> int:
	var points: Dictionary[int, int] = {}
	for p: Snapshot.PlayerView in players:
		if p.owner == 0:
			points[p.id] = p.round_points()
	return holder(points)

class_name SnapshotBuffer
extends RefCounted
## 届いた状態の間を補って、少し過去の時点を滑らかに描く。

const INTERP_DELAY: float = 0.1

var _list: Array[Snapshot] = []
## 試合の時刻 − 画面の時刻
var _offset: float = 0.0
var _has_offset: bool = false


func push(snapshot: Snapshot, now: float) -> void:
	var offset: float = snapshot.time - now
	# 早く届いた知らせほど正確。遅れた知らせにはゆっくり合わせる
	if not _has_offset or offset > _offset or _offset - offset > 1.0:
		_offset = offset
		_has_offset = true
	else:
		_offset += (offset - _offset) * 0.02
	_list.append(snapshot)
	if _list.size() > 60:
		_list.pop_front()


## 溜めた状態を捨てる。時計のずれは覚えておく。マップが変わったとき、前のマップの位置を新しいマップに映さないために呼ぶ。
func forget() -> void:
	_list.clear()


func latest() -> Snapshot:
	return null if _list.is_empty() else _list[-1]


## 今の画面に映っている、試合の時刻。
func view_time(now: float) -> float:
	return maxf(0.0, now + _offset - INTERP_DELAY)


func sample(now: float) -> Array[Snapshot.PlayerView]:
	var shown: Array[Snapshot.PlayerView] = []
	if _list.is_empty():
		return shown
	var t: float = view_time(now)
	var a: Snapshot = _list[0]
	var b: Snapshot = _list[0]
	for s: Snapshot in _list:
		b = s
		if s.time >= t:
			break
		a = s
	var gap: float = b.time - a.time
	var k: float = clampf((t - a.time) / (gap if gap != 0.0 else 1.0), 0.0, 1.0)
	var before: Dictionary[int, Snapshot.PlayerView] = {}
	for q: Snapshot.PlayerView in a.players:
		before[q.id] = q
	for p: Snapshot.PlayerView in b.players:
		var q: Snapshot.PlayerView = before.get(p.id)
		if q == null and p.owner != 0 and t < b.time: # 分身は、出た時刻になってから映す。それより前の弾は当たらない
			continue
		if q == null or q.life != p.life:
			shown.append(p)
			continue
		if q.warp != p.warp: # 入れ替えで飛んだ。間はつながず、飛んだ時刻までは前の場所に映す
			shown.append(q if t < b.time else p)
			continue
		var turn: float = p.yaw - q.yaw
		turn = atan2(sin(turn), cos(turn))
		var mid: Snapshot.PlayerView = p.copy()
		mid.x = q.x + (p.x - q.x) * k
		mid.y = q.y + (p.y - q.y) * k
		mid.z = q.z + (p.z - q.z) * k
		mid.yaw = q.yaw + turn * k
		mid.pitch = q.pitch + (p.pitch - q.pitch) * k
		mid.crouch = q.crouch + (p.crouch - q.crouch) * k
		mid.reload = maxf(0.0, q.reload - gap * k) # 始まりと終わりの間をならすと、進み具合が飛ぶので、前の残りから減らす
		shown.append(mid)
	return shown


## 今の画面に映す、その場に残った体。倒れた人の体(sample)が消えるのと、同じ時に現れる。
func corpses(now: float) -> Array[Snapshot.CorpseView]:
	var t: float = view_time(now)
	for s: Snapshot in _list:
		if s.time >= t:
			return s.corpses
	return [] if _list.is_empty() else _list[-1].corpses

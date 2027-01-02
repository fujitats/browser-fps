class_name Swap
extends RefCounted
## 入れ替えの決まり。画面に見えている自分の分身のうち、視線にいちばん近い1体と、場所を入れ替わる。壁越しでも使える。向きと体力は、それぞれ元のまま。
## 場所が飛んだことは Body.warp の数で伝える。その前に送られた古い位置の知らせで、元の場所へ戻さないためにも使う。

static var INTERVAL: float = 10.0


## 入れ替わる相手。sight は画面の端までの広さ(奥行き 1 に対する横と縦)。画面の中に自分の分身がいなければ null。
static func aim(body: Body, yaw: float, pitch: float, sight: Vector2, players: Array[Snapshot.PlayerView], my_id: int) -> Snapshot.PlayerView:
	var view: Basis = Basis.from_euler(Vector3(pitch, yaw, 0.0)).inverse()
	var eye: Vector3 = Vector3(body.x, body.eye_height(), body.z)
	var best: Snapshot.PlayerView = null
	var best_cos: float = 0.0
	for p: Snapshot.PlayerView in players:
		if p.owner != my_id or not p.alive:
			continue
		var at: Vector3 = view * (Vector3(p.x, p.y + Body.top_of(p.crouch) / 2.0, p.z) - eye)
		if at.z > -0.01 or absf(at.x) > -at.z * sight.x or absf(at.y) > -at.z * sight.y:
			continue
		var facing: float = -at.z / at.length()
		if facing > best_cos:
			best = p
			best_cos = facing
	return best


## その場所へ飛ばす。判定する側と本人の画面の両方が、同じように1回ずつ行う。
static func put(body: Body, at: PackedFloat64Array) -> void:
	body.x = at[0]
	body.y = at[1]
	body.z = at[2]
	body.vy = 0.0
	body.sliding = false
	body.step_offset = 0.0
	body.hook = PackedFloat64Array()
	body.on_ground = body.stands_on_ground()
	if not BodyPhysics.fits(body.x, body.y, body.z, body.crouch): # 相手がしゃがんでいた、低い所
		body.crouch = 1.0
	body.warp += 1


## 2人の場所を入れ替える。
static func trade(a: Body, b: Body) -> void:
	var from: PackedFloat64Array = PackedFloat64Array([a.x, a.y, a.z])
	put(a, PackedFloat64Array([b.x, b.y, b.z]))
	put(b, from)

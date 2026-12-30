class_name Snapshot
extends RefCounted
## ある時刻の試合のようす。画面はこれだけを見て描く。


class PlayerView extends RefCounted:
	var id: int
	var name: String
	var bot: bool
	var color: int
	var x: float
	var y: float
	var z: float
	var yaw: float
	var pitch: float
	var crouch: float
	var sliding: bool
	var hp: int
	var alive: bool
	var kills: int
	var deaths: int
	var life: int
	var respawn_in: float
	## 復活後の無敵の残り秒。0 なら無敵ではない
	var guard: float = 0.0
	## 分身なら、持ち主の番号。0 なら分身ではない
	var owner: int = 0

	func copy() -> PlayerView:
		var p: PlayerView = PlayerView.new()
		p.id = id
		p.name = name
		p.bot = bot
		p.color = color
		p.x = x
		p.y = y
		p.z = z
		p.yaw = yaw
		p.pitch = pitch
		p.crouch = crouch
		p.sliding = sliding
		p.hp = hp
		p.alive = alive
		p.kills = kills
		p.deaths = deaths
		p.life = life
		p.respawn_in = respawn_in
		p.guard = guard
		p.owner = owner
		return p


var time: float = 0.0
## マップの番号
var map: int = Arena.FIRST
var players: Array[PlayerView] = []


func find(id: int) -> PlayerView:
	for p: PlayerView in players:
		if p.id == id:
			return p
	return null

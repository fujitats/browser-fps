class_name Snapshot
extends RefCounted
## ある時刻の試合のようす。画面はこれだけを見て描く。


class PlayerView extends RefCounted:
	var id: int
	var name: String
	var bot: bool
	var color: int
	## 見た目(Skins)の番号
	var skin: int = Skins.PLAIN
	## 色違いの番号(Skins.free_tint)
	var tint: int = 0
	var x: float
	var y: float
	var z: float
	var yaw: float
	var pitch: float
	var crouch: float
	var sliding: bool
	## 空中にいるか
	var airborne: bool = false
	## スコープを覗いているか
	var scoping: bool = false
	## リロードの残り秒。0 ならしていない
	var reload: float = 0.0
	var hp: int
	var alive: bool
	## このラウンドの撃破と被撃破
	var kills: int
	var deaths: int
	## このラウンドで敵の分身を倒した数。撃破には数えず、ポイントだけが増える
	var clone_kills: int = 0
	## このラウンドで懸賞金がかかった人を倒した数。撃破にも数える
	var bounties: int = 0
	## 試合全体の合計
	var total_kills: int = 0
	var total_deaths: int = 0
	var total_clone_kills: int = 0
	var total_bounties: int = 0
	## 投票で選んだマップの番号。投票の間だけ入る。0 なら投票していない
	var vote: int = 0
	var life: int
	var respawn_in: float
	## 復活後の無敵の残り秒。0 なら無敵ではない
	var guard: float = 0.0
	## 分身なら、持ち主の番号。0 なら分身ではない
	var owner: int = 0
	## グラップルのワイヤーの先。撃ち込んでいなければ空
	var hook: PackedFloat64Array = PackedFloat64Array()
	## シールドの残り秒。0 なら出していない
	var shield: float = 0.0
	## スピードの効果中か
	var boost: bool = false
	## この命の間に、入れ替えで場所が飛んだ回数
	var warp: int = 0

	## このラウンドのポイント(0.1 点が 1)
	func round_points() -> int:
		return Points.of(kills, deaths, clone_kills, bounties)

	## 試合全体のポイント(0.1 点が 1)
	func total_points() -> int:
		return Points.of(total_kills, total_deaths, total_clone_kills, total_bounties)

	func copy() -> PlayerView:
		var p: PlayerView = PlayerView.new()
		p.id = id
		p.name = name
		p.bot = bot
		p.color = color
		p.skin = skin
		p.tint = tint
		p.x = x
		p.y = y
		p.z = z
		p.yaw = yaw
		p.pitch = pitch
		p.crouch = crouch
		p.sliding = sliding
		p.airborne = airborne
		p.scoping = scoping
		p.reload = reload
		p.hp = hp
		p.alive = alive
		p.kills = kills
		p.deaths = deaths
		p.clone_kills = clone_kills
		p.bounties = bounties
		p.total_kills = total_kills
		p.total_deaths = total_deaths
		p.total_clone_kills = total_clone_kills
		p.total_bounties = total_bounties
		p.vote = vote
		p.life = life
		p.respawn_in = respawn_in
		p.guard = guard
		p.owner = owner
		p.hook = hook
		p.shield = shield
		p.boost = boost
		p.warp = warp
		return p


## その場に残っている体。
class CorpseView extends RefCounted:
	var id: int
	var x: float
	var y: float
	var z: float
	var yaw: float
	var color: int
	var skin: int = Skins.PLAIN
	var tint: int = 0
	## 頭を撃たれて倒され、頭がなくなったか
	var headless: bool = false
	## 消えるまでの残りの秒
	var left: float


var time: float = 0.0
## マップの番号
var map: int = Arena.FIRST
var players: Array[PlayerView] = []
var corpses: Array[CorpseView] = []
## ラウンドの番号と残り時間
var clock: RoundClock = RoundClock.new()
## 投票で決まったわけ。いちばん多かった票の数と、その票数で並んだマップの数。読むのは、決まったマップを知らせる間だけ
var won_votes: int = 0
var tied_maps: int = 0


## 全員の票。投票していない人の分は 0。
func votes() -> Array[int]:
	var all: Array[int] = []
	all.assign(players.map(func(p: PlayerView) -> int: return p.vote))
	return all


func find(id: int) -> PlayerView:
	for p: PlayerView in players:
		if p.id == id:
			return p
	return null

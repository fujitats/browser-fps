class_name Fighter
extends Body
## 試合に出ている1人(人かボット)の、判定に使う状態。

var id: int
var name: String
var bot: bool
var color: int
## 見た目(Skins)の番号
var skin: int = Skins.PLAIN
## 同じスキンの人と見分けるための、色違いの番号(Skins.free_tint)
var tint: int = 0
var yaw: float = 0.0
var pitch: float = 0.0
## スコープを覗いているか(ボットなら、まとめ撃ちを構えているか)。見た目だけに使う
var scoping: bool = false
var hp: int = Rules.MAX_HP
var alive: bool = true
## 上限が変わったときに合わせた体力と、その丸める前の割合。体力がそのままなら、次もこの割合から求める
var _fitted_hp: int = 0
var _fitted_life: int = 0
var _hp_share: float = 1.0
## 撃破と被撃破。このラウンドの分
var kills: int = 0
var deaths: int = 0
## 敵の分身を倒した数。撃破には数えず、ポイントだけが増える。このラウンドの分
var clone_kills: int = 0
## 懸賞金がかかった人を倒した数。撃破にも数える。このラウンドの分
var bounties: int = 0
## 試合全体の合計。ラウンドが変わっても残る
var total_kills: int = 0
var total_deaths: int = 0
var total_clone_kills: int = 0
var total_bounties: int = 0
## 次のマップの投票で選んだマップの番号。0 なら、まだ投票していない
var vote: int = 0
## 何回目の命か。復活する前の古い知らせを見分ける
var life: int = 0
var respawn_at: float = 0.0
## 復活した後の無敵が終わる時刻。分身は無敵にならない
var guard_until: float = 0.0
## 次にスキルを使える時刻。どのスキルでも同じものを使う
var skill_ready_at: float = 0.0
## 最後に使ったスキル。待ち時間の長さが決まる
var skill_used: Skill.Kind = Skill.Kind.SCAN
## シールドを出した時刻と、消える時刻
var shield_from: float = 0.0
var shield_until: float = 0.0
## スピードの効果が終わる時刻
var boost_until: float = 0.0
var weapon: Weapon
## 体を吸収した人の弾を、満タンにする約束。本人が込めた知らせを受けたら果たす(GameWorld.refill)
var fills_owed: int = 0
var brain: BotBrain = null
## このボットだけの強さ。null なら、試合の設定(GameWorld.bot_level)に従う
var strength: BotStrength = null
## 分身なら、持ち主の番号。0 なら分身ではない
var owner: int = 0
## 分身が出た時刻。これより前の画面を見て撃った弾は当たらない
var born_at: float = 0.0


## このラウンドのポイント(0.1 点が 1)
func round_points() -> int:
	return Points.of(kills, deaths, clone_kills, bounties)


## 体力の上限。full は本人の上限(Rules.MAX_HP)で、分身はそこから決まる。
func max_hp(full: int = Rules.MAX_HP) -> int:
	return Clone.max_hp(full) if owner != 0 else full


## 本人の体力の上限が old_full から変わったので、満タンに対する割合を保って合わせる。
## 丸めた体力から割合を求め直すと、少しずつ変えたときにずれるので、撃たれるか復活するまでは、初めの割合を使い続ける。
func fit_hp(old_full: int) -> void:
	if hp != _fitted_hp or life != _fitted_life:
		_hp_share = float(hp) / max_hp(old_full)
	hp = clampi(roundi(_hp_share * max_hp()), 1, max_hp())
	_fitted_hp = hp
	_fitted_life = life


## 分身と持ち主、同じ持ち主の分身どうしか。味方の間では、分身は攻撃しない。
func is_ally(other: Fighter) -> bool:
	return side() == other.side()


func side() -> int:
	return owner if owner != 0 else id

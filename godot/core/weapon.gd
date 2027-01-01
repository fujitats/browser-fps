class_name Weapon
extends RefCounted
## 武器の状態。弾の数・リロード・連射の度合い。

## 通信の揺らぎで射撃がまとめて届いても受け付ける数(判定する側だけ 1 より大きくする)
var burst: float
var ammo: int
var reload_left: float
var credit: float
## 連射の度合い。0 = まっすぐ飛ぶ、1 = 最も散る
var heat: float
## 今撃った弾に効く度合い(その弾で増える前の heat)
var shot_heat: float
var since_shot: float

var reloading: bool:
	get:
		return reload_left > 0.0


func _init(p_burst: int = 1) -> void:
	burst = p_burst
	refill()


func refill() -> void:
	ammo = Rules.MAGAZINE
	reload_left = 0.0
	credit = burst
	heat = 0.0
	shot_heat = 0.0
	since_shot = INF


## 決まりの数値が変わったとき、弾の数とリロードの残りを新しい上限に収める。
func fit_rules() -> void:
	ammo = mini(ammo, Rules.MAGAZINE)
	reload_left = minf(reload_left, Rules.RELOAD_TIME)


func update(dt: float) -> void:
	credit = minf(burst, credit + dt / Rules.FIRE_INTERVAL)
	since_shot += dt
	var cooling: float = minf(dt, since_shot - Rules.SPREAD_DELAY) # この dt のうち、戻り始めてからの分
	if cooling > 0.0:
		heat = maxf(0.0, heat - cooling * Rules.SPREAD_RECOVERY)
	if reload_left > 0.0:
		reload_left -= dt
		if reload_left <= 0.0:
			_finish_reload()


## 撃てたら使った弾の数、撃てなければ 0 を返す。all なら残弾をすべて使う。
## grace 秒以内に終わるリロードは、終わったことにして撃つ。
func try_fire(grace: float = 0.0, all: bool = false) -> int:
	if reloading and reload_left <= grace:
		_finish_reload()
	if reloading or ammo <= 0 or credit < 1.0:
		return 0
	var bullets: int = ammo if all else 1
	credit -= 1.0
	ammo -= bullets
	shot_heat = heat
	heat = minf(1.0, heat + Rules.SPREAD_PER_SHOT)
	since_shot = 0.0
	return bullets


func start_reload() -> bool:
	if reloading or ammo == Rules.MAGAZINE:
		return false
	reload_left = Rules.RELOAD_TIME
	return true


func _finish_reload() -> void:
	reload_left = 0.0
	ammo = Rules.MAGAZINE

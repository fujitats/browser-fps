class_name GunHold
extends RefCounted
## ほかの人の、銃の持ち方。スコープを覗く間は顔の前に構えて頭を寄せ、リロードの間は銃を下げて傾け、左手で弾倉を入れ替える。
## どちらも届いた状態から決める。リロードは残りの秒から読むので、終わるときに動きも終わる。リロード中は、構えより優先する。

## 覗くときに、いつもの持ち方から銃を動かす分(m)
const AIM_SHIFT: Vector3 = Vector3(-0.17, 0.16, -0.1)
## 覗くときに、頭を銃へ寄せる分(m)と、かしげる角度(ラジアン)
const AIM_HEAD: Vector3 = Vector3(0.03, -0.03, -0.02)
const AIM_TILT: float = -0.14
## リロードで銃を動かす分と、傾ける角度
const RELOAD_SHIFT: Vector3 = Vector3(-0.14, -0.14, -0.17)
const RELOAD_TURN: Vector3 = Vector3(0.3, 0.3, -0.5)
## 覗き始めと終わりの切り替わりの速さ(1秒あたり)。0.15 秒ほどで構える
const EASE: float = 18.0
## 左手の動き。[リロードの進み具合, 弾倉に届いている度合い]。0 は胴の中
const HAND: Array[Vector2] = [Vector2(0.06, 0.0), Vector2(0.2, 1.0), Vector2(0.28, 1.0), Vector2(0.44, 0.0), Vector2(0.52, 0.0), Vector2(0.68, 1.0), Vector2(0.78, 1.0), Vector2(0.92, 0.0)]
## 弾倉を持っている間の進み具合。古いものを外してから、新しいものをはめるまで
const HOLDING: Vector2 = Vector2(0.24, 0.72)

## 構えている度合い
var aim: float = 0.0
## 銃を下げている度合い
var lowered: float = 0.0
## リロードの進み具合。していなければ 1
var progress: float = 1.0


func settle(p: Snapshot.PlayerView) -> void:
	_read(p)
	lowered = _lowering()
	aim = (1.0 if p.scoping else 0.0) * (1.0 - lowered)


func advance(p: Snapshot.PlayerView, dt: float) -> void:
	_read(p)
	lowered = lerpf(lowered, _lowering(), 1.0 - exp(-30.0 * dt))
	aim = lerpf(aim, 1.0 if p.scoping and p.reload <= 0.0 else 0.0, 1.0 - exp(-EASE * dt))


func _read(p: Snapshot.PlayerView) -> void:
	progress = clampf(1.0 - p.reload / Rules.RELOAD_TIME, 0.0, 1.0)


func _lowering() -> float:
	return smoothstep(0.0, 0.14, progress) * (1.0 - smoothstep(0.8, 0.95, progress))


## いつもの持ち方(rest)から動かした、銃の位置と向き。
func gun(rest: Vector3) -> Transform3D:
	return Transform3D(Basis.from_euler(RELOAD_TURN * lowered), rest + AIM_SHIFT * aim + RELOAD_SHIFT * lowered)


## 左手が弾倉に届いている度合い。
func hand() -> float:
	for i: int in range(1, HAND.size()):
		if progress < HAND[i].x:
			return lerpf(HAND[i - 1].y, HAND[i].y, smoothstep(HAND[i - 1].x, HAND[i].x, progress))
	return 0.0


func holding() -> bool:
	return progress > HOLDING.x and progress < HOLDING.y

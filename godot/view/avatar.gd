class_name Avatar
extends Node3D
## ほかの人(ボット)の見た目。当たり判定と同じだけ体を下げて描く。名前は出さない。

## 体の箱の大きさ(m)。どのスキンでも同じ
const HEAD: Vector3 = Vector3(0.45, 0.4, 0.45)
const EYES: Vector3 = Vector3(0.36, 0.1, 0.05)
const EYES_AT: Vector3 = Vector3(0.0, 0.03, -0.24)
const TORSO: Vector3 = Vector3(0.7, 0.75, 0.45)
const LEG: Vector3 = Vector3(0.24, 0.65, 0.3)
## 胴の真ん中
const WAIST: Vector3 = Vector3(0.0, 1.02, 0.0)
## いつもの姿の色。胴は人ごとに違い、色違いでもずらさない(ずらすと、ほかの人の胴と同じ色になることがある)
const SKIN_COLOR: int = 0xf0c7a0
const EYES_COLOR: int = 0x1b2030
const LEG_COLOR: int = 0x2b3345
## リロードで出す左手と弾倉
const HAND: Vector3 = Vector3(0.11, 0.11, 0.3)
const MAGAZINE: Vector3 = Vector3(0.09, 0.2, 0.12)
const MAGAZINE_COLOR: int = 0x8d98ad
const SHOULDER: Vector3 = Vector3(-0.22, 1.18, 0.05)
## 左手を引っ込めておく、腰の前の所。手は胴に隠れる
const POCKET: Vector3 = Vector3(-0.1, 0.84, -0.14)
## 弾倉の底。銃から見た位置
const MAGAZINE_AT: Vector3 = Vector3(0.0, -0.2, -0.04)
## 撃った瞬間の光を見せる秒
const FLASH_SECONDS: float = 0.06
## これより遠くへ一度に動いたら、復活や通信の途切れによる飛び移りとみなし、動きをつながない(m)
const JUMP_CUT: float = 2.5

## 作ったときの見た目。変わったら、作り直してもらう
var look: SkinLook

var _upper: Node3D = Node3D.new() # 胴から上。しゃがむと丸ごと下がる
var _torso: Node3D = Node3D.new() # 滑るときに反るのは胴だけ。頭は当たり判定と同じ、足元の真上に置く
var _legs: Node3D = Node3D.new() # 腰。動く向きへ回る
var _left: Node3D = Node3D.new() # 付け根を軸に、歩くと前後に振れ、しゃがむと前へ折れる
var _right: Node3D = Node3D.new()
var _head: Node3D = Node3D.new()
var _grip: Node3D = Node3D.new() # 銃を持つ所。頭と同じ所にあり、見ている上下の向きへ回る
var _gun: MeshInstance3D
var _gun_rest: Vector3 # いつもの持ち方での、銃の位置
var _muzzle: Vector3 # 銃から見た銃口
var _flash: MeshInstance3D # 撃った瞬間の、銃口の光
var _flash_left: float = 0.0
var _hand: Node3D = Node3D.new() # リロードの間だけ出す左手。胴の中から伸びる
var _magazine: MeshInstance3D
var _materials: Array[StandardMaterial3D] = []
var _lines: Array[MeshInstance3D] = [] # 敵の本人の輪郭の線。無敵の間は薄くする
var _guarded: bool = false
var _wanted: bool = false # 懸賞金がかかっている本人か。線の色が変わる
var _gait: Gait = Gait.new()
var _leap: Leap = Leap.new()
var _hold: GunHold = GunHold.new()
var _slide: float = 0.0 # 滑る姿勢になっている度合い
var _last: Snapshot.PlayerView = null
var _now: float = 0.0


## enemy は、見ている人の敵か。敵なら、本人は赤、分身はオレンジの線で縁取る。
func _init(p: Snapshot.PlayerView, enemy: bool = false) -> void:
	look = SkinLook.seen(p)
	var legs: StandardMaterial3D = _paint(p, SkinArt.Part.LEGS, LEG_COLOR)
	_torso.add_child(Shapes.box(TORSO, Shapes.lit(p.color) if p.skin == Skins.PLAIN else SkinArt.material(p.skin, SkinArt.Part.TORSO, p.tint), WAIST))
	for leg: Node3D in [_left, _right]:
		leg.position.x = -0.18 if leg == _left else 0.18
		leg.add_child(Shapes.box(LEG, legs, Vector3(0.0, -0.33, 0.0)))
		_legs.add_child(leg)
	_head.position.y = Rules.EYE
	_head.add_child(Shapes.box(HEAD, _paint(p, SkinArt.Part.HEAD, SKIN_COLOR), Vector3.ZERO))
	_head.add_child(Shapes.box(EYES, Shapes.lit(EYES_COLOR), EYES_AT) if p.skin == Skins.PLAIN else SkinArt.eyes(p.skin, p.tint))
	_gun = GunArt.carried(p.skin, p.tint)
	_gun_rest = _gun.position
	_muzzle = GunArt.carried_muzzle(p.skin)
	_grip.position.y = Rules.EYE
	_grip.add_child(_gun)
	_hand.visible = false
	_hand.add_child(Shapes.box(HAND, _paint(p, SkinArt.Part.LEGS, SKIN_COLOR), Vector3(0.0, 0.0, HAND.z / 2.0)))
	_magazine = Shapes.box(MAGAZINE, Shapes.lit(MAGAZINE_COLOR), Vector3(0.0, 0.08, -0.02))
	_hand.add_child(_magazine)
	_upper.add_child(_torso)
	_upper.add_child(_head)
	_upper.add_child(_grip)
	_upper.add_child(_hand)
	add_child(_upper)
	add_child(_legs)
	for part: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		_materials.append(part.material_override as StandardMaterial3D)
	_flash = Shapes.box(Vector3.ONE * 0.12, Shapes.flat(0xffe27a), _muzzle) # 素材は、無敵で光らせる体の部品には入れない
	_flash.visible = false
	_gun.add_child(_flash)
	if enemy:
		var clone: bool = p.owner != 0
		var lines: Array[MeshInstance3D] = []
		for part: Node3D in [_torso, _left, _right, _head]: # 目の線と銃は縁取らない。体の前に重なって、輪郭が読みにくくなる
			lines.append(_outline(part, clone))
			part.add_child(lines[-1])
		if not clone:
			_lines = lines


## 体の部品の素材。いつもの姿は単色(rgb)で、ほかのスキンは絵を貼る。
static func _paint(p: Snapshot.PlayerView, part: SkinArt.Part, rgb: int) -> StandardMaterial3D:
	return SkinArt.paint(rgb, p.tint) if p.skin == Skins.PLAIN else SkinArt.material(p.skin, part, p.tint)


## 体の部品 part の、初めの箱を縁取る線。部品の動きに付いていく。
static func _outline(part: Node3D, clone: bool) -> MeshInstance3D:
	var box: MeshInstance3D = part.get_child(0) as MeshInstance3D
	return Outline.around([box.transform * box.get_aabb()], clone)


## now は、p の位置を読んだ時刻(秒)。続けて呼ぶと、変わり方に合わせて体が動く。省くと、動きをつながず、その様子の姿勢にする。wanted は、懸賞金がかかっているか。
func show_state(p: Snapshot.PlayerView, now: float = -1.0, wanted: bool = false) -> void:
	visible = p.alive
	position = Vector3(p.x, p.y, p.z)
	rotation.y = p.yaw
	_advance(p, now)
	_pose(p)
	if wanted != _wanted:
		_wanted = wanted
		for line: MeshInstance3D in _lines:
			line.material_override = Outline.material(false, wanted)
	_show_guard(p.guard > 0.0, Time.get_ticks_msec() / 1000.0)


func _advance(p: Snapshot.PlayerView, now: float) -> void:
	var last: Snapshot.PlayerView = _last
	var dt: float = now - _now
	if last != null and now >= 0.0 and dt == 0.0: # 同じ時刻を2回描いただけ
		return
	_last = p
	_now = now
	_flash_left -= maxf(dt, 0.0)
	_flash.visible = _flash_left > 0.0
	if now < 0.0 or dt < 0.0 or last == null or not p.alive or last.life != p.life or last.warp != p.warp or Vector3(p.x - last.x, p.y - last.y, p.z - last.z).length() > JUMP_CUT:
		_gait = Gait.new()
		_leap.settle(p)
		_hold.settle(p)
		_slide = 1.0 if p.sliding else 0.0
		return
	_gait.advance(p, last, dt)
	_leap.advance(p, last, dt)
	_hold.advance(p, dt)
	_slide = lerpf(_slide, 1.0 if p.sliding else 0.0, 1.0 - exp(-20.0 * dt))


func _pose(p: Snapshot.PlayerView) -> void:
	var still: float = 1.0 - _slide
	var sway: float = _gait.bob() * (1.0 - 0.5 * _hold.aim) - _leap.squat
	_upper.position.y = sway - Rules.CROUCH_DROP * p.crouch
	# 傾きは胴の真ん中を軸にし、頭と腰の下からはみ出さないようにする
	var lean: float = (_gait.lean() + _leap.lean() + 0.08 * _hold.aim) * still
	var twist: float = (_gait.twist() * (1.0 - 0.7 * _hold.aim) - 0.25 * _hold.aim) * still
	var tilt: Basis = Basis.from_euler(Vector3(-lean, twist, 0.0))
	_torso.transform = Transform3D(Basis(Vector3.RIGHT, 0.15 * p.crouch * _slide), Vector3.ZERO) * Transform3D(tilt, WAIST - tilt * WAIST)
	_legs.position = Vector3(0.0, 0.66 - 0.5 * p.crouch + sway, sin(lean) * TORSO.y / 2.0)
	_legs.rotation.y = _gait.hips * still
	_pose_leg(_left, 1.0, p)
	_pose_leg(_right, -1.0, p)
	_head.position = Vector3(0.0, Rules.EYE, 0.0) + GunHold.AIM_HEAD * _hold.aim
	_head.rotation = Vector3(p.pitch, 0.0, GunHold.AIM_TILT * _hold.aim)
	_grip.rotation.x = p.pitch * (1.0 - 0.8 * _hold.lowered) # 弾を入れ替える間は、左手の届く所に下ろす
	# 胴をひねると角が横へ出るので、銃が埋まらないよう、その分だけ外へ逃がす
	_gun.transform = _hold.gun(_gun_rest + Vector3(TORSO.z / 2.0 * absf(sin(twist)) * 1.1 * (1.0 - _hold.aim), 0.0, 0.0))
	_pose_hand()


## side は、左脚なら 1、右脚なら -1。上げた脚は胴の中へ入るので、長さは変えない。
func _pose_leg(leg: Node3D, side: float, p: Snapshot.PlayerView) -> void:
	var still: float = 1.0 - _slide
	var stance: float = 0.14 * side * _hold.aim * (1.0 - _gait.pace) * (1.0 - _leap.air) # 構えて止まっている間は、左足を前に出す
	var swing: float = (_gait.swing(side) + (_leap.swing(side) + stance) * (1.0 - p.crouch)) * still
	var lift: float = (_gait.lift(side) + _leap.lift(side)) * still
	# 沈んだり脚を開いたりしたときに、足が地面に潜らない高さまで上げる
	var reach: float = LEG.y * cos(swing) + LEG.z / 2.0 * absf(sin(swing))
	lift = maxf(lift, (reach - _legs.position.y) * (1.0 - _leap.air) * (1.0 - p.crouch) * still)
	leg.position.y = lift
	leg.position.z = -_gait.shuffle(side) * still
	leg.rotation.x = PI / 2.0 * p.crouch + swing
	leg.scale.y = lerpf(1.0 - 0.35 * p.crouch, 1.3, _slide)


## リロードの左手。胴の中から伸びて弾倉を外し、胴の中で新しいものに替えて、はめ直す。
func _pose_hand() -> void:
	var reach: float = _hold.hand()
	_hand.visible = reach > 0.0
	if not _hand.visible:
		return
	_magazine.visible = _hold.holding()
	var at: Vector3 = POCKET.lerp(_grip.transform * (_gun.transform * MAGAZINE_AT), reach)
	_hand.transform = Transform3D(Basis.looking_at(at - SHOULDER), at)


## 銃口の、いまの位置。
func muzzle() -> Vector3:
	return _gun.global_transform * _muzzle


## 撃った瞬間に、銃口を光らせる。heavy は、弾をまとめて撃ったか。
func flash(heavy: bool) -> void:
	_flash_left = FLASH_SECONDS
	_flash.scale = Vector3.ONE * (2.0 if heavy else 1.0)
	_flash.visible = true


## 無敵の間の、体と輪郭の線の濃さ。wave は 0 から 1。
static func guard_opacity(wave: float) -> float:
	return 0.35 + 0.3 * wave


## 復活後の無敵。体を水色に光らせ、1秒に1回ほどの速さで透け方を変える。輪郭の線も同じだけ透けさせる。now は秒。
func _show_guard(on: bool, now: float) -> void:
	if not on and not _guarded:
		return
	_guarded = on
	var wave: float = 0.5 + 0.5 * sin(now * TAU)
	for line: MeshInstance3D in _lines:
		line.material_override = Outline.guarded_material(guard_opacity(wave), _wanted) if on else Outline.material(false, _wanted)
	for material: StandardMaterial3D in _materials:
		glow(material, on, wave)


## 素材を、無敵の水色に光らせるか、元に戻す。wave は透け方と明るさの波で、0 から 1。
static func glow(material: StandardMaterial3D, on: bool, wave: float) -> void:
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if on else BaseMaterial3D.TRANSPARENCY_DISABLED
	# 透けていても奥行きを残し、輪郭の線より先に描いて、線が体の中に透けないようにする
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS if on else BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	material.render_priority = -1 if on else 0
	material.albedo_color.a = guard_opacity(wave) if on else 1.0
	material.emission_enabled = on
	material.emission = Shapes.color(Shapes.GUARD_COLOR)
	material.emission_energy_multiplier = 0.45 + 0.4 * wave

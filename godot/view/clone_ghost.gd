class_name CloneGhost
extends Ghost
## 自分の分身の影。残り体力が分身の満タン(Clone.max_hp)なら水色、半分なら黄緑、少なければ黄色で、間はなめらかに変わる。
## 敵の線(Outline)の赤とオレンジには近づけない。

const FULL: int = 0x1ff2ff
const HALF: int = 0x8cff1e
const LOW: int = 0xffff2e
## 満タンに対する体力の割合が、ここまで減ると黄色になりきる
const LOW_AT: float = 0.2

var _fill: StandardMaterial3D = Ghost.material(FULL)
var _edge: StandardMaterial3D = Ghost.material(FULL)


func _init() -> void:
	_fill.albedo_color.a = ArenaView.GHOST_FILL
	_edge.albedo_color.a = 1.0 # 輪郭は透けさせない
	for made: StandardMaterial3D in [_fill, _edge]:
		made.render_priority = 1 # サーチの影と重なったら、上に描く
	super(_fill, _edge)


func show_hp(hp: int) -> void:
	var now: Color = color_of(float(hp) / Clone.max_hp())
	_fill.albedo_color = Color(now, _fill.albedo_color.a)
	_edge.albedo_color = Color(now, _edge.albedo_color.a)


## share は、満タンを 1 とした残り体力。
static func color_of(share: float) -> Color:
	if share >= 0.5:
		return Shapes.color(HALF).lerp(Shapes.color(FULL), clampf(inverse_lerp(0.5, 1.0, share), 0.0, 1.0))
	return Shapes.color(LOW).lerp(Shapes.color(HALF), clampf(inverse_lerp(LOW_AT, 0.5, share), 0.0, 1.0))

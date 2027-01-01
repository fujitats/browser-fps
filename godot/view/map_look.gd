class_name MapLook
extends RefCounted
## マップごとの空・光・地面の明るさ。箱の明るさは、それぞれのマップの形(core/map_….gd)が持つ。
## マップには色を付けない。光に色を付けると地形も色づくので、光も無彩色にする。

var sky: int
var ambient: int
var ambient_energy: float
var sun: int
var sun_energy: float
## 太陽のある向き
var sun_at: Vector3
var ground: int
var grid: int
## 箱の輪郭の線
var edge: int
## 霧が濃くなり始める距離と、見えなくなる距離(m)。マップの端から端まで(対角で約88m)でも、相手の姿が残る濃さにする
var fog_begin: float = 50.0
var fog_end: float = 113.0


static func of(number: int) -> MapLook:
	var look: MapLook = MapLook.new()
	match number:
		2: # 塩の段丘。照り返しで明るい、昼の塩田
			look.sky = 0xdddddd
			look.ambient = 0xf0f0f0
			look.ambient_energy = 0.62
			look.sun = 0xf3f3f3
			look.sun_energy = 0.55
			look.sun_at = Vector3(-14.0, 20.0, 9.0)
			look.ground = 0x6c6c6c
			look.grid = 0x7c7c7c
			look.edge = 0x484848
			look.fog_begin = 60.0
			look.fog_end = 130.0
		3: # 織り路地。日の落ちた後の、薄明かり
			look.sky = 0x545454
			look.ambient = 0xdcdcdc
			look.ambient_energy = 0.8
			look.sun = 0xcbcbcb
			look.sun_energy = 0.6
			look.sun_at = Vector3(12.0, 16.0, -20.0)
			look.ground = 0x6c6c6c
			look.grid = 0x7c7c7c
			look.edge = 0x1e1e1e
			look.fog_begin = 35.0
			look.fog_end = 120.0
		_: # 屋上の町。曇りのない昼
			look.sky = 0xb1b1b1
			look.ambient = 0xc9c9c9
			look.ambient_energy = 0.6
			look.sun = 0xffffff
			look.sun_energy = 0.5
			look.sun_at = Vector3(10.0, 25.0, 6.0)
			look.ground = 0x868686
			look.grid = 0x727272
			look.edge = 0x242424
	return look

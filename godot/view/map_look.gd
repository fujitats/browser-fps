class_name MapLook
extends RefCounted
## マップごとの空・光・地面の色。箱の色は、それぞれのマップの形(core/map_….gd)が持つ。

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
			look.sky = 0xf3d9c0
			look.ambient = 0xffeee0
			look.ambient_energy = 0.62
			look.sun = 0xfff2dc
			look.sun_energy = 0.55
			look.sun_at = Vector3(-14.0, 20.0, 9.0)
			look.ground = 0x7dbdb8
			look.grid = 0x92cdc7
			look.edge = 0x8f5f5a
			look.fog_begin = 60.0
			look.fog_end = 130.0
		3: # 織り路地。日の落ちた後の、青い薄明かり
			look.sky = 0x2b3160
			look.ambient = 0xb4bdf0
			look.ambient_energy = 0.75
			look.sun = 0xffc08a
			look.sun_energy = 0.6
			look.sun_at = Vector3(12.0, 16.0, -20.0)
			look.ground = 0x5a5f7c
			look.grid = 0x6a7090
			look.edge = 0x171b36
			look.fog_begin = 35.0
			look.fog_end = 120.0
		_: # 屋上の町。曇りのない昼
			look.sky = 0x8fb6d8
			look.ambient = 0xc4c9d4
			look.ambient_energy = 0.6
			look.sun = 0xffffff
			look.sun_energy = 0.5
			look.sun_at = Vector3(10.0, 25.0, 6.0)
			look.ground = 0x7d8790
			look.grid = 0x6a737f
			look.edge = 0x1d2433
	return look

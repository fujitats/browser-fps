class_name RoadData
extends Resource
## 前もって作った、1つのマップのボットの道。地点は升目の順に並び、つながりは地点の順に並ぶ。

@export var x: PackedFloat64Array
@export var y: PackedFloat64Array
@export var z: PackedFloat64Array
## 升目ごと・地点ごとの、並びの終わりの番号
@export var cells_end: PackedInt32Array
@export var links_end: PackedInt32Array
## 行ける先の地点・跳ぶなら 1・道のり
@export var to: PackedInt32Array
@export var jump: PackedByteArray
@export var cost: PackedFloat64Array
## 地点ごとの印。意味は Nav.Roads と同じ
@export var mutual: PackedByteArray
@export var within_reach: PackedByteArray


static func path_of(number: int) -> String:
	return "res://assets/roads/map%d.res" % number

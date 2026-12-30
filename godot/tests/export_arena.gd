extends SceneTree
## 今のマップを tests/golden/arena.json に書き出す。tools/golden.mjs が、JS 版の計算をこの地形の上で動かすために読む。
## 使い方: godot --headless --path godot -s tests/export_arena.gd （続けて node tools/golden.mjs）

const PATH: String = "res://tests/golden/arena.json"


func _init() -> void:
	var file: FileAccess = FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(record(), "", false, true) + "\n")
	quit()


## 記録の形。座標の並びは JS 版の地形に合わせる(巡回地点は x, z, 高さ)。
static func record() -> Dictionary:
	var spawns: Array = Arena.spawns.map(func(s: Vector2i) -> Array: return [s.x, s.y])
	var waypoints: Array = []
	for i: int in range(0, Arena.waypoints.size(), 3):
		waypoints.append([Arena.waypoints[i], Arena.waypoints[i + 2], Arena.waypoints[i + 1]])
	var boxes: Array = Arena.boxes.map(func(b: MapBox) -> Array: return [b.x0, b.y0, b.z0, b.x1, b.y1, b.z1, b.color])
	return {"half": Arena.HALF, "spawns": spawns, "waypoints": waypoints, "boxes": boxes}

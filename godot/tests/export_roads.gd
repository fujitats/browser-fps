extends SceneTree
## すべてのマップのボットの道を作り、assets/roads/ に書き出す。マップの形か、歩く・跳ぶ動きを変えたときに流す。
## 使い方: godot --headless --path godot -s tests/export_roads.gd


func _init() -> void:
	DirAccess.make_dir_recursive_absolute("res://assets/roads")
	for i: int in Arena.COUNT:
		var number: int = Arena.FIRST + i
		var error: Error = ResourceSaver.save(RoadBuilder.build(number), RoadData.path_of(number), ResourceSaver.FLAG_COMPRESS)
		if error != OK:
			push_error("マップ%d の道を書き出せません: %s" % [number, error_string(error)])
			quit(1)
			return
	quit()

class_name SavePath
extends RefCounted
## この PC かブラウザの中に残すファイルの置き場所。
## Godot に -s で台本(テスト・書き出し)を動かさせている間は、手元で遊んで保存したものを読み書きしないよう、一時フォルダーにする。テストの流し方には頼らない。

static var _temp: DirAccess = null


static func of(file: String) -> String:
	if not _runs_script(OS.get_cmdline_args()):
		return "user://" + file
	if _temp == null: # 終わると消える
		_temp = DirAccess.create_temp("blockarena-script")
	return _temp.get_current_dir().path_join(file)


static func _runs_script(arguments: PackedStringArray) -> bool:
	return arguments.has("-s") or arguments.has("--script")

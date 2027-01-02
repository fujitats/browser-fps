extends GutTest
## テストや書き出しの台本が、手元で遊んで保存した設定を読み書きしないこと。


func test_台本を流している間は_手元の保存先を使わない() -> void:
	assert_true(SavePath._runs_script(OS.get_cmdline_args()), "どんな流し方でも -s は付く")
	for file: String in ["settings.cfg", "debug_rules.json"]:
		var path: String = SavePath.of(file)
		assert_false(path.begins_with("user://") or path.begins_with(OS.get_user_data_dir()), path)
		assert_eq(path.get_file(), file)
		assert_true(DirAccess.dir_exists_absolute(path.get_base_dir()))


func test_ふつうに遊ぶときは_手元の保存先を使う() -> void:
	for arguments: Array in [[], ["--path", "godot"], ["res://main.tscn"]]:
		assert_false(SavePath._runs_script(PackedStringArray(arguments)), str(arguments))


func test_ゲーム名を変えても_前からの保存先を使い続ける() -> void:
	assert_true(OS.get_user_data_dir().to_lower().ends_with("/godot/app_userdata/ブロックアリーナ"), OS.get_user_data_dir())

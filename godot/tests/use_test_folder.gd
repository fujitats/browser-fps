extends GutHookScript
## テストの前に、設定の保存先を一時フォルダーに変える。手元で遊んで保存した設定を、テストが読んだり消したりしないようにする。
## .gutconfig.json の pre_run_script が呼ぶ。フォルダーは、テストが終わると消える。

static var _folder: DirAccess = null


func run() -> void:
	_folder = DirAccess.create_temp("blockarena-test")
	Settings.path = _folder.get_current_dir().path_join("settings.cfg")
	TuningStore.path = _folder.get_current_dir().path_join("debug_rules.json")

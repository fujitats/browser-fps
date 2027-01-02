class_name TuningStore
extends RefCounted
## デバッグの画面で変えた数値の保存。Web ではブラウザの中に残る。ふつうの設定(Settings)とは別にし、デバッグで開いたときだけ読む。

## 保存先。変えるのは、手元の設定を守るためのテスト(tests/use_test_folder.gd)だけ
static var path: String = SavePath.of("debug_rules.json")


## 保存がないか、壊れていれば空(すべて既定)。
static func read() -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var reading: Tuning.Reading = Tuning.from_text(FileAccess.get_file_as_string(path))
	return reading.values if reading != null else {}


static func save(values: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file != null: # 保存できない環境でも、覚えられないだけで使える
		file.store_string(JSON.stringify(values))

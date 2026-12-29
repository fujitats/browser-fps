class_name Settings
extends RefCounted
## 次に開いたときも使う設定。Web ではブラウザの中に残る。保存できない環境でも、覚えられないだけで遊べる。

const PATH: String = "user://settings.cfg"
const SECTION: String = "player"

var player_name: String = ""
## 照準の形。false は点、true は真ん中の空いた十字
var cross_reticle: bool = false


static func read() -> Settings:
	var settings: Settings = Settings.new()
	var file: ConfigFile = ConfigFile.new()
	if file.load(PATH) == OK:
		settings.player_name = str(file.get_value(SECTION, "name", ""))
		settings.cross_reticle = str(file.get_value(SECTION, "reticle", "dot")) == "cross"
	return settings


func save() -> void:
	var file: ConfigFile = ConfigFile.new()
	file.set_value(SECTION, "name", player_name)
	file.set_value(SECTION, "reticle", "cross" if cross_reticle else "dot")
	file.save(PATH)

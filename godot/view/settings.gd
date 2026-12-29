class_name Settings
extends RefCounted
## 次に開いたときも使う設定。Web ではブラウザの中に残る。保存できない環境でも、覚えられないだけで遊べる。

const PATH: String = "user://settings.cfg"
const SECTION: String = "player"
const VOLUME_SECTION: String = "volume"
const DEFAULT_VOLUME: int = 80
const DISPLAY_SECTION: String = "display"
## 上下の視野の角度(度)。16:9 の画面では、横に約79〜137度(初めは約107度)
const MIN_FOV: int = 50
const MAX_FOV: int = 110
const DEFAULT_FOV: int = 75
## 最大FPS の選択肢。0 は自動で、ディスプレイの速さまで出す
const AUTO_FPS: int = 0
const FPS_CHOICES: Array[int] = [AUTO_FPS, 30, 60, 120, 144, 240]

enum Volume { MASTER, EFFECTS }

var player_name: String = ""
## 照準の形。false は点、true は真ん中の空いた十字
var cross_reticle: bool = false
## 音量。0〜100
var volumes: Dictionary[Volume, int] = {Volume.MASTER: DEFAULT_VOLUME, Volume.EFFECTS: DEFAULT_VOLUME}
var fov: int = DEFAULT_FOV
var max_fps: int = AUTO_FPS


static func read() -> Settings:
	var settings: Settings = Settings.new()
	var file: ConfigFile = ConfigFile.new()
	if file.load(PATH) == OK:
		settings.player_name = str(file.get_value(SECTION, "name", ""))
		settings.cross_reticle = str(file.get_value(SECTION, "reticle", "dot")) == "cross"
		for kind: Volume in settings.volumes:
			settings.volumes[kind] = _volume(file.get_value(VOLUME_SECTION, _key(kind), DEFAULT_VOLUME))
		settings.fov = _fov(file.get_value(DISPLAY_SECTION, "fov", DEFAULT_FOV))
		settings.max_fps = _max_fps(file.get_value(DISPLAY_SECTION, "max_fps", AUTO_FPS))
	return settings


func save() -> void:
	var file: ConfigFile = ConfigFile.new()
	file.set_value(SECTION, "name", player_name)
	file.set_value(SECTION, "reticle", "cross" if cross_reticle else "dot")
	for kind: Volume in volumes:
		file.set_value(VOLUME_SECTION, _key(kind), volumes[kind])
	file.set_value(DISPLAY_SECTION, "fov", fov)
	file.set_value(DISPLAY_SECTION, "max_fps", max_fps)
	file.save(PATH)


static func _key(kind: Volume) -> String:
	return (Volume.find_key(kind) as String).to_lower()


## 保存した値が壊れていれば、初めの音量に戻す。
static func _volume(saved: Variant) -> int:
	if (saved is int or saved is float) and saved >= 0 and saved <= 100:
		return int(saved)
	return DEFAULT_VOLUME


static func _fov(saved: Variant) -> int:
	if (saved is int or saved is float) and saved >= MIN_FOV and saved <= MAX_FOV:
		return int(saved)
	return DEFAULT_FOV


static func _max_fps(saved: Variant) -> int:
	return saved if saved is int and FPS_CHOICES.has(saved) else AUTO_FPS

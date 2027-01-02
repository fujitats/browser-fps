class_name Settings
extends RefCounted
## 次に開いたときも使う設定。Web ではブラウザの中に残る。保存できない環境でも、覚えられないだけで遊べる。

## 保存先。変えるのは、手元の設定を守るためのテスト(tests/use_test_folder.gd)だけ。それを通らずに流しても、SavePath が守る
static var path: String = SavePath.of("settings.cfg")
const SECTION: String = "player"
const VOLUME_SECTION: String = "volume"
const DEFAULT_VOLUME: int = 80
const DISPLAY_SECTION: String = "display"
## 横の視野の角度(度)。初めの値は、16:9 の画面で上下75度に当たる
const MIN_FOV: float = 80.0
const MAX_FOV: float = 120.0
const DEFAULT_FOV: float = 107.5
const FOV_STEP: float = 0.5
## 最大FPS の選択肢。0 は自動で、ディスプレイの速さまで出す
const AUTO_FPS: int = 0
const FPS_CHOICES: Array[int] = [AUTO_FPS, 30, 60, 120, 144, 240]
const MOUSE_SECTION: String = "mouse"
## マウスの感度。初めの速さに掛ける倍率
const MIN_SENSITIVITY: float = 0.1
const MAX_SENSITIVITY: float = 3.0
const DEFAULT_SENSITIVITY: float = 1.0
const SENSITIVITY_STEP: float = 0.01

## ボットの強さを保存するときの名前
const BOT_LEVEL_KEYS: Dictionary[BotStrength.Level, String] = {BotStrength.Level.WEAK: "weak", BotStrength.Level.NORMAL: "normal", BotStrength.Level.STRONG: "strong"}

enum Volume { MASTER, EFFECTS }
## SCOPE は、スコープ中だけ NORMAL に重ねて掛ける
enum Sensitivity { NORMAL, SCOPE }

var player_name: String = ""
## スキン(Skins)の番号。保存するのは名前なので、並びが変わっても同じものになる
var skin: int = Skins.PLAIN
## 照準の形。false は点、true は真ん中の空いた十字
var cross_reticle: bool = false
## 選んでいるスキル
var skill: Skill.Kind = Skill.Kind.SCAN
## 音量。0〜100
var volumes: Dictionary[Volume, int] = {Volume.MASTER: DEFAULT_VOLUME, Volume.EFFECTS: DEFAULT_VOLUME}
var fov: float = DEFAULT_FOV
var max_fps: int = AUTO_FPS
var sensitivities: Dictionary[Sensitivity, float] = {Sensitivity.NORMAL: DEFAULT_SENSITIVITY, Sensitivity.SCOPE: DEFAULT_SENSITIVITY}
var bot_level: BotStrength.Level = BotStrength.DEFAULT
## 自分が作る部屋と、1人で遊ぶときのルール
var room: RoomRules = RoomRules.new()


static func read() -> Settings:
	var settings: Settings = Settings.new()
	var file: ConfigFile = ConfigFile.new()
	if file.load(path) == OK:
		settings.player_name = str(file.get_value(SECTION, "name", ""))
		settings.skin = Skins.from_key(str(file.get_value(SECTION, "skin", "")))
		settings.skill = Skill.from_key(str(file.get_value(SECTION, "skill", "")))
		settings.cross_reticle = str(file.get_value(SECTION, "reticle", "dot")) == "cross"
		for kind: Volume in settings.volumes:
			settings.volumes[kind] = _volume(file.get_value(VOLUME_SECTION, _key(kind), DEFAULT_VOLUME))
		if file.has_section_key(DISPLAY_SECTION, "horizontal_fov"):
			settings.fov = _fov(file.get_value(DISPLAY_SECTION, "horizontal_fov"))
		else:
			settings.fov = _fov_from_vertical(file.get_value(DISPLAY_SECTION, "fov", 75))
		settings.max_fps = _max_fps(file.get_value(DISPLAY_SECTION, "max_fps", AUTO_FPS))
		for kind: Sensitivity in settings.sensitivities:
			settings.sensitivities[kind] = _sensitivity(file.get_value(MOUSE_SECTION, _sensitivity_key(kind), DEFAULT_SENSITIVITY))
		settings.bot_level = _bot_level(file.get_value(SECTION, "bot_level", ""))
		settings.room = RoomRules.from_dict(file.get_value(SECTION, "room", {}))
	return settings


func save() -> void:
	var file: ConfigFile = ConfigFile.new()
	file.set_value(SECTION, "name", player_name)
	file.set_value(SECTION, "skin", Skins.KEYS[skin])
	file.set_value(SECTION, "skill", Skill.KEYS[skill])
	file.set_value(SECTION, "reticle", "cross" if cross_reticle else "dot")
	file.set_value(SECTION, "bot_level", BOT_LEVEL_KEYS[bot_level])
	file.set_value(SECTION, "room", room.to_dict())
	for kind: Volume in volumes:
		file.set_value(VOLUME_SECTION, _key(kind), volumes[kind])
	file.set_value(DISPLAY_SECTION, "horizontal_fov", fov)
	file.set_value(DISPLAY_SECTION, "max_fps", max_fps)
	for kind: Sensitivity in sensitivities:
		file.set_value(MOUSE_SECTION, _sensitivity_key(kind), sensitivities[kind])
	file.save(path)


static func _key(kind: Volume) -> String:
	return (Volume.find_key(kind) as String).to_lower()


## 保存した値が壊れていれば、初めの音量に戻す。
static func _volume(saved: Variant) -> int:
	if (saved is int or saved is float) and saved >= 0 and saved <= 100:
		return int(saved)
	return DEFAULT_VOLUME


static func _fov(saved: Variant) -> float:
	if (saved is int or saved is float) and saved >= MIN_FOV and saved <= MAX_FOV:
		return snappedf(saved, FOV_STEP)
	return DEFAULT_FOV


## 前は上下の角度(50〜110度)で保存していた。16:9 の画面での横の角度に読み替え、範囲の外なら端に寄せる。
static func _fov_from_vertical(saved: Variant) -> float:
	if (saved is int or saved is float) and saved >= 50 and saved <= 110:
		var across: float = rad_to_deg(2.0 * atan(tan(deg_to_rad(saved) / 2.0) * 16.0 / 9.0))
		return clampf(snappedf(across, FOV_STEP), MIN_FOV, MAX_FOV)
	return DEFAULT_FOV


static func _sensitivity_key(kind: Sensitivity) -> String:
	return (Sensitivity.find_key(kind) as String).to_lower()


static func _sensitivity(saved: Variant) -> float:
	if (saved is int or saved is float) and saved >= MIN_SENSITIVITY and saved <= MAX_SENSITIVITY:
		return snappedf(saved, SENSITIVITY_STEP)
	return DEFAULT_SENSITIVITY


static func _bot_level(saved: Variant) -> BotStrength.Level:
	var level: Variant = BOT_LEVEL_KEYS.find_key(saved) if saved is String else null
	return BotStrength.DEFAULT if level == null else level


static func _max_fps(saved: Variant) -> int:
	return saved if saved is int and FPS_CHOICES.has(saved) else AUTO_FPS

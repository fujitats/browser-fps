class_name SkinLook
extends RefCounted
## ある人の見た目を表す、スキンと色違いの番号の組。名前と一緒に運び、画面は名前の左に顔を出す。

var skin: int
var tint: int


func _init(p_skin: int = Skins.PLAIN, p_tint: int = 0) -> void:
	skin = p_skin
	tint = p_tint


static func of(player: Fighter) -> SkinLook:
	return SkinLook.new(player.skin, player.tint)


static func seen(player: Snapshot.PlayerView) -> SkinLook:
	return SkinLook.new(player.skin, player.tint)

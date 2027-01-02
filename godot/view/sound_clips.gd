class_name SoundClips
extends RefCounted
## 録音の素材(assets/sounds)。どのファイルがあり、どう波形に戻すかを知っているのはここだけ。
## 出どころとライセンスは tools/sounds/README.md にある。

enum Kind {
	SHOT, SHOT_FAR, HEAVY, HEAVY_FAR, RELOAD, BOLT, CLICK, CLOTH, STEP_STONE, STEP_WOOD, STEP_METAL, THUD, SLIDE, WALL, FLESH, HEAD, GONG, BAT, SPLAT, BOOM, EAT,
}

const FOLDER: String = "res://assets/sounds/"
## ファイルの名前と、録音の数。2つ以上あれば、名前に _1 からの番号が付く
const FILES: Dictionary[Kind, Array] = {
	Kind.SHOT: ["shot", 4], Kind.SHOT_FAR: ["shot_far", 3], Kind.HEAVY: ["heavy", 2], Kind.HEAVY_FAR: ["heavy_far", 2],
	Kind.RELOAD: ["reload", 1], Kind.BOLT: ["bolt", 1], Kind.CLICK: ["click", 1], Kind.CLOTH: ["cloth", 3],
	Kind.STEP_STONE: ["step_stone", 6], Kind.STEP_WOOD: ["step_wood", 5], Kind.STEP_METAL: ["step_metal", 5],
	Kind.THUD: ["thud", 2], Kind.SLIDE: ["slide", 1], Kind.WALL: ["wall", 3], Kind.FLESH: ["flesh", 3], Kind.HEAD: ["head", 3], Kind.GONG: ["gong", 1],
	Kind.BAT: ["bat", 3], Kind.SPLAT: ["splat", 3], Kind.BOOM: ["boom", 2], Kind.EAT: ["eat", 3],
}


static func count(kind: Kind) -> int:
	return FILES[kind][1]


static func path(kind: Kind, index: int) -> String:
	return FOLDER + str(FILES[kind][0]) + ("_%d" % (index + 1) if count(kind) > 1 else "") + ".ogg"


## SoundSynth.RATE のモノラルの波形。speed は回す速さで、2 なら1オクターブ高く、半分の長さになる。読めなければ空で、その音が鳴らないだけで遊べる。
static func samples(kind: Kind, index: int, speed: float = 1.0) -> PackedFloat32Array:
	var made: PackedFloat32Array = PackedFloat32Array()
	var stream: AudioStreamOggVorbis = load(path(kind, index)) as AudioStreamOggVorbis
	if stream == null:
		push_warning("音の素材を読めません: " + path(kind, index))
		return made
	var playback: AudioStreamPlayback = stream.instantiate_playback()
	playback.start()
	# 再生する機械の周波数に合わせて伸び縮みするので、その分を打ち消す
	var frames: PackedVector2Array = playback.mix_audio(AudioServer.get_mix_rate() / SoundSynth.RATE * speed, int(stream.get_length() * SoundSynth.RATE / speed))
	made.resize(frames.size())
	for i: int in frames.size():
		made[i] = frames[i].x
	return made

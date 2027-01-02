extends "res://tests/export_heavy_shot.gd"
## 体を吸収した音を、試合で鳴るときと同じ大きさ・残響・音割れの防止を通して、聞き比べられる wav に書き出す。
## 使い方: godot --headless --path godot -s tests/export_absorb_sound.gd -- <書き出すフォルダー>

const LONG: float = 1.8
## [ファイルの名前, スキン, 聞く人からの遠さ(0 は自分), 壁の向こうか, 屋根の下か, 足音を重ねる秒]
const ABSORBS: Array[Array] = [
	["eat_own", "plain", 0.0, false, false], ["eat_other_4m", "plain", 4.0, false, false],
	["eat_other_10m", "plain", 10.0, false, false], ["eat_own_steps", "plain", 0.0, false, false, [0.1, 0.5, 0.9, 1.3]],
]


func _initialize() -> void:
	await process_frame
	var folder: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(folder)
	for scene: Array in ABSORBS:
		var made: PackedFloat32Array = PackedFloat32Array()
		for take: int in SoundClips.count(SoundClips.Kind.EAT):
			var x: PackedFloat32Array = _play(SoundCue.Name.ABSORB, scene, take)
			x.resize(int(LONG * SoundSynth.RATE))
			made.append_array(x)
		SoundSynth.stream(made, 1.0, SoundSynth.RATE, false).save_to_wav(folder.path_join(str(scene[0]) + ".wav"))
		print("%s: いちばん大きい所 %.2f" % [scene[0], SoundSynth.peak(made, 0, made.size())])
	quit()

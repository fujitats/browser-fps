class_name ShotgunSound
extends RefCounted
## ショットガンの銃声。単発の録音2つを低く回してずらして重ね、低い響きと、散弾が広がる音を足す。

## 続けて同じ音に聞こえないだけの数。作っておく波形を増やしすぎない
const VARIETY: int = 3
## スキンの音の大きさを、いつもの音にそろえる倍率。[近く, 遠く]。音を変えたら test_shotgun_sound.gd が正しい値を示す
const LEVELS: Dictionary[String, Array] = {
	"black_cat": [0.90, 0.89], "panda": [0.74, 0.83], "shark": [0.87, 0.89], "owl": [0.81, 0.86], "one_eye": [0.87, 0.87],
	"skeleton": [0.91, 0.90], "mummy": [0.88, 0.91], "ninja": [0.91, 0.91], "astronaut": [0.87, 0.87], "explorer": [0.87, 0.89],
}


static func add_to(s: SoundSpec, cue: SoundCue) -> void:
	var kind: SoundClips.Kind = SoundClips.Kind.SHOT_FAR if cue.far else SoundClips.Kind.SHOT
	var gain: float = SoundRecipes.GUN_FAR if cue.far else 1.0
	s.variety = VARIETY
	s.clip(kind, cue.take, 0.75 * gain, 0.0, 0.0, 0.62)
	s.clip(kind, cue.take + 1, 0.5 * gain, 0.012, 0.0, 0.82)
	s.tone(SoundSpec.Wave.SINE, 105, 38, 0.3, 0.55 * gain)
	s.noise(SoundSpec.Wave.BANDPASS, 1700, 380, 0.24, 0.5 * gain, 0.004, 0.003, 0.7)

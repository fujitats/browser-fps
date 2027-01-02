class_name SkillSounds
extends RefCounted
## グラップル・シールド・スピード・入れ替えの音。

## 相手が使ったときに届く距離(m)
const REACH: float = 30.0


static func add_to(s: SoundSpec, cue: SoundCue) -> void:
	var mine: bool = cue.at.is_empty()
	s.priority = SoundRecipes.OWN if mine else SoundRecipes.WORLD
	s.volume = 0.45 if mine else 0.9
	s.near = 5.0
	s.reach = INF if mine else REACH
	s.echo = 0.2
	match cue.name:
		SoundCue.Name.GRAPPLE: # 撃ち出す音、伸びるワイヤー、壁に刺さる音
			s.clip(SoundClips.Kind.BOLT, 0, 0.7)
			s.noise(SoundSpec.Wave.BANDPASS, 900, 3600, 0.16, 0.5, 0.0, 0.01, 2.0)
			s.tone(SoundSpec.Wave.TRIANGLE, 240, 620, 0.16, 0.22, 0.01, 0.01)
			s.clip(SoundClips.Kind.CLICK, 0, 0.8, 0.12)
			s.tone(SoundSpec.Wave.SINE, 190, 80, 0.12, 0.45, 0.12)
		SoundCue.Name.GRAPPLE_OFF: # 張ったワイヤーが弾けて戻る音
			s.volume *= 0.7
			s.tone(SoundSpec.Wave.TRIANGLE, 560, 210, 0.13, 0.35)
			s.noise(SoundSpec.Wave.BANDPASS, 2800, 700, 0.18, 0.35, 0.0, 0.004, 1.5)
		SoundCue.Name.SHIELD: # 硬い板が開いて、低く響く
			s.clip(SoundClips.Kind.BOLT, 0, 0.5)
			s.tone(SoundSpec.Wave.SINE, 150, 300, 0.3, 0.4, 0.02, 0.02)
			s.tone(SoundSpec.Wave.SINE, 452, 0, 0.4, 0.2, 0.06, 0.02)
			s.tone(SoundSpec.Wave.SINE, 678, 0, 0.35, 0.12, 0.09, 0.02)
		SoundCue.Name.BOOST: # 風を切って上がっていく
			s.noise(SoundSpec.Wave.BANDPASS, 300, 3200, 0.45, 0.5, 0.0, 0.15, 1.2)
			s.tone(SoundSpec.Wave.TRIANGLE, 220, 660, 0.35, 0.22, 0.0, 0.05)
		SoundCue.Name.SWAP: # 吸い込まれて、別の所で弾ける
			s.tone(SoundSpec.Wave.SINE, 980, 180, 0.16, 0.35, 0.0, 0.02)
			s.noise(SoundSpec.Wave.BANDPASS, 3000, 500, 0.16, 0.35, 0.0, 0.03, 1.5)
			s.tone(SoundSpec.Wave.TRIANGLE, 300, 900, 0.14, 0.35, 0.15)
			s.tone(SoundSpec.Wave.SINE, 120, 70, 0.16, 0.5, 0.15)

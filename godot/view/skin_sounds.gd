class_name SkinSounds
extends RefCounted
## スキンごとの足音と銃声。いつもの録音の高さを少し変え、スキンらしい短い音を1つ重ねる。
## 変わるのは音色だけで、届く距離・遠さによる小ささ・優先の順は変えない。聞こえる大きさは LEVELS でいつもの音にそろえる。

const STEPS: Array[SoundCue.Name] = [SoundCue.Name.STEP_WALK, SoundCue.Name.STEP_SPRINT, SoundCue.Name.STEP_CROUCH]
const SHOTS: Array[SoundCue.Name] = [SoundCue.Name.SHOT, SoundCue.Name.HEAVY_SHOT, SoundCue.Name.SHOTGUN]
## いつもの録音の高さの倍率。[足音, 銃声]。重いスキンは低く、軽いスキンは高い
const PITCHES: Dictionary[String, Array] = {
	"black_cat": [1.2, 1.14], "panda": [0.85, 0.88], "shark": [0.88, 0.9], "owl": [1.12, 1.04], "one_eye": [0.94, 1.08],
	"skeleton": [1.15, 1.12], "mummy": [0.86, 0.84], "ninja": [1.06, 1.18], "astronaut": [0.84, 0.95], "explorer": [0.95, 0.92],
}
## 壁の向こうでは低い音だけが残るので、重ねる音の低い所を強くすると、そのスキンだけ遠くまで聞き取りやすくなる。500Hz より下は控えめにする。
## 重ねる音の強さの倍率。[足音, 銃声]。元の録音を隠さず、聞き分けられるくらいにする
const ACCENTS: Dictionary[String, Array] = {
	"black_cat": [2.6, 1.55], "panda": [1.5, 1.0], "shark": [1.4, 1.65], "owl": [1.5, 1.1], "one_eye": [2.0, 1.0],
	"skeleton": [1.0, 1.25], "mummy": [1.1, 1.7], "ninja": [1.3, 1.85], "astronaut": [0.75, 1.15], "explorer": [2.2, 2.3],
}
## 聞こえる大きさを、いつもの音にそろえる倍率。[地面, 木, 金属, 銃声, 遠くの銃声, まとめ撃ち, 遠くのまとめ撃ち]。
## 音を変えたら tests/export_skin_sounds.gd で測り直す
const LEVELS: Dictionary[String, Array] = {
	"black_cat": [1.02, 1.01, 0.99, 0.92, 0.96, 0.98, 1.00],
	"panda": [0.90, 0.94, 0.91, 0.87, 0.90, 0.95, 0.96],
	"shark": [0.86, 0.88, 0.86, 0.88, 0.93, 0.94, 0.95],
	"owl": [0.98, 0.93, 0.95, 0.86, 0.94, 0.92, 0.96],
	"one_eye": [0.84, 0.84, 0.85, 0.90, 0.92, 0.94, 0.97],
	"skeleton": [0.99, 0.90, 0.96, 0.88, 0.96, 0.96, 0.98],
	"mummy": [0.86, 0.88, 0.86, 0.89, 0.96, 0.94, 0.96],
	"ninja": [0.98, 0.94, 0.96, 0.93, 0.95, 0.99, 1.01],
	"astronaut": [0.82, 0.85, 0.83, 0.92, 0.93, 0.96, 0.96],
	"explorer": [0.92, 0.92, 0.92, 0.87, 0.95, 0.93, 0.96],
}


## いつもの音 s を、cue のスキンの音にする。足音と銃声のほかは変えない。
static func dress(s: SoundSpec, cue: SoundCue) -> void:
	var step: bool = cue.name in STEPS
	if cue.skin == Skins.PLAIN or not (step or cue.name in SHOTS):
		return
	var key: String = Skins.KEYS[cue.skin]
	s.pitch *= PITCHES[key][0 if step else 1]
	s.volume *= ShotgunSound.LEVELS[key][int(cue.far)] if cue.name == SoundCue.Name.SHOTGUN else LEVELS[key][level_index(cue)]
	s.accent = SoundSpec.new()
	s.accent.at = s.at
	s.accent.blocked = s.blocked
	s.accent.bright = s.bright
	s.accent.echo = 0.0
	if cue.far: # 遠くの録音と同じだけ下げる
		s.accent.volume = SoundRecipes.GUN_FAR
	# 同じ音の繰り返しに聞こえないよう、2通りの高さを使い分ける
	var vary: float = 1.07 if cue.take % 2 == 1 else 1.0
	if step:
		_step(s.accent, key, vary)
	else:
		_shot(s.accent, key, vary)
	for layer: SoundSpec.Layer in s.accent.layers:
		layer.gain *= ACCENTS[key][0 if step else 1]


## LEVELS の何番目を使うか。ショットガンの分は ShotgunSound にある。
static func level_index(cue: SoundCue) -> int:
	if cue.name in STEPS:
		return int(cue.floor_kind)
	return 3 + (2 if cue.name == SoundCue.Name.HEAVY_SHOT else 0) + int(cue.far)


static func _step(a: SoundSpec, key: String, v: float) -> void:
	match key:
		"black_cat": # 肉球の軽い当たりと、爪先の小さな「チッ」
			a.tone(SoundSpec.Wave.SINE, 760 * v, 540, 0.04, 0.045)
			a.noise(SoundSpec.Wave.BANDPASS, 5600 * v, 0, 0.012, 0.3, 0.028, 0.001, 4.0)
			a.noise(SoundSpec.Wave.BANDPASS, 6400 * v, 0, 0.01, 0.22, 0.045, 0.001, 4.0)
		"panda": # 重い体が沈む「ドスッ」
			a.clip(SoundClips.Kind.THUD, 0, 0.03, 0.0, 0.0, 1.25 * v)
			a.tone(SoundSpec.Wave.SINE, 115 * v, 62, 0.13, 0.02, 0.0, 0.006)
			a.noise(SoundSpec.Wave.BANDPASS, 1000 * v, 640, 0.1, 0.3, 0.0, 0.01)
		"shark": # ぬれた足の「ペチャッ」と、はねる水
			a.noise(SoundSpec.Wave.BANDPASS, 1900 * v, 650, 0.1, 0.4, 0.004, 0.006, 1.6)
			a.tone(SoundSpec.Wave.SINE, 700 * v, 1180, 0.035, 0.1, 0.05, 0.006)
			a.tone(SoundSpec.Wave.SINE, 900 * v, 1500, 0.028, 0.08, 0.085, 0.005)
		"owl": # かぎ爪の当たりと、羽がふわりと擦れる音
			a.noise(SoundSpec.Wave.BANDPASS, 3300 * v, 0, 0.014, 0.3, 0.0, 0.001, 3.0)
			a.noise(SoundSpec.Wave.BANDPASS, 1100 * v, 2400, 0.16, 0.16, 0.03, 0.07)
		"one_eye": # ゼリーのような体の「ぷにゅ」
			a.tone(SoundSpec.Wave.SINE, 620 * v, 1150, 0.09, 0.06, 0.0, 0.015)
			a.noise(SoundSpec.Wave.BANDPASS, 1200 * v, 2200, 0.09, 0.3, 0.01, 0.03, 2.5)
		"skeleton": # 骨どうしが当たる「カタッ」
			for hit: Array in [[0.0, 1.0, 0.3], [0.038, 1.24, 0.22], [0.07, 0.9, 0.14]]:
				a.tone(SoundSpec.Wave.SINE, 1250 * v * hit[1], 0, 0.035, hit[2] * 0.5, hit[0], 0.001)
				a.tone(SoundSpec.Wave.SINE, 2930 * v * hit[1], 0, 0.02, hit[2] * 0.4, hit[0], 0.001)
				a.noise(SoundSpec.Wave.BANDPASS, 2200 * v * hit[1], 0, 0.012, hit[2], hit[0], 0.001, 2.0)
		"mummy": # 包帯を引きずる「ズサッ」
			a.noise(SoundSpec.Wave.BANDPASS, 1500 * v, 700, 0.24, 0.26, 0.02, 0.06, 0.9)
			a.clip(SoundClips.Kind.CLOTH, 1, 0.16, 0.03, 0.0, 0.85 * v)
		"ninja": # 足袋の「スッ」と、畳んだ布の擦れ
			a.noise(SoundSpec.Wave.BANDPASS, 2600 * v, 4200, 0.07, 0.2, 0.0, 0.02, 1.0)
			a.clip(SoundClips.Kind.CLOTH, 0, 0.14, 0.02, 0.0, 1.35 * v)
		"astronaut": # 金属の靴底の「ガチャン」と、空気の抜ける音
			a.clip(SoundClips.Kind.STEP_METAL, 1, 0.17, 0.0, 0.0, 0.8 * v)
			a.tone(SoundSpec.Wave.TRIANGLE, 330 * v, 0, 0.09, 0.07, 0.0, 0.001)
			a.noise(SoundSpec.Wave.HIGHPASS, 4200 * v, 6000, 0.11, 0.07, 0.07, 0.02)
		"explorer": # 革の長靴の音と、腰の金具の「チャリ」
			a.noise(SoundSpec.Wave.BANDPASS, 820 * v, 480, 0.06, 0.24, 0.0, 0.003, 2.0)
			for ring: Array in [[0.04, 4150, 0.05], [0.065, 5230, 0.04]]:
				a.tone(SoundSpec.Wave.SINE, ring[1] * v, 0, 0.07, ring[2], ring[0], 0.001)
				a.tone(SoundSpec.Wave.SINE, ring[1] * v * 1.37, 0, 0.04, ring[2] * 0.6, ring[0], 0.001)


static func _shot(a: SoundSpec, key: String, v: float) -> void:
	match key:
		"black_cat": # 鋭く軽い破裂と、銃の鈴
			a.noise(SoundSpec.Wave.HIGHPASS, 3800, 5200, 0.05, 0.5, 0.0, 0.001)
			a.tone(SoundSpec.Wave.SINE, 3520 * v, 0, 0.14, 0.1, 0.02, 0.002)
			a.tone(SoundSpec.Wave.SINE, 5310 * v, 0, 0.09, 0.07, 0.02, 0.002)
		"panda": # 竹の筒の「ポンッ」
			a.tone(SoundSpec.Wave.SINE, 560 * v, 390, 0.11, 0.6, 0.0, 0.001)
			a.tone(SoundSpec.Wave.SINE, 1490 * v, 1120, 0.05, 0.26, 0.0, 0.001)
			a.noise(SoundSpec.Wave.BANDPASS, 950 * v, 0, 0.05, 0.5, 0.0, 0.001, 2.0)
		"shark": # 水を含んだ重い破裂と、あぶく
			a.noise(SoundSpec.Wave.BANDPASS, 2400 * v, 420, 0.2, 0.75, 0.0, 0.003, 1.4)
			a.tone(SoundSpec.Wave.SINE, 300 * v, 760, 0.05, 0.3, 0.04, 0.008)
			a.tone(SoundSpec.Wave.SINE, 480 * v, 1150, 0.04, 0.22, 0.095, 0.006)
		"owl": # 木の胴の響きと、2つの筒が「ホッ」と鳴る音
			a.tone(SoundSpec.Wave.SINE, 440 * v, 400, 0.16, 0.34, 0.01, 0.012)
			a.tone(SoundSpec.Wave.SINE, 663 * v, 600, 0.14, 0.24, 0.01, 0.012)
			a.noise(SoundSpec.Wave.BANDPASS, 700, 1900, 0.16, 0.34, 0.02, 0.04)
		"one_eye": # 目玉から出る、うなる「ビュン」
			a.tone(SoundSpec.Wave.SAWTOOTH, 1500 * v, 230, 0.13, 0.22, 0.0, 0.002)
			a.tone(SoundSpec.Wave.SINE, 1535 * v, 240, 0.15, 0.4, 0.0, 0.002)
		"skeleton": # 骨が割れるような、乾いた「カンッ」
			for hit: Array in [[0.0, 1.0, 0.6], [0.03, 1.19, 0.36]]:
				a.tone(SoundSpec.Wave.SINE, 1080 * v * hit[1], 0, 0.05, hit[2] * 0.6, hit[0], 0.001)
				a.tone(SoundSpec.Wave.SINE, 2710 * v * hit[1], 0, 0.035, hit[2] * 0.5, hit[0], 0.001)
				a.noise(SoundSpec.Wave.BANDPASS, 2000 * v * hit[1], 0, 0.02, hit[2], hit[0], 0.001, 1.5)
		"mummy": # くぐもった破裂と、砂ぼこりの「ザザッ」
			a.tone(SoundSpec.Wave.SINE, 210 * v, 95, 0.14, 0.2, 0.0, 0.003)
			a.noise(SoundSpec.Wave.BANDPASS, 2900 * v, 1300, 0.26, 0.4, 0.03, 0.03, 0.7)
		"ninja": # 刃が風を切る「シャキン」
			a.noise(SoundSpec.Wave.BANDPASS, 2600 * v, 7200, 0.08, 0.5, 0.0, 0.012, 1.6)
			a.tone(SoundSpec.Wave.SINE, 4270 * v, 0, 0.18, 0.13, 0.025, 0.002)
			a.tone(SoundSpec.Wave.SINE, 6130 * v, 0, 0.14, 0.09, 0.025, 0.002)
		"astronaut": # 機械の金属の響きと、蒸気のような抜け
			a.tone(SoundSpec.Wave.TRIANGLE, 715 * v, 0, 0.13, 0.28, 0.0, 0.001)
			a.tone(SoundSpec.Wave.SINE, 1873 * v, 0, 0.11, 0.24, 0.0, 0.001)
			a.tone(SoundSpec.Wave.SINE, 3140 * v, 0, 0.08, 0.16, 0.0, 0.001)
			a.noise(SoundSpec.Wave.HIGHPASS, 3000, 5200, 0.16, 0.16, 0.06, 0.02)
		"explorer": # 真ちゅうのラッパ銃の「ボワッ」と、金具
			a.tone(SoundSpec.Wave.TRIANGLE, 285 * v, 225, 0.15, 0.2, 0.0, 0.003)
			a.noise(SoundSpec.Wave.BANDPASS, 800 * v, 500, 0.16, 0.7, 0.0, 0.004, 1.8)
			a.clip(SoundClips.Kind.CLICK, 0, 0.3, 0.09, 0.0, 0.9 * v)

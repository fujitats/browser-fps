class_name SoundRecipes
extends RefCounted
## 効果音の中身。JS 版 js/view/audio.js の recipes と同じ数値(CLONE_KILL は Godot 版だけの音)。いつ鳴らすかは soundscape.gd が決める。

## 鳴る数が上限に達したときに残す順
const FAINT: int = 0
const WORLD: int = 1
const OWN: int = 2

const GUN_NEAR: float = 7.0

## 相手の動きの音が届く距離(m)。しゃがめば忍び足になり、ダッシュは遠くまで聞こえる
const REACH_STEP_CROUCH: float = 5.0
const REACH_STEP_WALK: float = 16.0
const REACH_STEP_SPRINT: float = 28.0
const REACH_CROUCH: float = 5.0
const REACH_JUMP: float = 14.0
const REACH_SLIDE: float = 24.0
const REACH_LAND_SOFT: float = 10.0
const REACH_LAND_HARD: float = 32.0

const SINE: SoundSpec.Wave = SoundSpec.Wave.SINE
const SQUARE: SoundSpec.Wave = SoundSpec.Wave.SQUARE
const SAWTOOTH: SoundSpec.Wave = SoundSpec.Wave.SAWTOOTH
const TRIANGLE: SoundSpec.Wave = SoundSpec.Wave.TRIANGLE
const LOWPASS: SoundSpec.Wave = SoundSpec.Wave.LOWPASS
const HIGHPASS: SoundSpec.Wave = SoundSpec.Wave.HIGHPASS
const BANDPASS: SoundSpec.Wave = SoundSpec.Wave.BANDPASS


## 床の材質と階による響き。thud: 低い響きの高さと強さ、grit: こする音の高さと強さ、ring: 板の鳴り
class Underfoot extends RefCounted:
	var thud: float = 1.0
	var thud_gain: float = 1.0
	var grit: float = 1.0
	var grit_gain: float = 1.0
	var ring: float = 0.0


static func make(cue: SoundCue) -> SoundSpec:
	var s: SoundSpec = SoundSpec.new()
	s.at = cue.at
	var mine: bool = cue.at.is_empty()
	match cue.name:
		SoundCue.Name.SHOT:
			_shot(s, cue.heat, mine)
		SoundCue.Name.HEAVY_SHOT:
			_heavy_shot(s, mine)
		SoundCue.Name.RELOAD:
			_reload(s)
		SoundCue.Name.IMPACT_WALL: # 壁は硬く乾いた音、体は鈍い音、頭は高く響く音
			_place(s, FAINT, 0.8, 0.2, 3.0, 35.0)
			s.noise(BANDPASS, 3400, 1200, 0.05, 0.5, 0.0, 0.001, 1.5)
			s.tone(TRIANGLE, 900, 380, 0.05, 0.14, 0.0, 0.001)
			s.noise(HIGHPASS, 3800, 0, 0.14, 0.05, 0.04, 0.02) # こぼれる破片
		SoundCue.Name.IMPACT_BODY:
			_place(s, WORLD, 0.9, 0.08, 4.0, 40.0)
			s.noise(LOWPASS, 900, 250, 0.09, 0.7)
			s.tone(SINE, 170, 70, 0.1, 0.4)
		SoundCue.Name.IMPACT_HEAD:
			_place(s, WORLD, 0.9, 0.2, 5.0, 40.0)
			s.noise(BANDPASS, 2200, 900, 0.06, 0.5, 0.0, 0.001, 1.2)
			s.tone(TRIANGLE, 1250, 1180, 0.2, 0.2, 0.0, 0.001)
			s.tone(SINE, 220, 80, 0.08, 0.35)
		SoundCue.Name.HIT: # 自分の弾が当たった合図。頭なら2つ重ねた高い音にする
			_place(s, OWN, 1.0, 0.0)
			s.noise(BANDPASS, 5200 if cue.head else 3600, 0, 0.03, 0.35, 0.0, 0.001, 2.0)
			s.tone(TRIANGLE, 1900 if cue.head else 1200, 1850 if cue.head else 950, 0.12 if cue.head else 0.06, 0.3)
			if cue.head:
				s.tone(SINE, 2850, 0, 0.16, 0.16, 0.035)
		SoundCue.Name.KILL:
			_kill(s)
		SoundCue.Name.CLONE_KILL:
			_clone_kill(s)
		SoundCue.Name.HURT: # 受けたダメージが大きいほど重く響く
			_place(s, OWN, 0.55 + minf(1.0, cue.amount / 75.0) * 0.4, 0.05)
			s.noise(LOWPASS, 1300, 260, 0.12, 0.6, 0.0, 0.001)
			s.tone(SINE, 190, 60, 0.22, 0.6)
			s.tone(SAWTOOTH, 330, 210, 0.13, 0.08, 0.015)
		SoundCue.Name.DEATH:
			_place(s, OWN, 0.5, 0.45)
			s.noise(LOWPASS, 1500, 120, 0.5, 0.5)
			s.tone(TRIANGLE, 330, 55, 0.9, 0.35, 0.0, 0.01)
			s.tone(TRIANGLE, 247, 41, 1.1, 0.3, 0.0, 0.01)
			s.tone(SINE, 90, 32, 0.35, 0.6, 0.32) # 倒れ込む音
		SoundCue.Name.RESPAWN:
			_place(s, OWN, 0.4, 0.5)
			s.noise(BANDPASS, 400, 3600, 0.45, 0.14, 0.0, 0.3, 2.0)
			s.tone(TRIANGLE, 392, 0, 0.45, 0.22, 0.05, 0.02)
			s.tone(TRIANGLE, 523, 0, 0.45, 0.22, 0.15, 0.02)
			s.tone(TRIANGLE, 784, 0, 0.45, 0.22, 0.25, 0.02)
		SoundCue.Name.STEP_WALK:
			_step(s, cue, REACH_STEP_WALK, 0.8, 750.0)
		SoundCue.Name.STEP_SPRINT:
			_step(s, cue, REACH_STEP_SPRINT, 1.35, 1050.0)
		SoundCue.Name.STEP_CROUCH:
			_step(s, cue, REACH_STEP_CROUCH, 0.3, 520.0)
		SoundCue.Name.LAND:
			_land(s, cue)
		SoundCue.Name.JUMP:
			var f: Underfoot = _underfoot(s, cue, REACH_JUMP)
			s.volume = 0.7 if mine else 1.1
			s.tone(SINE, 110 * f.thud, 170 * f.thud, 0.08, 0.35 * f.thud_gain) # 踏み切り
			s.noise(BANDPASS, 1100 * f.grit, 700, 0.05, 0.25 * f.grit_gain)
			s.noise(BANDPASS, 500, 1500, 0.13, 0.28, 0.02, 0.02) # 服の擦れ
		SoundCue.Name.SLIDE:
			_slide(s, cue)
		SoundCue.Name.CROUCH:
			_underfoot(s, cue, REACH_CROUCH)
			s.volume = 0.5
			s.echo = 0.0
			s.noise(BANDPASS, 700 if cue.up else 1300, 1300 if cue.up else 600, 0.12, 0.24, 0.0, 0.03)
			s.tone(SINE, 90 if cue.up else 120, 120 if cue.up else 70, 0.07, 0.12, 0.03)
		SoundCue.Name.BLINK:
			_place(s, OWN if mine else WORLD, 0.5 if mine else 0.9, 0.3, 5.0, 35.0)
			s.noise(BANDPASS, 600, 4200, 0.2, 0.5, 0.0, 0.03, 1.4)
			s.tone(SINE, 260, 1250, 0.15, 0.25, 0.0, 0.01)
			s.tone(SINE, 160, 50, 0.2, 0.4)
		SoundCue.Name.SCOPE:
			_place(s, WORLD, 0.4, 0.0)
			s.noise(BANDPASS, 2400 if cue.out else 1200, 1000 if cue.out else 3000, 0.09, 0.25, 0.0, 0.02, 2.0)
			s.noise(BANDPASS, 2000 if cue.out else 3400, 0, 0.025, 0.5, 0.02 if cue.out else 0.08, 0.001, 5.0)
		SoundCue.Name.SCAN: # 使った側は広がっていく探知音、見られた側は低く濁った2回の警告
			_place(s, OWN, 0.28, 0.6)
			s.tone(SINE, 700, 1500, 0.2, 0.3, 0.0, 0.01)
			s.tone(SINE, 1500, 0, 0.6, 0.25, 0.17, 0.005)
			s.tone(SINE, 1507, 0, 0.6, 0.15, 0.17, 0.005)
			s.noise(BANDPASS, 700, 5000, 0.6, 0.12, 0.0, 0.1, 3.0)
		SoundCue.Name.SCANNED:
			_place(s, OWN, 0.32, 0.25)
			for i: int in 2:
				var from: float = 554.0 if i == 1 else 740.0
				s.tone(TRIANGLE, from, 0, 0.16, 0.45, 0.17 * i, 0.004)
				s.tone(SAWTOOTH, from * 1.03, 0, 0.12, 0.1, 0.17 * i, 0.004)
		SoundCue.Name.BLINK_READY: # 待ち時間が終わった合図
			_place(s, WORLD, 0.4, 0.2)
			s.tone(SINE, 880, 1180, 0.12, 0.35, 0.0, 0.01)
		SoundCue.Name.SCAN_READY:
			_place(s, WORLD, 0.28, 0.35)
			s.tone(SINE, 1050, 0, 0.14, 0.3, 0.0, 0.005)
			s.tone(SINE, 1570, 0, 0.24, 0.3, 0.09, 0.005)
	return s


static func _place(s: SoundSpec, priority: int, volume: float, echo: float, near: float = 4.0, reach: float = INF) -> void:
	s.priority = priority
	s.volume = volume
	s.echo = echo
	s.near = near
	s.reach = reach


## 射撃。続けて撃つほど銃声が高く、余韻が長くなる。
static func _shot(s: SoundSpec, heat: float, mine: bool) -> void:
	_place(s, OWN if mine else WORLD, 1.1, 0.22 + heat * 0.12, GUN_NEAR)
	var up: float = 1.0 + heat * 0.18
	s.noise(HIGHPASS, 2600 * up, 0, 0.045, 0.32, 0.0, 0.001)
	s.noise(BANDPASS, 1500 * up, 320, 0.13, 0.55, 0.0, 0.001)
	s.tone(TRIANGLE, 210 * up, 46, 0.12, 0.5, 0.0, 0.001)
	s.noise(LOWPASS, 800, 160, 0.28 + heat * 0.14, 0.16, 0.02, 0.02)
	if mine:
		s.noise(BANDPASS, 4200, 0, 0.025, 0.12, 0.07, 0.002, 4.0) # 手元の機構の音


## スコープの一発。鋭い破裂に、低い衝撃と長い余韻を重ねる。
static func _heavy_shot(s: SoundSpec, mine: bool) -> void:
	_place(s, OWN if mine else WORLD, 0.85 if mine else 1.1, 0.55, GUN_NEAR * 1.6)
	s.noise(HIGHPASS, 1800, 0, 0.07, 0.5, 0.0, 0.001)
	s.tone(SAWTOOTH, 1500, 80, 0.1, 0.22, 0.0, 0.001)
	s.noise(BANDPASS, 900, 140, 0.4, 0.7, 0.0, 0.001)
	s.tone(SINE, 130, 28, 0.6, 0.7)
	s.noise(LOWPASS, 500, 80, 1.0, 0.25, 0.05, 0.05)


static func _reload(s: SoundSpec) -> void:
	_place(s, OWN, 0.6, 0.08)
	_click(s, 0.0, 2600, 0.4) # 弾倉を外す
	s.noise(BANDPASS, 900, 1700, 0.16, 0.08, 0.3, 0.05)
	_click(s, 0.75, 1700, 0.5) # 差し込む
	_click(s, 1.15, 3000, 0.35) # 引いて戻す
	_click(s, 1.25, 2200, 0.45)


static func _click(s: SoundSpec, delay: float, from: float, gain: float) -> void:
	s.noise(BANDPASS, from, 0, 0.04, gain, delay, 0.001, 3.0)
	s.tone(SQUARE, from / 9.0, from / 14.0, 0.03, gain * 0.25, delay)


static func _kill(s: SoundSpec) -> void:
	_place(s, OWN, 0.35, 0.3)
	s.tone(SINE, 150, 50, 0.18, 0.5)
	var delays: Array[float] = [0.04, 0.11, 0.18]
	for i: int in 3:
		var from: float = 330.0 * (i + 2)
		s.tone(TRIANGLE, from, 0, 0.28, 0.26, delays[i], 0.004)
		s.tone(SINE, from * 2.0, 0, 0.14, 0.08, delays[i], 0.004)


## 分身を倒した音。上がっていく KILL の3音と聞き分けられるよう、煙のように下がりながら消える音にする。
static func _clone_kill(s: SoundSpec) -> void:
	_place(s, OWN, 0.4, 0.45)
	s.noise(BANDPASS, 3200, 400, 0.4, 0.4, 0.0, 0.01, 1.2)
	s.tone(SINE, 880, 294, 0.3, 0.32, 0.0, 0.004)
	s.tone(TRIANGLE, 587, 147, 0.42, 0.24, 0.09, 0.01)


## 足元で鳴る音に共通の決まり。上の階の音は低く響き、下の階の音は軽く、反響を増やす。
static func _underfoot(s: SoundSpec, cue: SoundCue, reach: float) -> Underfoot:
	s.blocked = cue.blocked
	s.reach = reach
	s.near = maxf(1.5, minf(4.0, reach / 6.0))
	s.priority = WORLD if cue.at.is_empty() or reach > REACH_STEP_WALK else FAINT
	s.echo = 0.08 + (0.22 if cue.indoor else 0.0) + (0.3 if cue.level < 0 else 0.0)
	var f: Underfoot = Underfoot.new()
	match cue.floor_kind:
		Footing.Kind.BLOCK:
			f.thud = 1.35
			f.thud_gain = 0.9
			f.grit = 1.5
			f.grit_gain = 0.8
		Footing.Kind.DECK:
			f.thud = 0.85
			f.thud_gain = 1.3
			f.grit = 0.75
			f.grit_gain = 0.7
			f.ring = 0.16
	if cue.level > 0:
		f.thud *= 0.75
		f.thud_gain *= 1.8
		f.grit *= 0.6
		f.grit_gain *= 0.7
	elif cue.level < 0:
		f.thud_gain *= 0.45
	return f


## 足音。weight は踏む強さ。左右の足で、交互に少し高さを変える。
static func _step(s: SoundSpec, cue: SoundCue, reach: float, weight: float, bright: float) -> void:
	var f: Underfoot = _underfoot(s, cue, reach)
	var foot: float = 0.95 if cue.left else 1.05
	s.volume = 0.9 if cue.at.is_empty() else 1.7
	s.tone(SINE, 120 * f.thud * foot, 55 * f.thud, 0.07, 0.22 * weight * f.thud_gain)
	s.noise(BANDPASS, bright * f.grit * foot, bright * f.grit * 0.5, 0.06, 0.24 * weight * f.grit_gain, 0.0, 0.004)
	s.noise(HIGHPASS, 3200, 0, 0.035, 0.03 * weight * f.grit_gain, 0.025, 0.008) # つま先が離れる音
	if f.ring > 0.0:
		s.tone(TRIANGLE, 235 * foot, 205, 0.13, f.ring * weight)


## 着地。強いほど重く、遠くまで聞こえる。
static func _land(s: SoundSpec, cue: SoundCue) -> void:
	var strength: float = cue.strength
	var f: Underfoot = _underfoot(s, cue, REACH_LAND_SOFT + (REACH_LAND_HARD - REACH_LAND_SOFT) * strength)
	s.volume = (0.75 if cue.at.is_empty() else 1.1) * (0.4 + strength * 0.9)
	s.tone(SINE, 130 * f.thud, 40 * f.thud, 0.12 + strength * 0.1, 0.6 * f.thud_gain)
	s.noise(LOWPASS, 1400 * f.grit, 250, 0.11, 0.45 * f.grit_gain)
	s.noise(BANDPASS, 900 * f.grit, 0, 0.05, 0.18, 0.045) # もう片方の足
	if f.ring > 0.0:
		s.tone(TRIANGLE, 190, 150, 0.22, f.ring)
	if strength > 0.5: # 高い所から落ちた衝撃
		s.tone(SINE, 85, 38, 0.3, 0.45, 0.0, 0.005)


## スライディング。途中から聞こえたときは、残りの時間だけを鳴らす。
static func _slide(s: SoundSpec, cue: SoundCue) -> void:
	var f: Underfoot = _underfoot(s, cue, REACH_SLIDE)
	var left: float = maxf(0.1, 1.0 - cue.elapsed / 1.1)
	s.volume = 0.7 if cue.at.is_empty() else 1.2
	s.noise(BANDPASS, 420 + (1700 * f.grit - 420) * left, 420, 1.1 * left, 0.42 * left, 0.0, 0.03, 0.7)
	s.noise(HIGHPASS, 3500, 2200, 0.6 * left, 0.07 * f.grit_gain * left, 0.0, 0.03)
	if cue.elapsed < 0.1: # 滑り出し
		s.tone(SINE, 100 * f.thud, 48, 0.14, 0.4 * f.thud_gain)

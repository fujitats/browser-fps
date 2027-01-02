class_name SoundRecipes
extends RefCounted
## 効果音の中身。録音(SoundClips)を主に使い、低い響きや、機械の合図の音だけを波とノイズで足す。いつ鳴らすかは soundscape.gd が決める。

## 鳴る数が上限に達したときに残す順
const FAINT: int = 0
const WORLD: int = 1
const OWN: int = 2

const GUN_NEAR: float = 7.0
## 銃声は大きく鋭いので、遠くや壁の向こうでも、ほかの音より高い所が残る
const GUN_BRIGHT: float = 1.6
## 屋外と、屋根の下の銃声の響き。屋外の響きは録音にも入っている
const GUN_ECHO: float = 0.1
const GUN_ECHO_INDOOR: float = 0.5
## 遠くで録った銃声は、同じ波の高さでも厚く大きく聞こえるので、近くの録音とそろうように下げる
const GUN_FAR: float = 0.55
## 全弾の一発に重ねる、低い衝撃とこだまの強さ
const HEAVY_BOOM: float = 0.78
const HEAVY_BOOM_FAR: float = 0.44
## 重ねた分だけ、壁の向こうと遠くの一発を下げ、聞き取れる遠さが延びないようにする。低い音は壁を抜けて残るので、壁の向こうは多めに下げる
const HEAVY_HELD_BLOCKED: float = 0.85
const HEAVY_HELD_FAR: float = 0.93

## 相手の動きの音が届く距離(m)。しゃがめば忍び足になり、走ると遠くまで聞こえる
const REACH_STEP_CROUCH: float = 5.0
const REACH_STEP_WALK: float = 16.0
const REACH_STEP_SPRINT: float = 28.0
const REACH_CROUCH: float = 5.0
const REACH_JUMP: float = 14.0
const REACH_SLIDE: float = 24.0
const REACH_LAND_SOFT: float = 10.0
const REACH_LAND_HARD: float = 32.0
const REACH_APPEAR: float = 20.0
const REACH_ABSORB: float = 16.0

## 続けて倒した音が、いちばん上の段階までに上がる高さ(半音の数)
const KILL_RISE: float = 4.0
## 懸賞金のかかった1位を倒した音の大きさ。いちばん上の段階の音は 0.46
const BOUNTY_VOLUME: float = 0.52
## 足元で鳴る音の大きさ。自分の音は移動中ずっと鳴るので、かすかに分かるだけにする。相手の音は、近くで方向が分かるように残す
const STEP_OWN: float = 0.07
const STEP_OTHER: float = 0.7
const LAND_OWN: float = 0.085
const LAND_OTHER: float = 0.5
const JUMP_OWN: float = 0.08
const JUMP_OTHER: float = 0.55
const SLIDE_OWN: float = 0.08
const SLIDE_OTHER: float = 0.65
const CROUCH_OWN: float = 0.16
const CROUCH_OTHER: float = 0.4
## 床の録音ごとの、耳に聞こえる大きさの違いをそろえる倍率。木は低い音が多くて小さく、金属は高く響いて大きく聞こえる
const FLOOR_LEVEL: Dictionary[SoundClips.Kind, float] = {SoundClips.Kind.STEP_STONE: 1.0, SoundClips.Kind.STEP_WOOD: 1.55, SoundClips.Kind.STEP_METAL: 0.75}
## 金属の足音は、録音どうしでも大きさが違うので、1つずつそろえる
const METAL_TAKES: Array[float] = [1.4, 0.9, 1.17, 0.82, 1.02]

const SINE: SoundSpec.Wave = SoundSpec.Wave.SINE
const SAWTOOTH: SoundSpec.Wave = SoundSpec.Wave.SAWTOOTH
const TRIANGLE: SoundSpec.Wave = SoundSpec.Wave.TRIANGLE
const LOWPASS: SoundSpec.Wave = SoundSpec.Wave.LOWPASS
const BANDPASS: SoundSpec.Wave = SoundSpec.Wave.BANDPASS


static func make(cue: SoundCue) -> SoundSpec:
	var s: SoundSpec = SoundSpec.new()
	s.at = cue.at
	s.blocked = cue.blocked
	var mine: bool = cue.at.is_empty()
	match cue.name:
		SoundCue.Name.SHOT:
			_gun(s, cue, 0.75, GUN_NEAR)
			s.clip(SoundClips.Kind.SHOT_FAR if cue.far else SoundClips.Kind.SHOT, cue.take, GUN_FAR if cue.far else 1.0)
			if mine:
				s.clip(SoundClips.Kind.BOLT, 0, 0.14, 0.045) # 手元の機構の音
		SoundCue.Name.HEAVY_SHOT:
			_gun(s, cue, 1.05, GUN_NEAR * 1.6)
			s.clip(SoundClips.Kind.HEAVY_FAR if cue.far else SoundClips.Kind.HEAVY, cue.take, GUN_FAR if cue.far else 1.0)
			s.clip(SoundClips.Kind.BOOM, cue.take, HEAVY_BOOM_FAR if cue.far else HEAVY_BOOM)
			s.volume *= heavy_held(cue.far, cue.blocked)
		SoundCue.Name.SHOTGUN:
			_gun(s, cue, 1.0, GUN_NEAR * 1.3)
			ShotgunSound.add_to(s, cue)
		SoundCue.Name.RELOAD: # 弾倉を外し、差し込み、引いて戻すまでの1続きの録音
			_place(s, OWN, 0.35, 0.06)
			s.clip(SoundClips.Kind.RELOAD, 0, 0.8)
		SoundCue.Name.IMPACT_WALL: # 壁は硬く乾いた音と破片、体は鈍い音、頭は砕ける音
			_place(s, FAINT, 0.45, 0.2, 3.0, 35.0)
			s.clip(SoundClips.Kind.WALL, cue.take, 0.8)
		SoundCue.Name.IMPACT_BODY:
			_place(s, WORLD, 0.6, 0.08, 4.0, 40.0)
			s.clip(SoundClips.Kind.FLESH, cue.take, 0.8)
		SoundCue.Name.IMPACT_HEAD:
			_place(s, WORLD, 0.65, 0.15, 5.0, 40.0)
			s.clip(SoundClips.Kind.HEAD, cue.take, 0.8)
		SoundCue.Name.HIT: # 自分の弾が当たった合図。頭なら、砕ける音に短く高い響きを重ねる
			_place(s, OWN, 0.65, 0.0)
			s.clip(SoundClips.Kind.HEAD if cue.head else SoundClips.Kind.FLESH, cue.take, 0.45)
			s.noise(BANDPASS, 5200 if cue.head else 3600, 0, 0.025, 0.35, 0.0, 0.001, 2.0)
			if cue.head:
				s.tone(SINE, 2850, 0, 0.14, 0.14, 0.01, 0.001)
		SoundCue.Name.KILL:
			if cue.bounty:
				_bounty_kill(s, cue)
			else:
				_kill(s, cue)
		SoundCue.Name.CLONE_KILL:
			_clone_kill(s, cue)
		SoundCue.Name.ABSORB: # かじり、噛みちぎり、ぐちゃぐちゃと噛んで飲み込む。近くの人には、どこで食べているかが分かる
			_place(s, OWN if mine else WORLD, 0.26 if mine else 0.28, 0.05, 3.0, REACH_ABSORB)
			s.gives_way = true # 食べている間も、近づく足音に気づけるように
			s.clip(SoundClips.Kind.EAT, cue.take, 0.85)
		SoundCue.Name.HURT: # 受けたダメージが大きいほど重く響く
			_place(s, OWN, 0.55 + minf(1.0, cue.amount / 75.0) * 0.4, 0.05)
			s.clip(SoundClips.Kind.FLESH, cue.take, 0.75)
			s.tone(SINE, 120, 48, 0.2, 0.5)
		SoundCue.Name.DEATH: # 撃たれ、膝をつき、倒れ込む
			_place(s, OWN, 0.6, 0.2)
			s.clip(SoundClips.Kind.FLESH, cue.take, 0.6)
			s.clip(SoundClips.Kind.CLOTH, 1, 0.3, 0.12)
			s.clip(SoundClips.Kind.THUD, 0, 0.5, 0.36)
			s.clip(SoundClips.Kind.THUD, 1, 0.8, 0.6)
			s.tone(SINE, 80, 32, 0.35, 0.5, 0.6)
		SoundCue.Name.RESPAWN: # 装備を整え、銃を構える
			_place(s, OWN, 0.5, 0.15)
			s.noise(BANDPASS, 300, 1500, 0.4, 0.14, 0.0, 0.25)
			s.clip(SoundClips.Kind.CLOTH, 0, 0.35, 0.15)
			s.clip(SoundClips.Kind.CLICK, 0, 0.4, 0.45)
			s.clip(SoundClips.Kind.BOLT, 0, 0.5, 0.6)
		SoundCue.Name.APPEAR: # 相手や分身が現れたときの、空気の動きと衣擦れ。どちらかは聞き分けられない
			_place(s, FAINT, 0.9, 0.2, 3.0, REACH_APPEAR)
			s.noise(BANDPASS, 250, 1600, 0.35, 0.4, 0.0, 0.2)
			s.clip(SoundClips.Kind.CLOTH, cue.take, 0.35, 0.2)
			s.tone(SINE, 110, 55, 0.2, 0.3, 0.2, 0.01)
		SoundCue.Name.ROUND_END:
			_place(s, OWN, 0.45, 0.3)
			s.clip(SoundClips.Kind.GONG, 0, 0.8)
			s.clip(SoundClips.Kind.GONG, 0, 0.8, 0.4)
		SoundCue.Name.ROUND_START:
			_place(s, OWN, 0.45, 0.3)
			s.clip(SoundClips.Kind.GONG, 0, 0.8)
		SoundCue.Name.STEP_WALK:
			_step(s, cue, REACH_STEP_WALK, 0.8)
		SoundCue.Name.STEP_SPRINT:
			_step(s, cue, REACH_STEP_SPRINT, 1.3)
		SoundCue.Name.STEP_CROUCH:
			_step(s, cue, REACH_STEP_CROUCH, 0.3)
			s.bright *= 0.6
		SoundCue.Name.LAND:
			_land(s, cue)
		SoundCue.Name.JUMP:
			_underfoot(s, cue, REACH_JUMP)
			s.volume *= JUMP_OWN if mine else JUMP_OTHER
			s.variety = 2
			_foot(s, cue, cue.take, 0.35) # 踏み切り
			s.clip(SoundClips.Kind.CLOTH, cue.take, 0.22, 0.03)
		SoundCue.Name.SLIDE:
			_slide(s, cue)
		SoundCue.Name.CROUCH:
			_underfoot(s, cue, REACH_CROUCH)
			s.volume *= CROUCH_OWN if mine else CROUCH_OTHER
			s.echo = 0.0
			s.clip(SoundClips.Kind.CLOTH, cue.take, 0.4)
			s.tone(SINE, 90 if cue.up else 120, 120 if cue.up else 70, 0.07, 0.12, 0.03)
		SoundCue.Name.BLINK: # 体が空気を切る音
			_place(s, OWN if mine else WORLD, 0.6 if mine else 1.0, 0.2, 5.0, 35.0)
			s.noise(BANDPASS, 400, 2600, 0.22, 0.6, 0.0, 0.04, 0.7)
			s.noise(LOWPASS, 500, 150, 0.3, 0.5, 0.03, 0.03)
			s.clip(SoundClips.Kind.CLOTH, 0, 0.25)
			s.tone(SINE, 130, 45, 0.2, 0.3)
		SoundCue.Name.SCOPE: # 銃を構え、覗くか、下ろす
			_place(s, WORLD, 0.25, 0.0)
			s.clip(SoundClips.Kind.CLOTH, 2, 0.5)
			s.clip(SoundClips.Kind.CLICK, 0, 0.35, 0.02 if cue.out else 0.08)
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
		SoundCue.Name.GRAPPLE, SoundCue.Name.GRAPPLE_OFF, SoundCue.Name.SHIELD, SoundCue.Name.BOOST, SoundCue.Name.SWAP:
			SkillSounds.add_to(s, cue)
		SoundCue.Name.BLINK_READY: # 待ち時間が終わった合図
			_place(s, WORLD, 0.4, 0.2)
			s.tone(SINE, 880, 1180, 0.12, 0.35, 0.0, 0.01)
		SoundCue.Name.SCAN_READY:
			_place(s, WORLD, 0.28, 0.35)
			s.tone(SINE, 1050, 0, 0.14, 0.3, 0.0, 0.005)
			s.tone(SINE, 1570, 0, 0.24, 0.3, 0.09, 0.005)
	SkinSounds.dress(s, cue)
	return s


static func _place(s: SoundSpec, priority: int, volume: float, echo: float, near: float = 4.0, reach: float = INF) -> void:
	s.priority = priority
	s.volume = volume
	s.echo = echo
	s.near = near
	s.reach = reach


## 全弾の一発の、遠くと壁の向こうでの大きさの倍率。
static func heavy_held(far: bool, blocked: bool) -> float:
	return (HEAVY_HELD_FAR if far else 1.0) * (HEAVY_HELD_BLOCKED if blocked else 1.0)


## 銃声に共通の決まり。
static func _gun(s: SoundSpec, cue: SoundCue, volume: float, near: float) -> void:
	_place(s, OWN if cue.at.is_empty() else WORLD, volume, GUN_ECHO_INDOOR if cue.indoor else GUN_ECHO, near)
	s.bright = GUN_BRIGHT


## 続けて倒した段階を、初めの 0 から頭打ちの 1 までにしたもの。
static func _streak(cue: SoundCue) -> float:
	return float(clampi(cue.stage, 1, KillStreak.STAGES) - 1) / (KillStreak.STAGES - 1)


## 本人を倒した音。金属バットの打球の響きと、スイカが爆ぜる湿った音を重ねる。続けて倒した段階が上がるほど、高く、厚く、大きくする。
static func _kill(s: SoundSpec, cue: SoundCue) -> void:
	var more: float = _streak(cue)
	_place(s, OWN, lerpf(0.3, 0.46, more), lerpf(0.14, 0.24, more))
	s.pitch = pow(2.0, KILL_RISE * more / 12.0)
	s.variety = 3
	s.clip(SoundClips.Kind.BAT, cue.take, 0.8)
	s.clip(SoundClips.Kind.SPLAT, cue.take, 0.85, 0.02)
	s.tone(SINE, 110, 42, 0.22 + 0.16 * more, 0.3 + 0.3 * more, 0.01)
	if cue.stage >= 2: # もう一度、別の爆ぜ方を続ける
		s.clip(SoundClips.Kind.SPLAT, cue.take + 1, 0.25 + 0.4 * more, 0.1)
	if cue.stage >= 3: # 打球の響きを追いかけさせる
		s.clip(SoundClips.Kind.BAT, cue.take + 1, 0.15 + 0.3 * more, 0.07)
	if cue.stage >= 4:
		s.clip(SoundClips.Kind.SPLAT, cue.take + 2, 0.45 * more, 0.2)
	if cue.stage >= 5: # 頭打ちの段階だけ、高い響きが上へ抜ける
		s.tone(TRIANGLE, 1065, 0, 0.5, 0.12, 0.09, 0.004)
		s.tone(TRIANGLE, 1597, 0, 0.6, 0.12, 0.16, 0.004)


## 懸賞金のかかった1位を倒した音。続けて倒した段階によらず、いちばん上の段階の音に、腹に響く衝撃と、もう一度の打球と、上へ駆け上がる3つの高い響きを重ねる。
static func _bounty_kill(s: SoundSpec, cue: SoundCue) -> void:
	var top: SoundCue = SoundCue.new(SoundCue.Name.KILL)
	top.stage = KillStreak.STAGES
	top.take = cue.take
	_kill(s, top)
	s.volume = BOUNTY_VOLUME
	s.echo = 0.34
	s.clip(SoundClips.Kind.BOOM, cue.take, 0.7)
	s.clip(SoundClips.Kind.BAT, cue.take + 2, 0.5, 0.22)
	for i: int in 3:
		s.tone(TRIANGLE, [1065.0, 1342.0, 1597.0][i], 0, 0.45 + 0.15 * i, 0.16, 0.26 + 0.09 * i, 0.004)


## 分身を倒した音。金属の響きは入れず、小さく爆ぜて、煙のように下がりながら消える。続けて倒した段階が上がるほど、高く、厚く、大きくするが、同じ段階の本人よりは小さい。
static func _clone_kill(s: SoundSpec, cue: SoundCue) -> void:
	var more: float = _streak(cue)
	_place(s, OWN, lerpf(0.22, 0.34, more), 0.25)
	s.pitch = pow(2.0, KILL_RISE * more / 12.0)
	s.variety = 3
	s.clip(SoundClips.Kind.SPLAT, cue.take, 0.45 + 0.25 * more)
	if cue.stage >= 2: # 本人と同じように、もう一度、別の爆ぜ方を続ける
		s.clip(SoundClips.Kind.SPLAT, cue.take + 1, 0.15 + 0.3 * more, 0.1)
	if cue.stage >= 4:
		s.clip(SoundClips.Kind.SPLAT, cue.take + 2, 0.35 * more, 0.2)
	s.noise(BANDPASS, 3200, 400, 0.35, 0.3, 0.0, 0.01, 1.2)
	s.tone(SINE, 880, 294, 0.3, 0.2, 0.0, 0.004)


## 床の材質ごとの足音の録音。地面はコンクリート、箱や階段は木、橋や上の階は金属の板。
static func _floor(cue: SoundCue) -> SoundClips.Kind:
	match cue.floor_kind:
		Footing.Kind.BLOCK:
			return SoundClips.Kind.STEP_WOOD
		Footing.Kind.DECK:
			return SoundClips.Kind.STEP_METAL
	return SoundClips.Kind.STEP_STONE


## 床を踏む音の層。どの床でも、同じ gain なら同じくらいの大きさに聞こえる。
static func _foot(s: SoundSpec, cue: SoundCue, take: int, gain: float, delay: float = 0.0) -> void:
	s.clip(_floor(cue), take, gain * FLOOR_LEVEL[_floor(cue)], delay)


## 足元で鳴る音に共通の決まり。上の階の音は床を通って低く響き、下の階の音は小さく、反響が増える。
static func _underfoot(s: SoundSpec, cue: SoundCue, reach: float) -> void:
	s.reach = reach
	s.near = maxf(1.5, minf(4.0, reach / 6.0))
	s.priority = WORLD if cue.at.is_empty() or reach > REACH_STEP_WALK else FAINT
	s.echo = 0.08 + (0.22 if cue.indoor else 0.0) + (0.3 if cue.level < 0 else 0.0)
	if cue.level > 0:
		s.bright = 0.5
		s.volume = 1.3
	elif cue.level < 0:
		s.volume = 0.8


## 足音。weight は踏む強さ。左右の足で、交互に少し強さを変える。
static func _step(s: SoundSpec, cue: SoundCue, reach: float, weight: float) -> void:
	_underfoot(s, cue, reach)
	s.footstep = not cue.at.is_empty()
	s.volume *= (STEP_OWN if cue.at.is_empty() else STEP_OTHER) * weight * (0.93 if cue.left else 1.0)
	if _floor(cue) == SoundClips.Kind.STEP_METAL:
		s.volume *= METAL_TAKES[cue.take % METAL_TAKES.size()]
	_foot(s, cue, cue.take, 0.4)


## 着地。強いほど重く、遠くまで聞こえる。
static func _land(s: SoundSpec, cue: SoundCue) -> void:
	_underfoot(s, cue, REACH_LAND_SOFT + (REACH_LAND_HARD - REACH_LAND_SOFT) * cue.strength)
	s.volume *= (LAND_OWN if cue.at.is_empty() else LAND_OTHER) * (0.4 + cue.strength * 0.9)
	s.variety = 2
	_foot(s, cue, cue.take, 0.7)
	_foot(s, cue, cue.take + 1, 0.45, 0.045) # もう片方の足
	s.clip(SoundClips.Kind.THUD, 0, 0.5)
	if cue.strength > 0.5: # 高い所から落ちた衝撃
		s.tone(SINE, 85, 38, 0.3, 0.45, 0.0, 0.005)


## スライディング。途中から聞こえたときは、残りの時間だけを鳴らす。
static func _slide(s: SoundSpec, cue: SoundCue) -> void:
	_underfoot(s, cue, REACH_SLIDE)
	s.volume *= SLIDE_OWN if cue.at.is_empty() else SLIDE_OTHER
	s.variety = 1
	s.clip(SoundClips.Kind.SLIDE, 0, 0.9, 0.0, minf(cue.elapsed, 1.0))
	if cue.elapsed < 0.1: # 滑り出し
		_foot(s, cue, cue.take, 0.4)

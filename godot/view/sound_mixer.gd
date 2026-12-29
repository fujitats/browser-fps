class_name SoundMixer
extends Node
## 音の鳴らし方。位置と距離、同時に鳴る数の上限、音割れの防止、音量を受け持つ。何の音かは知らない。
## 決まりは JS 版 js/view/mixer.js と同じ。

const BUS: StringName = &"Effects"
## 上限のうち、消えかけの音のために空けておく数
const FADE_ROOM: int = 4
const STEAL_FADE: float = 0.03
const BUS_GAIN: float = 2.5
## 音割れを防ぐ圧縮。この大きさ(dB)から上を、KNEE の幅をかけて 1/RATIO まで緩やかに抑える
const LIMIT_FROM: float = -12.0
const LIMIT_KNEE: float = 30.0
const LIMIT_RATIO: float = 8.0
const LIMIT_RELEASE: float = 0.12

## 1コマに進める残響作りの量(サンプル数)
const ECHO_WORK: int = 3000
## 壁や床の向こうの音の残響は、この高さより上を落とす
const BLOCKED_ECHO_CUTOFF: float = 700.0

static var _knee: float = _find_knee()

var max_voices: int = 24
var voices: Array[Voice] = []
var ear: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])
var effects_gain: float = 1.0
var _listener: AudioListener3D = AudioListener3D.new()
## 作った音。中身が同じなら使い回す
var _rendered: Dictionary[String, PackedFloat32Array] = {}
var _takes: Dictionary[String, SoundSynth.Take] = {}
var _echoes: Dictionary[String, SoundEcho] = {}
var _echo_queue: Array[SoundEcho] = []
## 音が鳴り終わった後の残響
var _tails: Array[Tail] = []
var _squeeze: float = 1.0


class Tail extends RefCounted:
	var player: Node
	var left: float


## 鳴っている1つの音。続く音は move と stop で動かす。
class Voice extends RefCounted:
	var spec: SoundSpec
	var take: SoundSynth.Take
	var echo: SoundEcho
	var stopping: bool = false
	var done: bool = false
	var gain: float = 1.0
	var _mixer: SoundMixer
	var _dry: Node = null
	var _wet: Node = null
	var _volume: float
	var _pitch: float
	var _age: float = 0.0
	var _fade: float = 0.0
	var _fade_left: float = 0.0

	func _init(mixer: SoundMixer, p_spec: SoundSpec) -> void:
		_mixer = mixer
		spec = p_spec
		_pitch = randf_range(0.95, 1.05) # 同じ音が続いても単調にならないよう、毎回少し変える
		_volume = spec.volume * randf_range(0.88, 1.12)
		take = mixer.take(spec)
		_dry = _player(take.dry)
		echo = mixer.echo(spec)
		if echo != null and echo.stream != null: # 残響がまだできていなければ、なしで鳴らす
			_wet = _player(echo.stream)
		_update_gain()

	func _player(stream: AudioStreamWAV) -> Node:
		if spec.at.is_empty():
			var flat: AudioStreamPlayer = AudioStreamPlayer.new()
			flat.stream = stream
			flat.bus = BUS
			flat.pitch_scale = _pitch
			_mixer.add_child(flat)
			return flat
		var placed: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		placed.stream = stream
		placed.bus = BUS
		placed.pitch_scale = _pitch
		placed.position = Vector3(spec.at[0], spec.at[1], spec.at[2])
		# 左右の振り分けだけを任せ、距離による変化は自分で決める
		placed.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		placed.attenuation_filter_cutoff_hz = 20500.0
		placed.max_db = 6.0
		placed.area_mask = 0
		placed.panning_strength = 2.0 # プロジェクトの初期値の半分を打ち消し、真横の音は片側だけから鳴らす
		_mixer.add_child(placed)
		return placed

	func start() -> void:
		_dry.call(&"play")
		if _wet != null:
			_wet.call(&"play")

	func move(at: PackedFloat64Array) -> void:
		if spec.at.is_empty() or done:
			return
		spec.at = at
		for player: Node in [_dry, _wet]:
			if player != null:
				(player as Node3D).position = Vector3(at[0], at[1], at[2])
		_update_gain()

	func _update_gain() -> void:
		gain = _volume
		if not spec.at.is_empty():
			var far: float = _mixer.distance(spec.at)
			gain *= SoundMixer.reach_gain(far, spec) * SoundMixer.distance_gain(far, spec.near)
		_apply(gain)

	func _apply(level: float) -> void:
		_dry.set(&"volume_db", linear_to_db(maxf(1e-5, level * take.dry_scale)))
		if _wet != null:
			_wet.set(&"volume_db", linear_to_db(maxf(1e-5, level * echo.scale * spec.echo)))

	func level() -> float:
		return take.level(_age * _pitch) * gain

	## 途中で消す。ぶつっと切れないよう、短く絞ってから片付ける。
	func stop(fade: float = 0.08) -> void:
		if done or stopping:
			return
		stopping = true
		_fade = fade / 4.0
		_fade_left = fade + 0.02

	func update(dt: float) -> void:
		_age += dt
		if stopping:
			gain *= exp(-dt / _fade)
			_apply(gain)
			_fade_left -= dt
			if _fade_left <= 0.0:
				release()
		elif _age * _pitch > take.seconds + 0.05: # 鳴り始めは1更新ほど遅れる
			release()

	func release() -> void:
		if done:
			return
		done = true
		_mixer.voices.erase(self)
		_dry.queue_free()
		if _wet != null:
			_mixer._keep_tail(_wet, 0.0 if stopping else (echo.seconds - take.seconds) / _pitch + 0.05)


func _init() -> void:
	add_child(_listener)


func _ready() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, BUS)
	_listener.make_current()


## 音量は 0〜1。耳に合うよう2乗して使う。
func set_volume(master: float, effects: float) -> void:
	_set_bus(0, master ** 2)
	effects_gain = effects ** 2
	_update_bus()


## 聞く人の位置と向き。上下の向きは左右の聞こえ方を乱すので使わない。
func listen(p_ear: PackedFloat64Array, yaw: float) -> void:
	ear = p_ear
	_listener.position = Vector3(ear[0], ear[1], ear[2])
	_listener.rotation.y = yaw


func distance(at: PackedFloat64Array) -> float:
	return sqrt((at[0] - ear[0]) ** 2 + (at[1] - ear[1]) ** 2 + (at[2] - ear[2]) ** 2)


## 遠さによる小ささ。near までは満額。
static func distance_gain(far: float, near: float) -> float:
	return near / (near + 1.2 * (maxf(far, near) - near))


## 届く距離の外側3割で0まで絞り、境目で急に聞こえたり消えたりしないようにする。
static func reach_gain(far: float, spec: SoundSpec) -> float:
	return (0.75 if spec.blocked else 1.0) * clampf((1.0 - far / spec.reach) / 0.3, 0.0, 1.0)


## 遠い音ほど、こもって聞こえる。壁や床の向こうの音は、さらにこもる。
static func air_cutoff(far: float, blocked: bool) -> float:
	return (1400.0 if blocked else 18000.0) / (1.0 + far / 10.0)


## 鳴らす。遠すぎるときと、もっと大事な音で埋まっているときは null。
func play(spec: SoundSpec) -> Voice:
	if not spec.at.is_empty() and distance(spec.at) >= spec.reach:
		return null
	var active: Array[Voice] = voices.filter(func(v: Voice) -> bool: return not v.stopping) # 足した順に並ぶ
	if active.size() >= maxi(1, max_voices - FADE_ROOM):
		var weakest: Voice = active[0]
		for v: Voice in active:
			if v.spec.priority < weakest.spec.priority: # 同じなら古いもの
				weakest = v
		if weakest.spec.priority > spec.priority:
			return null
		weakest.stop(STEAL_FADE)
	if voices.size() >= max_voices: # 消えかけの音で埋まっていれば、いちばん古いものは待たずに片付ける
		for v: Voice in voices:
			if v.stopping:
				v.release()
				break
	var voice: Voice = Voice.new(self, spec)
	voices.append(voice)
	_limit(0.0) # 鳴り始めから割れないよう、先に抑えておく
	voice.start()
	return voice


## 波形。こもり具合は半オクターブ刻みにまとめて使い回す。
func take(spec: SoundSpec) -> SoundSynth.Take:
	var cutoff: float = 0.0
	if not spec.at.is_empty():
		cutoff = pow(2.0, roundf(log(air_cutoff(distance(spec.at), spec.blocked)) / log(2.0) * 2.0) / 2.0)
		if cutoff > 16000.0:
			cutoff = 0.0
	var contents: String = spec.contents()
	var key: String = "%d %s" % [roundi(cutoff), contents]
	if not _takes.has(key):
		_takes[key] = SoundSynth.bake(_render(contents, spec), cutoff)
	return _takes[key]


## 残響。初めての音なら作り始める。残響のない音なら null。
func echo(spec: SoundSpec) -> SoundEcho:
	if spec.echo <= 0.0:
		return null
	var contents: String = spec.contents()
	var key: String = "%s %s" % [spec.blocked, contents]
	if not _echoes.has(key):
		var samples: PackedFloat32Array = _render(contents, spec)
		_echoes[key] = SoundEcho.new(SoundSynth.muffled(samples, BLOCKED_ECHO_CUTOFF) if spec.blocked else samples)
		_echo_queue.append(_echoes[key])
	return _echoes[key]


## 前もって作っておく音が、残響まで全部できたか。
func is_idle() -> bool:
	return _echo_queue.is_empty()


func _render(contents: String, spec: SoundSpec) -> PackedFloat32Array:
	if not _rendered.has(contents):
		_rendered[contents] = SoundSynth.render(spec.layers)
	return _rendered[contents]


func _keep_tail(player: Node, left: float) -> void:
	if left <= 0.0:
		player.queue_free()
		return
	var tail: Tail = Tail.new()
	tail.player = player
	tail.left = left
	_tails.append(tail)


func _process(delta: float) -> void:
	for v: Voice in voices.duplicate():
		v.update(delta)
	for tail: Tail in _tails.duplicate():
		tail.left -= delta
		if tail.left <= 0.0:
			tail.player.queue_free()
			_tails.erase(tail)
	_limit(delta)
	if not _echo_queue.is_empty() and _echo_queue[0].work(ECHO_WORK):
		_echo_queue.pop_front()


## いま鳴っている音の合計から、全体をどれだけ抑えるかを決める。大きくなったらすぐ抑え、静かになったらゆっくり戻す。
func _limit(dt: float) -> void:
	var power: float = 0.0
	for v: Voice in voices:
		power += v.level() ** 2
	var loud: float = sqrt(power) * BUS_GAIN
	var target: float = _curve(loud) / loud if loud > 1e-4 else 1.0
	_squeeze = target if target < _squeeze else target + (_squeeze - target) * exp(-dt / LIMIT_RELEASE)
	_update_bus()


func _update_bus() -> void:
	_set_bus(AudioServer.get_bus_index(BUS), effects_gain * BUS_GAIN * _squeeze * pow(1.0 / _curve(1.0), 0.6))


static func _set_bus(bus: int, gain: float) -> void:
	AudioServer.set_bus_mute(bus, gain <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(1e-5, gain)))


## 圧縮した後の大きさ。Web Audio の DynamicsCompressor と同じ形で、抑えた分を持ち上げる量もこれで決まる。
static func _curve(loud: float) -> float:
	return _bend(loud, _knee)


static func _bend(loud: float, k: float) -> float:
	var from: float = db_to_linear(LIMIT_FROM)
	if loud <= from:
		return loud
	var end: float = db_to_linear(LIMIT_FROM + LIMIT_KNEE)
	var bent: float = from + (1.0 - exp(-k * (minf(loud, end) - from))) / k
	return bent if loud <= end else bent * pow(loud / end, 1.0 / LIMIT_RATIO)


## 曲がりの終わりで、傾きがちょうど 1/RATIO になる曲がり方を探す。
static func _find_knee() -> float:
	var end: float = db_to_linear(LIMIT_FROM + LIMIT_KNEE)
	var low: float = 0.1
	var high: float = 100.0
	for i: int in 40:
		var k: float = sqrt(low * high)
		var slope: float = end / _bend(end, k) * exp(-k * (end - db_to_linear(LIMIT_FROM)))
		if slope > 1.0 / LIMIT_RATIO:
			low = k
		else:
			high = k
	return sqrt(low * high)

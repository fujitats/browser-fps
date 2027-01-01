extends GutTest
## 音の鳴らし方・波形・きっかけ。音の中身の数値と、試合の中でいつどこで鳴るかは、正解の記録と比べる(test_golden.gd)。

const AT: Array[float] = [1.0, 2.0, 3.0]
## 種類の違う音の大きさを比べるとき、これより低い音(Hz)は耳に小さく聞こえるので、あまり数えない
const EAR_LOW: float = 500.0

var _recorder: SoundRecorder
var _ears: Soundscape
var _time: float = 0.0


func before_each() -> void:
	_recorder = autofree(SoundRecorder.new())
	_ears = Soundscape.new(_recorder)
	_time = 0.0


func _mixer() -> SoundMixer:
	var mixer: SoundMixer = SoundMixer.new()
	add_child_autofree(mixer)
	mixer.set_process(false) # 時間はテストが進める
	return mixer


func test_音量を0にすると無音() -> void:
	var mixer: SoundMixer = _mixer()
	mixer.set_volume(0.0, 1.0)
	assert_true(AudioServer.is_bus_mute(0), "0 なら無音")
	mixer.set_volume(0.8, 0.8)
	assert_false(AudioServer.is_bus_mute(0))


func _spec(sound: SoundCue.Name, at: Array[float] = []) -> SoundSpec:
	return SoundRecipes.make(SoundCue.new(sound, PackedFloat64Array(at)))


func test_同時に鳴る数は24までで_自分の音を優先する() -> void:
	var mixer: SoundMixer = _mixer()
	assert_null(mixer.play(_spec(SoundCue.Name.STEP_WALK, [17.0, 0.0, 0.0])), "届く距離の外")
	var quiet: Array[SoundMixer.Voice] = []
	var most: int = 0
	for i: int in 300:
		quiet.append(mixer.play(_spec(SoundCue.Name.STEP_WALK, AT)))
		most = maxi(most, mixer.voices.size())
	assert_eq(most, 24, "消えかけの音を含めた上限")
	for i: int in 20:
		assert_not_null(mixer.play(_spec(SoundCue.Name.DEATH)))
	assert_null(mixer.play(_spec(SoundCue.Name.SHOT, AT)), "もっと大事な音で埋まっている")
	assert_eq(mixer.voices.size(), 24)
	for i: int in 120:
		mixer._process(1.0 / 60.0)
	assert_eq(mixer.voices.size(), 0, "鳴り終わると片付く")
	for i: int in 90:
		mixer._process(1.0 / 60.0)
	await wait_process_frames(2)
	assert_eq(mixer.get_child_count(), 1, "残響も片付き、聞く人だけが残る")


func test_相手について動く音は_近づくと大きくなり_止めると消える() -> void:
	var mixer: SoundMixer = _mixer()
	var slide: SoundMixer.Voice = mixer.play(_spec(SoundCue.Name.SLIDE, [22.0, 0.0, 0.0]))
	var before: float = slide.gain
	slide.move(PackedFloat64Array([6.0, 0.0, 0.0]))
	assert_gt(slide.gain, before * 3.0)
	slide.stop()
	for i: int in 8:
		mixer._process(1.0 / 60.0)
	assert_true(slide.done)


func test_どの音も_割れずに鳴り_同じ中身なら使い回す() -> void:
	var mixer: SoundMixer = _mixer()
	for sound: SoundCue.Name in SoundCue.Name.values():
		var take: SoundSynth.Take = mixer.take(_spec(sound))
		assert_between(take.dry_scale, 0.005, 3.0, SoundRecorder.name_of(sound))
		assert_between(take.seconds, 0.05, 1.8, SoundRecorder.name_of(sound))
		assert_eq(mixer.echo(_spec(sound)) != null, _spec(sound).echo > 0.0)
		assert_same(mixer.take(_spec(sound)), take)
	assert_almost_eq(SoundMixer._curve(0.2), 0.2, 1e-9, "静かな音は抑えない")
	assert_almost_eq(linear_to_db(SoundMixer._curve(20.0)) - linear_to_db(SoundMixer._curve(10.0)), linear_to_db(2.0) / SoundMixer.LIMIT_RATIO, 0.01, "大きな音の伸びは8分の1")
	for i: int in 24:
		mixer.play(_spec(SoundCue.Name.HEAVY_SHOT))
	assert_lt(mixer._squeeze, 0.35, "たくさん重なると、鳴り始めから全体を抑える")
	for i: int in 260:
		mixer._process(1.0 / 60.0)
	assert_gt(mixer._squeeze, 0.99, "静かになると戻る")


func test_どの音量でも_銃声が重なっても割れない() -> void:
	var mixer: SoundMixer = _mixer()
	for volume: float in [0.5, 0.8, 1.0]:
		mixer.set_volume(volume, volume)
		for count: int in 4:
			mixer.play(_spec(SoundCue.Name.SHOT))
			var most: float = 0.0
			for voice: SoundMixer.Voice in mixer.voices:
				most += voice.level()
			var out: float = most * db_to_linear(AudioServer.get_bus_volume_db(0) + AudioServer.get_bus_volume_db(AudioServer.get_bus_index(SoundMixer.BUS)))
			assert_between(out, 0.03, SoundMixer.CEILING + 1e-3, "音量 %s、%d 発" % [volume, count + 1])
		for voice: SoundMixer.Voice in mixer.voices.duplicate():
			voice.release()


func test_残響は少しずつ作り_できてから鳴る() -> void:
	var mixer: SoundMixer = _mixer()
	assert_null(mixer.play(_spec(SoundCue.Name.SHOT))._wet)
	var steps: int = 0
	while not mixer.is_idle():
		mixer._process(0.0)
		steps += 1
	assert_between(steps, 3, 20)
	assert_not_null(mixer.play(_spec(SoundCue.Name.SHOT))._wet)
	mixer._takes.clear()
	assert_gt(mixer.take(_spec(SoundCue.Name.SHOT)).seconds, 0.3, "残響を作った後も、元の波形は残っている")
	var whole: SoundEcho = SoundEcho.new(SoundSynth.render(_spec(SoundCue.Name.SHOT).layers))
	whole.work(1000000)
	assert_eq(whole.stream.data, mixer.echo(_spec(SoundCue.Name.SHOT)).stream.data, "分けて作っても同じ波形")


func test_遠い音や壁の向こうの音は_こもる() -> void:
	var step: SoundSpec = _spec(SoundCue.Name.STEP_SPRINT, AT)
	var samples: PackedFloat32Array = SoundSynth.render(step.layers)
	var clear: SoundSynth.Take = SoundSynth.bake(samples, 0.0)
	var muffled: SoundSynth.Take = SoundSynth.bake(samples, 500.0)
	assert_lt(_crossings(muffled.dry), _crossings(clear.dry) * 0.6)
	# 遠さ・壁・向きから、こもり具合の段が決まる
	var mixer: SoundMixer = _mixer()
	assert_eq(_cutoff(mixer, [0.0, 0.0, -3.0]), 0.0, "目の前はこもらない")
	assert_between(_cutoff(mixer, [0.0, 0.0, -40.0]), 2000.0, 8000.0, "遠い")
	assert_between(_cutoff(mixer, [0.0, 0.0, -3.0], true), 500.0, 2000.0, "壁の向こう")


func _cutoff(mixer: SoundMixer, at: Array[float], blocked: bool = false) -> float:
	var spec: SoundSpec = _spec(SoundCue.Name.STEP_SPRINT, at)
	spec.blocked = blocked
	return mixer.cutoff(spec)


func test_後ろの音は_前より小さく_こもる() -> void:
	var mixer: SoundMixer = _mixer()
	mixer.listen(PackedFloat64Array([0.0, 1.6, 0.0]), 0.0) # 前は z の小さいほう
	assert_eq(mixer.behind(PackedFloat64Array([0.0, 0.0, -5.0])), 0.0)
	assert_almost_eq(mixer.behind(PackedFloat64Array([5.0, 0.0, 0.0])), 0.0, 1e-9, "真横")
	assert_almost_eq(mixer.behind(PackedFloat64Array([0.0, 0.0, 5.0])), 1.0, 1e-9)
	assert_ne(_cutoff(mixer, [0.0, 0.0, 9.0]), _cutoff(mixer, [0.0, 0.0, -9.0]))
	seed(1)
	var front: SoundMixer.Voice = mixer.play(_spec(SoundCue.Name.SHOT, [0.0, 1.6, -9.0]))
	seed(1)
	var back: SoundMixer.Voice = mixer.play(_spec(SoundCue.Name.SHOT, [0.0, 1.6, 9.0]))
	assert_almost_eq(back.gain, front.gain * (1.0 - SoundMixer.BEHIND_QUIET), 1e-6)
	mixer.listen(PackedFloat64Array([0.0, 1.6, 0.0]), PI)
	assert_almost_eq(mixer.behind(PackedFloat64Array([0.0, 0.0, 5.0])), 0.0, 1e-9, "振り向くと前になる")


func test_銃声は_遠いほど小さく_遅れて届く() -> void:
	var mixer: SoundMixer = _mixer()
	var last: float = INF
	for far: float in [5.0, 15.0, 30.0, 60.0]:
		seed(1)
		var voice: SoundMixer.Voice = mixer.play(_spec(SoundCue.Name.SHOT, [0.0, 0.0, -far]))
		assert_lt(voice.gain, last, "%d m" % far)
		last = voice.gain
		var frames: int = 0
		while not (voice._dry as AudioStreamPlayer3D).playing and frames < 60:
			voice.update(1.0 / 60.0)
			frames += 1
		assert_almost_eq(frames / 60.0, far / SoundMixer.SOUND_SPEED, 0.02, "%d m の遅れ" % far)
	var own: SoundMixer.Voice = mixer.play(_spec(SoundCue.Name.SHOT))
	assert_true((own._dry as AudioStreamPlayer).playing, "自分の銃声は遅れない")


func test_遠くの録音に替わっても_銃声は大きくならない() -> void:
	for sound: SoundCue.Name in [SoundCue.Name.SHOT, SoundCue.Name.HEAVY_SHOT]:
		var near: float = 0.0
		var far: float = INF
		for take: int in 4:
			var cue: SoundCue = SoundCue.new(sound, PackedFloat64Array(AT))
			cue.take = take
			near = maxf(near, _loudness(SoundRecipes.make(cue)))
			cue.far = true
			far = minf(far, _loudness(SoundRecipes.make(cue)))
			assert_lt(_loudness(SoundRecipes.make(cue)), near * 1.1, SoundRecorder.name_of(sound))
		assert_gt(far, near * 0.4, "急に消えもしない")


## 耳に届く大きさの目安。初めの 0.2 秒の、平均の大きさ。
## above より低い音は、耳に小さく聞こえる分だけ数えない。
func _loudness(spec: SoundSpec, above: float = 0.0) -> float:
	var x: PackedFloat32Array = SoundSynth.render(spec.layers).slice(0, SoundSynth.RATE / 5)
	if above > 0.0:
		SoundSynth._filter(x, x.size(), SoundSpec.Wave.HIGHPASS, above, above, 0.0)
	var power: float = 0.0
	for v: float in x:
		power += v * v
	return sqrt(power / x.size()) * spec.volume


func test_届く前に止めた音は_鳴らずに片付く() -> void:
	var mixer: SoundMixer = _mixer()
	var slide: SoundMixer.Voice = mixer.play(_spec(SoundCue.Name.SLIDE, [0.0, 0.0, -20.0]))
	slide.stop()
	for i: int in 10:
		mixer._process(1.0 / 60.0)
	assert_true(slide.done)
	assert_eq(mixer.voices.size(), 0)


func test_素材は_どれも読めて_音が入っている() -> void:
	for kind: SoundClips.Kind in SoundClips.Kind.values():
		for i: int in SoundClips.count(kind):
			var x: PackedFloat32Array = SoundClips.samples(kind, i)
			var file: String = SoundClips.path(kind, i)
			assert_between(float(x.size()) / SoundSynth.RATE, 0.05, 1.5, file)
			assert_between(SoundSynth.peak(x, 0, x.size()), 0.5, 1.1, file)
			assert_gt(SoundSynth.peak(x, 0, mini(x.size(), SoundSynth.RATE / 20)), 0.05, "すぐに鳴り始める: " + file)
	for file: String in ResourceLoader.list_directory(SoundClips.FOLDER):
		assert_true(SoundClips.Kind.values().any(func(kind: SoundClips.Kind) -> bool: return range(SoundClips.count(kind)).any(
			func(i: int) -> bool: return SoundClips.path(kind, i).get_file() == file)), "使っていない素材: " + file)


func test_同じ音を続けても_同じ録音は続かない() -> void:
	var sounds: Sounds = Sounds.new()
	add_child_autofree(sounds)
	for sound: SoundCue.Name in [SoundCue.Name.SHOT, SoundCue.Name.HEAVY_SHOT, SoundCue.Name.STEP_WALK, SoundCue.Name.IMPACT_WALL]:
		var last: String = ""
		for i: int in 12:
			var voice: SoundMixer.Voice = sounds.play_name(sound)
			var contents: String = voice.spec.contents()
			voice.release()
			assert_ne(contents, last, SoundRecorder.name_of(sound))
			last = contents


func test_足音は_床の材質で変わる() -> void:
	var made: Dictionary[String, bool] = {}
	for kind: Footing.Kind in Footing.Kind.values():
		var cue: SoundCue = SoundCue.new(SoundCue.Name.STEP_WALK)
		cue.floor_kind = kind
		made[SoundRecipes.make(cue).contents()] = true
	assert_eq(made.size(), Footing.Kind.size())


## どの床・どの録音でもの、足元の音の大きさ。自分の銃声を 1 とした倍率で、[いちばん小さいもの, いちばん大きいもの] を返す。
func _footfall(sound: SoundCue.Name, at: Array[float] = [], strength: float = 0.5) -> Array[float]:
	var shot: float = _loudness(_spec(SoundCue.Name.SHOT), EAR_LOW)
	var found: Array[float] = [INF, 0.0]
	for kind: Footing.Kind in Footing.Kind.values():
		for take: int in 6:
			var cue: SoundCue = SoundCue.new(sound, PackedFloat64Array(at))
			cue.floor_kind = kind
			cue.take = take
			cue.strength = strength
			var spec: SoundSpec = SoundRecipes.make(cue)
			var loud: float = _loudness(spec, EAR_LOW) / shot
			if not at.is_empty():
				var far: float = Vector3(at[0], at[1], at[2]).length() # 聞く人は原点にいる
				loud *= SoundMixer.distance_gain(far, spec.near) * SoundMixer.reach_gain(far, spec)
			found[0] = minf(found[0], loud)
			found[1] = maxf(found[1], loud)
	return found


func test_自分の足音は_銃声よりずっと小さい() -> void:
	for sound: SoundCue.Name in [SoundCue.Name.STEP_CROUCH, SoundCue.Name.STEP_WALK, SoundCue.Name.STEP_SPRINT, SoundCue.Name.JUMP]:
		assert_between(_footfall(sound)[1], 0.003, 0.06, SoundRecorder.name_of(sound))
	assert_between(_footfall(SoundCue.Name.SLIDE)[1], 0.003, 0.1, "スライディング")
	assert_between(_footfall(SoundCue.Name.LAND, [], 1.0)[1], 0.003, 0.18, "いちばん強い着地")


func test_近くの相手の足音は_自分の足音より大きく_銃声より小さい() -> void:
	assert_gt(_footfall(SoundCue.Name.STEP_WALK, [5.0, 0.0, 0.0])[0], _footfall(SoundCue.Name.STEP_WALK)[1], "5m の歩き")
	assert_gt(_footfall(SoundCue.Name.STEP_SPRINT, [5.0, 0.0, 0.0])[0], _footfall(SoundCue.Name.STEP_SPRINT)[1], "5m のダッシュと、自分のダッシュ")
	assert_lt(_footfall(SoundCue.Name.STEP_SPRINT, [1.0, 0.0, 0.0])[1], 0.7, "すぐ隣のダッシュ")


func test_足音は_強さの順に大きく_床や録音ではあまり変わらない() -> void:
	var last: float = 0.0
	for sound: SoundCue.Name in [SoundCue.Name.STEP_CROUCH, SoundCue.Name.STEP_WALK, SoundCue.Name.STEP_SPRINT]:
		var found: Array[float] = _footfall(sound)
		assert_gt(found[0], last, SoundRecorder.name_of(sound) + " は、どの床でも前より大きい")
		assert_lt(found[1], found[0] * 1.6, SoundRecorder.name_of(sound) + " の床と録音の差")
		last = found[1]
	assert_gt(_footfall(SoundCue.Name.LAND, [], 0.9)[0], _footfall(SoundCue.Name.LAND, [], 0.3)[1], "高い所からの着地")
	assert_eq(SoundRecipes.METAL_TAKES.size(), SoundClips.count(SoundClips.Kind.STEP_METAL), "録音を増やしたら、そろえる倍率も足す")


func test_前もって作っていないこもり具合は_近いもので代え_次までに作る() -> void:
	var mixer: SoundMixer = _mixer()
	var near: SoundSynth.Take = mixer.take(_spec(SoundCue.Name.SHOT, [0.0, 0.0, -3.0]))
	var far: SoundSpec = _spec(SoundCue.Name.SHOT, [0.0, 0.0, -60.0])
	assert_same(mixer.take(far), near, "待たせない")
	while not mixer.is_idle():
		mixer._process(0.0)
	assert_ne(mixer.take(far), near)
	assert_lt(_crossings(mixer.take(far).dry), _crossings(near.dry))


func test_銃声は_壁の向こうと遠くと屋内で変わる() -> void:
	var sounds: CueKeeper = autofree(CueKeeper.new())
	var ears: Soundscape = Soundscape.new(sounds)
	var play: Play = Play.new(SoloSession.new("", 0))
	play.body = PlayerBody.at(-11.5, 0.0, 0.0) # マップ1の建物の1階。試す
	play.alive = true
	ears.own(play, 1.0 / 60.0)
	ears.own_shot(false)
	assert_true(sounds.cues.back().indoor, "自分も屋根の下なら響く")
	var heard: Callable = func(from: Array) -> SoundCue:
		var e: GameEvent = _shot(2)
		e.from = PackedFloat64Array(from)
		ears.event(e, 1)
		return sounds.cues.back()
	var inside: SoundCue = heard.call([-10.5, 1.6, 0.0])
	assert_false(inside.blocked)
	assert_true(inside.indoor)
	assert_false(inside.far)
	var outside: SoundCue = heard.call([-11.5, 1.6, 29.0])
	assert_true(outside.blocked)
	assert_false(outside.indoor)
	assert_true(heard.call([29.0, 1.6, 0.0]).far)


## 頼まれた音の中身を、そのまま取っておく。
class CueKeeper extends Sounds:
	var cues: Array[SoundCue] = []

	func play(cue: SoundCue) -> SoundMixer.Voice:
		cues.append(cue)
		return null


func test_ラウンドの切り替わりと_現れた相手の音() -> void:
	var play: Play = Play.new(SoloSession.new("", 0))
	play.alive = true
	_ears.own(play, 1.0 / 60.0)
	assert_eq(_recorder.names, "")
	play.resting = true
	_ears.own(play, 1.0 / 60.0)
	_ears.own(play, 1.0 / 60.0)
	assert_eq(_recorder.names, "roundEnd")
	play.resting = false
	_ears.own(play, 1.0 / 60.0)
	assert_eq(_recorder.names, "roundStart")
	var first: Snapshot.PlayerView = Snapshot.PlayerView.new()
	first.id = 2
	first.life = 1
	first.alive = true
	_ears.others([first], 1, 1.0)
	assert_eq(_recorder.names, "", "試合に入ったときからいた人")
	var clone: Snapshot.PlayerView = first.copy()
	clone.id = 3
	clone.owner = 2
	_ears.others([first, clone], 1, 1.1)
	assert_eq(_recorder.names, "appear", "分身が現れた")
	first = first.copy()
	first.life = 2
	_ears.others([first, clone], 1, 1.2)
	assert_eq(_recorder.names, "appear", "倒された人の復活も、同じ音")


## 高さの目安。波が真ん中を横切る回数。
func _crossings(stream: AudioStreamWAV) -> float:
	var count: int = 0
	for i: int in range(2, stream.data.size(), 2):
		count += int((stream.data.decode_s16(i) < 0) != (stream.data.decode_s16(i - 2) < 0))
	return count


func _shot(by: int, to: Array[float] = [0.0, 1.0, -9.0], scoped: bool = false) -> GameEvent:
	var e: GameEvent = GameEvent.new(GameEvent.Kind.SHOT)
	e.by = by
	e.from = PackedFloat64Array([0.0, 1.0, 0.0])
	e.to = PackedFloat64Array(to)
	e.scoped = scoped
	return e


func _hit(by: int, target: int, head: bool) -> GameEvent:
	var e: GameEvent = GameEvent.new(GameEvent.Kind.HIT)
	e.by = by
	e.target = target
	e.head = head
	return e


func _heard(events: Array[GameEvent]) -> String:
	for e: GameEvent in events:
		_ears.event(e, 1)
	_ears.settle()
	return _recorder.names


func test_着弾は_壁と体と頭と空で分かれる() -> void:
	assert_eq(_heard([_shot(1)]), "impactWall")
	assert_eq(_heard([_shot(1), _hit(1, 2, false)]), "hit impactBody")
	assert_eq(_heard([_shot(1), _hit(1, 2, true)]), "hit impactHead")
	assert_eq(_heard([_shot(1), _hit(1, 2, false), _hit(1, 3, false)]), "hit impactBody", "1回の射撃で2人に当てても、命中の合図は1つ")
	assert_eq(_heard([_shot(1), _hit(1, 2, false), _shot(1), _hit(1, 2, false)]), "hit hit impactBody impactBody", "2回の射撃なら2つ")
	assert_eq(_heard([_shot(1, [0.0, 101.0, 0.0])]), "")
	assert_eq(_heard([_shot(2), _hit(2, 1, true)]), "shot", "自分が受けた弾")
	assert_eq(_heard([_shot(3), _hit(3, 2, false), _shot(3)]), "shot shot impactBody impactWall")
	assert_eq(_heard([_shot(4, [0.0, 1.0, -9.0], true)]), "heavyShot impactWall")
	assert_eq(_heard([GameEvent.new(GameEvent.Kind.SCANNED), GameEvent.new(GameEvent.Kind.SCAN)]), "scanned", "使えなかったサーチは鳴らない")


## 相手を seconds 秒動かし、鳴った音の名前を返す。how(p, 秒) で、位置と姿勢を決める。
func _go(p: Snapshot.PlayerView, seconds: float, how: Callable) -> String:
	for i: int in int(seconds * 60.0):
		_time += 1.0 / 60.0
		how.call(p, i / 60.0)
		_ears.others([p.copy()], 1, _time)
	return _recorder.names


func test_相手の動きの音() -> void:
	var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
	p.id = 2
	p.alive = true
	p.life = 1
	p.x = -20.0
	p.z = -20.0
	var walk: Callable = func(speed: float) -> Callable: return func(q: Snapshot.PlayerView, _s: float) -> void: q.x += speed / 60.0
	_go(p, 0.1, walk.call(0.0))
	assert_string_starts_with(_go(p, 1.0, walk.call(6.0)), "stepWalk stepWalk")
	assert_string_contains(_go(p, 1.0, walk.call(9.0)), "stepSprint stepSprint")
	p.crouch = 1.0
	assert_string_starts_with(_go(p, 1.0, walk.call(3.0)), "crouch stepCrouch")
	p.crouch = 0.0
	_go(p, 0.1, walk.call(0.0))
	assert_eq(_go(p, 1.0, walk.call(0.0)), "", "止まれば鳴らない")
	assert_eq(_go(p, 0.8, func(q: Snapshot.PlayerView, s: float) -> void: q.y = maxf(0.0, 7.0 * s - 10.0 * s * s)), "jump land")
	p.sliding = true
	p.crouch = 1.0
	assert_eq(_go(p, 0.5, walk.call(9.0)), "slide")
	p.sliding = false
	assert_string_starts_with(_go(p, 0.05, walk.call(3.0)), "slide:stop")
	p.crouch = 0.0
	p.y = 8.0
	_go(p, 0.1, walk.call(0.0))
	assert_eq(_go(p, 1.0, func(q: Snapshot.PlayerView, s: float) -> void: q.y = maxf(0.0, 8.0 - 10.0 * s * s)), "land", "8m 落ちてもブリンクとは取り違えない")
	assert_string_contains(_go(p, 0.15, walk.call(-24.0)), "blink")
	p.x = 15.0
	assert_eq(_go(p, 0.02, walk.call(0.0)), "", "通信の途切れで飛び移ったとき")


func test_着地の強さ() -> void:
	assert_almost_eq(Soundscape.landing(7.0, 0.0), 0.3125, 1e-9)
	assert_almost_eq(Soundscape.landing(12.0, 1.0), 0.375, 1e-9, "しゃがんで受けると弱まる")


func test_音量の設定は残り_壊れた値は初めに戻る() -> void:
	var saved: Settings = Settings.read()
	assert_eq(Settings._volume("abc"), Settings.DEFAULT_VOLUME)
	assert_eq(Settings._volume(999), Settings.DEFAULT_VOLUME)
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child_autofree(main)
	main.menu.sound._sliders[0].bar.value = 50.0
	assert_eq(main.menu.sound._sliders[0].number.text, "50")
	assert_almost_eq(db_to_linear(AudioServer.get_bus_volume_db(0)), 0.25, 1e-4)
	assert_eq(Settings.read().volumes[Settings.Volume.MASTER], 50)
	main.menu.sound.volume_chosen.emit()
	assert_eq(main.sounds.mixer.voices.size(), 1, "決めると見本が鳴る")
	saved.save()

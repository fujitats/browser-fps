extends GoldenTest
## 音の中身・鳴らし方・波形が JS 版の決まりどおりか。いつどこで鳴るかの突き合わせは test_match.gd にもある。

const AT: Array[float] = [1.0, 2.0, 3.0]

var _recorder: SoundRecorder
var _ears: Soundscape
var _time: float = 0.0


func before_each() -> void:
	_recorder = autofree(SoundRecorder.new())
	_ears = Soundscape.new(_recorder)
	_time = 0.0


func test_音の中身() -> void:
	assert_gt(golden("recipes").size(), 100)
	for want: Dictionary in golden("recipes"):
		var o: Array = want.options
		var cue: SoundCue = SoundCue.new(SoundCue.Name[(want.name as String).to_snake_case().to_upper()], PackedFloat64Array() if o[0] == null else PackedFloat64Array(o.slice(0, 3)))
		cue.floor_kind = int(o[3]) as Footing.Kind
		cue.indoor = o[4] > 0.0
		cue.blocked = o[5] > 0.0
		cue.level = int(o[6])
		cue.left = o[7] > 0.0
		cue.heat = o[8]
		cue.strength = o[9]
		cue.elapsed = o[10]
		cue.amount = int(o[11])
		cue.head = o[12] > 0.0
		cue.up = o[13] > 0.0
		cue.out = o[14] > 0.0
		var s: SoundSpec = SoundRecipes.make(cue)
		var label: String = "%s %s" % [want.name, o]
		if not same([int(not s.at.is_empty()), s.volume, s.priority, s.near, s.reach, int(s.blocked), s.echo], want.place, label + " の鳴らし方"):
			return
		if s.layers.size() != want.layers.size():
			fail_test("%s: 層の数が違います。Godot %d、JS %d" % [label, s.layers.size(), want.layers.size()])
			return
		for i: int in s.layers.size():
			if not same(s.layers[i].numbers(), want.layers[i], "%s の %d 番目の層" % [label, i]):
				return


func test_遠さと壁による聞こえ方() -> void:
	for want: Array in golden("hearing"):
		var spec: SoundSpec = SoundSpec.new()
		spec.reach = INF if want[2] == null else float(want[2])
		spec.blocked = want[3] > 0.0
		var far: float = want[0]
		assert_true(same([SoundMixer.reach_gain(far, spec), SoundMixer.distance_gain(far, want[1]), SoundMixer.air_cutoff(far, spec.blocked)], want.slice(4), "%s m" % far))


func test_足元の様子() -> void:
	for want: Array in golden("footings"):
		var f: Footing = Footing.at(want[0], want[1], want[2])
		assert_true(same([f.height, int(f.kind), int(f.indoor)], want.slice(3), "%s の足元" % [want.slice(0, 3)]))


func _mixer() -> SoundMixer:
	var mixer: SoundMixer = SoundMixer.new()
	add_child_autofree(mixer)
	mixer.set_process(false) # 時間はテストが進める
	return mixer


func test_音量と全体の決まり() -> void:
	var want: Dictionary = golden("mixing")
	var mixer: SoundMixer = _mixer()
	assert_true(same([SoundMixer.BUS_GAIN, SoundMixer.LIMIT_FROM, SoundMixer.LIMIT_RATIO, SoundMixer.LIMIT_RELEASE, SoundEcho.SECONDS, mixer.max_voices],
			[want.bus] + want.limit + [want.echoSeconds, want.maxVoices], "全体の決まり"))
	mixer.set_volume(0.8, 0.35)
	assert_almost_eq(db_to_linear(AudioServer.get_bus_volume_db(0)), float(want.volume[0]), 1e-4)
	assert_almost_eq(mixer.effects_gain, float(want.volume[1]), 1e-6)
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
	for i: int in 90:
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
		assert_between(take.dry_scale, 0.005, 3.0, SoundRecorder.js_name(sound))
		assert_between(take.seconds, 0.05, 1.5, SoundRecorder.js_name(sound))
		assert_eq(mixer.echo(_spec(sound)) != null, _spec(sound).echo > 0.0)
		assert_same(mixer.take(_spec(sound)), take)
	assert_almost_eq(SoundMixer._curve(0.2), 0.2, 1e-9, "静かな音は抑えない")
	assert_almost_eq(linear_to_db(SoundMixer._curve(20.0)) - linear_to_db(SoundMixer._curve(10.0)), linear_to_db(2.0) / SoundMixer.LIMIT_RATIO, 0.01, "大きな音の伸びは8分の1")
	for i: int in 24:
		mixer.play(_spec(SoundCue.Name.HEAVY_SHOT))
	assert_lt(mixer._squeeze, 0.3, "たくさん重なると、鳴り始めから全体を抑える")
	for i: int in 200:
		mixer._process(1.0 / 60.0)
	assert_gt(mixer._squeeze, 0.99, "静かになると戻る")


func test_残響は少しずつ作り_できてから鳴る() -> void:
	var mixer: SoundMixer = _mixer()
	assert_null(mixer.play(_spec(SoundCue.Name.SHOT))._wet)
	var steps: int = 0
	while not mixer.is_idle():
		mixer._process(0.0)
		steps += 1
	assert_between(steps, 3, 12)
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
		_ears.event(e, 1, _time)
	_ears.settle()
	return _recorder.names


func test_着弾は_壁と体と頭と空で分かれる() -> void:
	assert_eq(_heard([_shot(1)]), "impactWall")
	assert_eq(_heard([_shot(1), _hit(1, 2, false)]), "hit impactBody")
	assert_eq(_heard([_shot(1), _hit(1, 2, true)]), "hit impactHead")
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
	main.menu._sliders[0].bar.value = 50.0
	assert_eq(main.menu._sliders[2].number.text, "50", "一時停止の画面にも映る")
	assert_almost_eq(db_to_linear(AudioServer.get_bus_volume_db(0)), 0.25, 1e-4)
	assert_eq(Settings.read().volumes[Settings.Volume.MASTER], 50)
	main.menu.volume_chosen.emit()
	assert_eq(main.sounds.mixer.voices.size(), 1, "決めると見本が鳴る")
	saved.save()

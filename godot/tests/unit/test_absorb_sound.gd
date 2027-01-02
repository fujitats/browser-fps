extends GutTest
## 体を吸収した音。本人にははっきり、近くの人には場所が分かるように聞こえ、ほかの人の足音を消さないこと。

const AT: Array[float] = [3.0, 0.0, 0.0]


func _spec(take: int, at: Array[float] = []) -> SoundSpec:
	var cue: SoundCue = SoundCue.new(SoundCue.Name.ABSORB, PackedFloat64Array(at))
	cue.take = take
	return SoundRecipes.make(cue)


func test_本人には位置なしで_ほかの人には体のあった所から_1回だけ鳴る() -> void:
	var recorder: SoundRecorder = autofree(SoundRecorder.new())
	var scape: Soundscape = Soundscape.new(recorder)
	var e: GameEvent = GameEvent.new(GameEvent.Kind.ABSORB)
	e.by = 2
	e.from = PackedFloat64Array(AT)
	scape.event(e, 2)
	assert_eq(recorder.heard.map(func(row: Array) -> Array: return [row[1], is_nan(row[2])]), [["absorb", true]])
	recorder.heard.clear()
	scape.event(e, 1)
	assert_eq(recorder.heard.map(func(row: Array) -> Array: return row.slice(1, 5)), [["absorb"] + AT])


func test_位置の分かる距離は歩く足音と同じで_銃声より小さい() -> void:
	assert_eq(_spec(0, AT).reach, SoundRecipes.REACH_STEP_WALK)
	for take: int in SoundClips.count(SoundClips.Kind.EAT):
		var heard: float = _loudest(HeardMix.render(_spec(take, AT)))
		assert_between(heard, 0.1, _loudest(HeardMix.render(SoundRecipes.make(SoundCue.new(SoundCue.Name.SHOT, PackedFloat64Array(AT))))))


func _loudest(x: PackedFloat32Array) -> float:
	return SoundSynth.peak(x, 0, x.size())


## どの瞬間に踏んでも、10m 先を歩く一歩の踏み始め(0.1秒)が、食べる音より小さくならない。
func test_食べている間のどこで踏んでも_10m先の一歩が聞こえる() -> void:
	var step: float = INF # いちばん小さい一歩
	for take: int in SoundClips.count(SoundClips.Kind.STEP_STONE):
		step = minf(step, _level(HeardMix.render(SoundRecipes.make(HeardMix.walker(take))), 0.0))
	for at: Array[float] in [[] as Array[float], AT]: # 自分が食べる音と、3m 横の人が食べる音
		for take: int in SoundClips.count(SoundClips.Kind.EAT):
			var eat: PackedFloat32Array = HeardMix.render(_spec(take, at))
			var most: float = 0.0
			for i: int in 24:
				most = maxf(most, _level(HeardMix.yielding(eat, [i * 0.05]), i * 0.05))
			gut.p("一歩 %.4f、食べる音 %.4f(譲らないと %.4f)" % [step, most, _level(eat, 0.0)])
			assert_lt(most, step, "%s の %d 番目" % [at, take])
			assert_lt(HeardMix.level(eat, 1.15), step * 0.8, "飲み込んだ後")
			var loud: float = _loudest(eat) * SoundMixer.BUS_GAIN
			assert_gt(linear_to_db(SoundMixer._curve(loud) / loud), -1.0, "ほかの音を下げる量")


func test_ほかの人の足音が鳴った瞬間だけ_食べる音が下がって戻る() -> void:
	var mixer: SoundMixer = SoundMixer.new()
	add_child_autofree(mixer)
	mixer.set_process(false) # 時間はテストが進める
	var eat: SoundMixer.Voice = mixer.play(_spec(0))
	var full: float = eat.gain
	mixer.play(SoundRecipes.make(SoundCue.new(SoundCue.Name.STEP_WALK)))
	assert_eq(eat.gain, full, "自分の足音では下げない")
	mixer.play(SoundRecipes.make(HeardMix.walker(0)))
	for i: int in 3: # 音が届くまで待つ
		mixer._process(1.0 / 60.0)
	assert_almost_eq(eat.gain, full * SoundMixer.GIVE_WAY, 1e-4)
	for i: int in 24:
		mixer._process(1.0 / 60.0)
	assert_almost_eq(eat.gain, full, full * 0.05)


## from 秒から 0.1 秒間の大きさ。足音の聞き分けに効く高さだけを見る。
func _level(x: PackedFloat32Array, from: float) -> float:
	var part: PackedFloat32Array = x.slice(maxi(0, int((from - 0.05) * SoundSynth.RATE)), int((from + 0.1) * SoundSynth.RATE))
	SoundSynth._filter(part, part.size(), SoundSpec.Wave.HIGHPASS, SkinSoundMix.EAR_LOW, SkinSoundMix.EAR_LOW, 0.0)
	var power: float = 0.0
	for i: int in range(maxi(0, part.size() - int(0.1 * SoundSynth.RATE)), part.size()):
		power += part[i] * part[i]
	return sqrt(power / (0.1 * SoundSynth.RATE))

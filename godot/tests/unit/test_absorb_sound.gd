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


## 噛む合間ごとに、近くの一歩が抜けて聞こえる。飲み込んだ後は、遠くの一歩も聞こえる。
func test_食べている間も_近くの足音が聞こえる() -> void:
	var near: float = INF # 4m 前を歩く相手
	var far: float = INF # 10m 前を歩く相手
	for take: int in SoundClips.count(SoundClips.Kind.STEP_STONE):
		var cue: SoundCue = HeardMix.walker(take)
		far = minf(far, HeardMix.level(HeardMix.render(SoundRecipes.make(cue)), 0.0))
		cue.at = PackedFloat64Array([0.0, 0.0, -4.0])
		near = minf(near, _levels(HeardMix.render(SoundRecipes.make(cue))).max())
	for take: int in SoundClips.count(SoundClips.Kind.EAT):
		var eat: PackedFloat32Array = HeardMix.render(_spec(take))
		var gaps: int = 0
		var quiet: bool = true
		for level: float in _levels(eat).slice(0, 50): # 1秒まで
			if level < near and not quiet:
				gaps += 1
			quiet = level < near
		assert_gt(gaps, 2, "噛む合間の数")
		assert_lt(HeardMix.level(eat, 1.3), far * 0.8, "飲み込んだ後")
		var loud: float = _loudest(eat) * SoundMixer.BUS_GAIN
		assert_gt(linear_to_db(SoundMixer._curve(loud) / loud), -1.0, "ほかの音を下げる量")


## 0.02秒ごとの、0.05秒間の大きさ。足音の聞き分けに効く高さだけを見る。
func _levels(x: PackedFloat32Array) -> Array[float]:
	SoundSynth._filter(x, x.size(), SoundSpec.Wave.HIGHPASS, SkinSoundMix.EAR_LOW, SkinSoundMix.EAR_LOW, 0.0)
	var made: Array[float] = []
	var long: int = int(0.05 * SoundSynth.RATE)
	for from: int in range(0, x.size() - long, int(0.02 * SoundSynth.RATE)):
		var power: float = 0.0
		for i: int in range(from, from + long):
			power += x[i] * x[i]
		made.append(sqrt(power / long))
	return made

extends GutTest
## スコープの一発(全弾の一発)の音。重ねた衝撃とこだまで太く長くなり、遠くや壁の向こうの聞き取りやすさは、重ねる前と変わらないこと。

const AT: Array[float] = [1.0, 2.0, 3.0]
## 低い衝撃とみなす高さ(Hz)
const LOW: float = 160.0
## 聞き取りやすさを比べる、鳴り始めの秒と、違いの限り(dB)
const START: float = 0.3
const SAME: float = 1.5


func _spec(take: int, far: bool = false, blocked: bool = false) -> SoundSpec:
	var cue: SoundCue = SoundCue.new(SoundCue.Name.HEAVY_SHOT, PackedFloat64Array(AT))
	cue.take = take
	cue.far = far
	cue.blocked = blocked
	return SoundRecipes.make(cue)


## 衝撃とこだまを重ねる前の、録音だけの一発。
func _bare(spec: SoundSpec, far: bool = false) -> SoundSpec:
	var bare: SoundSpec = SoundSpec.new()
	bare.volume = spec.volume / SoundRecipes.heavy_held(far, spec.blocked)
	bare.echo = spec.echo
	bare.layers = spec.layers.filter(func(layer: SoundSpec.Layer) -> bool: return int(layer.from) != SoundClips.Kind.BOOM)
	assert_eq(bare.layers.size(), spec.layers.size() - 1)
	return bare


## from 秒から to 秒までの平均の大きさ。cutoff があれば、それより高い音を落とす。above があれば、それより低い音を落とす。
func _level(spec: SoundSpec, from: float, to: float, cutoff: float = 0.0, above: float = 0.0) -> float:
	var x: PackedFloat32Array = SkinSoundMix.render(spec, to, cutoff)
	if above > 0.0:
		SoundSynth._filter(x, x.size(), SoundSpec.Wave.HIGHPASS, above, above, 0.0)
	var power: float = 0.0
	for i: int in range(int(from * SoundSynth.RATE), x.size()):
		power += x[i] * x[i]
	return sqrt(power / ((to - from) * SoundSynth.RATE))


func test_低い衝撃と長い余韻がある() -> void:
	for take: int in SoundClips.count(SoundClips.Kind.HEAVY):
		var spec: SoundSpec = _spec(take)
		var bare: SoundSpec = _bare(spec)
		assert_gt(_level(spec, 0.0, START, LOW), _level(bare, 0.0, START, LOW) * 1.4, "低い衝撃")
		assert_gt(_level(spec, START, 1.0), _level(bare, START, 1.0) * 1.4, "こだま")


func test_遠くや壁の向こうの聞き取りやすさは_重ねる前と同じ() -> void:
	for take: int in SoundClips.count(SoundClips.Kind.HEAVY):
		for way: Array in [[true, false, 4000.0], [false, true, 1000.0], [true, true, 500.0]]: # [遠いか, 壁の向こうか, そのときのこもり具合の段]
			var spec: SoundSpec = _spec(take, way[0], way[1])
			var change: float = _level(spec, 0.0, START, way[2], 200.0) / _level(_bare(spec, way[0]), 0.0, START, way[2], 200.0) # 200Hz より下は、小さな音では耳に届きにくい
			assert_almost_eq(linear_to_db(change), 0.0, SAME, str(way))


func test_重なっても割れない() -> void:
	var mixer: SoundMixer = SoundMixer.new()
	add_child_autofree(mixer)
	mixer.set_process(false)
	mixer.set_volume(1.0, 1.0)
	for i: int in 3:
		mixer.play(SoundRecipes.make(SoundCue.new(SoundCue.Name.HEAVY_SHOT)))
		var most: float = 0.0
		for voice: SoundMixer.Voice in mixer.voices:
			most += voice.level()
		assert_lt(most * db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(SoundMixer.BUS))), SoundMixer.CEILING + 1e-3, "%d 発" % (i + 1))


func test_撃った後の相手の足音が_こだまに埋もれない() -> void:
	var step: float = INF # 10m 前を歩く相手の、いちばん小さい一歩
	for take: int in SoundClips.count(SoundClips.Kind.STEP_STONE):
		step = minf(step, HeardMix.level(HeardMix.render(SoundRecipes.make(HeardMix.walker(take))), 0.0))
	for take: int in SoundClips.count(SoundClips.Kind.HEAVY):
		var cue: SoundCue = SoundCue.new(SoundCue.Name.HEAVY_SHOT)
		cue.take = take
		var spec: SoundSpec = SoundRecipes.make(cue)
		var shot: PackedFloat32Array = HeardMix.render(spec)
		var bare: PackedFloat32Array = HeardMix.render(_bare(spec))
		assert_lt(HeardMix.level(shot, 0.8), step * 0.8, "0.8秒後の一歩は、余韻より大きい")
		for row: Array in [[0.1, 2.5], [0.45, 2.5], [0.8, 1.0]]: # [撃ってからの秒, 重ねる前から増えてよい大きさ(dB)]
			assert_lt(linear_to_db(HeardMix.level(shot, row[0]) / HeardMix.level(bare, row[0])), row[1], "%s 秒後" % row[0])

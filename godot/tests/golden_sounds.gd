class_name GoldenSounds
extends RefCounted
## 正解の記録のうち、音の中身と聞こえ方。使うのは GoldenRecorder だけ。

const WHERE: Array[float] = [1.0, 2.0, 3.0]
## 足元の床や、上下の階で変わる音
const UNDERFOOT: Array[SoundCue.Name] = [SoundCue.Name.STEP_WALK, SoundCue.Name.STEP_SPRINT, SoundCue.Name.STEP_CROUCH, SoundCue.Name.LAND, SoundCue.Name.JUMP, SoundCue.Name.SLIDE, SoundCue.Name.CROUCH]
## 記録する音と、その並び。分身を倒した音(CLONE_KILL)・現れた音(APPEAR)・ラウンドの鐘の中身は入れていない
const SOUNDS: Array[SoundCue.Name] = [
	SoundCue.Name.SHOT, SoundCue.Name.HEAVY_SHOT, SoundCue.Name.RELOAD, SoundCue.Name.IMPACT_WALL, SoundCue.Name.IMPACT_BODY, SoundCue.Name.IMPACT_HEAD,
	SoundCue.Name.HIT, SoundCue.Name.KILL, SoundCue.Name.HURT, SoundCue.Name.DEATH, SoundCue.Name.RESPAWN, SoundCue.Name.STEP_WALK,
	SoundCue.Name.STEP_SPRINT, SoundCue.Name.STEP_CROUCH, SoundCue.Name.LAND, SoundCue.Name.JUMP, SoundCue.Name.SLIDE, SoundCue.Name.CROUCH,
	SoundCue.Name.BLINK, SoundCue.Name.SCOPE, SoundCue.Name.SCAN, SoundCue.Name.SCANNED, SoundCue.Name.BLINK_READY, SoundCue.Name.SCAN_READY,
]
## 自分にだけ鳴り、位置を渡さない音
const OWN: Array[SoundCue.Name] = [
	SoundCue.Name.RELOAD, SoundCue.Name.HIT, SoundCue.Name.KILL, SoundCue.Name.HURT, SoundCue.Name.DEATH, SoundCue.Name.RESPAWN,
	SoundCue.Name.SCOPE, SoundCue.Name.SCAN, SoundCue.Name.SCANNED, SoundCue.Name.BLINK_READY, SoundCue.Name.SCAN_READY,
]


## 音ごとの、鳴らし方の決まりと、重ねる層の数値。
static func recipes() -> Array:
	var made: Array = []
	for sound: SoundCue.Name in SOUNDS:
		var wheres: Array[Dictionary] = [{}]
		if sound not in OWN:
			wheres.append({"at": WHERE})
		if sound in UNDERFOOT:
			for floor_kind: Footing.Kind in Footing.Kind.values():
				for level: int in [-1, 0, 1]:
					wheres.append({"at": WHERE, "floor_kind": floor_kind, "level": level, "indoor": level == 0, "blocked": level != 0})
					wheres.append({"floor_kind": floor_kind, "level": level})
		for where: Dictionary in wheres:
			for more: Dictionary in _variations(sound):
				var cue: SoundCue = SoundCue.new(sound)
				for key: String in where:
					cue.set(key, where[key])
				for key: String in more:
					cue.set(key, more[key])
				var s: SoundSpec = SoundRecipes.make(cue)
				made.append({"name": SoundRecorder.name_of(sound), "options": SoundRecorder.numbers(cue).map(GoldenRecorder.num),
					"place": [int(not s.at.is_empty()), s.volume, s.priority, s.near, GoldenRecorder.num(s.reach), int(s.blocked), s.echo, s.bright],
					"layers": s.layers.map(func(layer: SoundSpec.Layer) -> Array: return layer.numbers())})
	return made


## 同じ音の中での鳴らし分け。
static func _variations(sound: SoundCue.Name) -> Array:
	match sound:
		SoundCue.Name.SHOT, SoundCue.Name.HEAVY_SHOT:
			return [{}, {"take": 2}, {"far": true}, {"indoor": true}]
		SoundCue.Name.HIT:
			return [{}, {"head": true}]
		SoundCue.Name.KILL:
			return range(1, KillStreak.STAGES + 1).map(func(stage: int) -> Dictionary: return {"stage": stage})
		SoundCue.Name.HURT:
			return [{"amount": 10}, {"amount": 50}, {"amount": 200}]
		SoundCue.Name.LAND:
			return [{"strength": 0.0}, {"strength": 0.3}, {"strength": 0.9}]
		SoundCue.Name.SLIDE:
			return [{}, {"elapsed": 0.05}, {"elapsed": 0.5}, {"elapsed": 2.0}]
		SoundCue.Name.CROUCH:
			return [{}, {"up": true}]
		SoundCue.Name.SCOPE:
			return [{}, {"out": true}]
		SoundCue.Name.STEP_WALK, SoundCue.Name.STEP_SPRINT, SoundCue.Name.STEP_CROUCH:
			return [{"left": false}, {"left": true}]
	return [{}]


## 全体の決まりと、音量を 0.8 と 0.35 にしたときの大きさ。
static func mixing() -> Dictionary:
	var mixer: SoundMixer = SoundMixer.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(mixer)
	mixer.set_volume(0.8, 0.35)
	var made: Dictionary = {"bus": SoundMixer.BUS_GAIN, "limit": [SoundMixer.LIMIT_FROM, SoundMixer.LIMIT_RATIO, SoundMixer.LIMIT_RELEASE], "echoSeconds": SoundEcho.SECONDS,
		"maxVoices": mixer.max_voices, "volume": [db_to_linear(AudioServer.get_bus_volume_db(0)), mixer.effects_gain]}
	mixer.free()
	return made


## 遠さごとの [距離, near, reach, 遮られているか, 届く距離による大きさ, 遠さによる大きさ, こもり具合]。
static func hearing() -> Array:
	var made: Array = []
	for far: float in [0.0, 1.0, 3.0, 4.0, 7.5, 12.0, 15.9, 27.0, 60.0]:
		for range_of: Array in [[1.5, 5.0], [2.7, 16.0], [4.0, 28.0], [7.0, INF]]:
			for blocked: bool in [false, true]:
				var spec: SoundSpec = SoundSpec.new()
				spec.near = range_of[0]
				spec.reach = range_of[1]
				spec.blocked = blocked
				if far < spec.reach:
					made.append([far, spec.near, GoldenRecorder.num(spec.reach), int(blocked), SoundMixer.reach_gain(far, spec), SoundMixer.distance_gain(far, spec.near), SoundMixer.air_cutoff(far, blocked)])
	return made


## 足元の様子。[x, y, z, 高さ, 材質, 屋内か]
static func footings() -> Array:
	var random: SeededRandom = SeededRandom.new(17)
	var wide: float = Arena.HALF * 2.0 - 2.0
	var places: Array = range(0, Arena.waypoints.size(), 3).map(func(i: int) -> Array: return Array(Arena.waypoints.slice(i, i + 3)))
	for i: int in 300:
		places.append([(random.next() - 0.5) * wide, random.next() * 8.0, (random.next() - 0.5) * wide])
	return places.map(func(p: Array) -> Array:
		var f: Footing = Footing.at(p[0], p[1], p[2])
		return p + [f.height, int(f.kind), int(f.indoor)])

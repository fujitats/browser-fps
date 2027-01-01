class_name GoldenRecorder
extends RefCounted
## 決まった場面で今のゲームの計算を動かし、正解の記録(tests/golden/golden.json)と同じ形にまとめる。
## 書き出すのは export_golden.gd、記録と比べるのは unit/test_golden.gd。場面の種や手順を変えたら、記録し直す。
## 試合は golden_match.gd、音は golden_sounds.gd にある。

const PATH: String = "res://tests/golden/golden.json"
## 許すずれ。計算の部品(sin など)の作りの違いで、最後の桁だけが変わることがある
const TOLERANCE: float = 1e-6
## 記録で分けて持つ数値。残りの数値は rules に入る
const BODY: Array[String] = ["RADIUS", "HEIGHT", "EYE", "NECK", "HEAD_RADIUS", "CROUCH_DROP", "CROUCH_EYE_DROP"]
const SCAN: Array[String] = ["SCAN_SHOW_TIME", "SCAN_INTERVAL"]
const SCOPED: Array[String] = ["SCOPED_BODY_DAMAGE", "SCOPED_HEAD_DAMAGE", "SCOPED_FALLOFF_STRETCH"]


## 記録の項目と、その作り方。並びは golden.json と同じ。
static func sections() -> Dictionary[String, Callable]:
	return {
		"rules": _rules, "scopedBodyDamage": func() -> int: return Rules.SCOPED_BODY_DAMAGE, "scopedHeadDamage": func() -> int: return Rules.SCOPED_HEAD_DAMAGE,
		"scopedFalloffStretch": func() -> float: return Rules.SCOPED_FALLOFF_STRETCH, "body": _constants.bind(BODY, ""), "scan": _constants.bind(SCAN, "SCAN_"),
		"interpDelay": func() -> float: return SnapshotBuffer.INTERP_DELAY, "half": func() -> float: return Arena.HALF, "spawns": _spawns, "waypoints": _waypoints, "boxes": _boxes,
		"movement": _movement, "rays": _rays, "targets": _targets, "damage": _damage, "weapons": _weapons, "spread": _spread, "eyes": _eyes, "scatters": _scatters,
		"names": _names, "version": version, "guestMessages": _guest_messages, "codes": _codes, "hostMessages": GoldenMatch.host_messages,
		"killLog": _kill_log, "hurtFrom": _hurt_from, "abilities": _abilities, "paths": _paths, "interpolation": _interpolation,
		"guard": GoldenMatch.guard, "guardEdges": GoldenMatch.guard_edges,
		"recipes": GoldenSounds.recipes, "mixing": GoldenSounds.mixing, "hearing": GoldenSounds.hearing, "footings": GoldenSounds.footings,
		"matches": GoldenMatch.matches,
	}


static func load_record() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(PATH))


## 今の動き got と記録 want の、最初に食い違った所。同じなら空。null は、無限大か「なし」。
static func difference(got: Variant, want: Variant, at: String) -> String:
	if got is Dictionary and want is Dictionary:
		for key: String in want:
			if not got.has(key):
				return "%s: 今は「%s」がありません" % [at, key]
		for key: String in got:
			if not want.has(key):
				return "%s: 記録に「%s」がありません" % [at, key]
			var inside: String = difference(got[key], want[key], "%s.%s" % [at, key])
			if not inside.is_empty():
				return inside
		return ""
	if got is Array and want is Array:
		for i: int in mini(got.size(), want.size()):
			var inside: String = difference(got[i], want[i], "%s[%d]" % [at, i])
			if not inside.is_empty():
				return inside
		return "" if got.size() == want.size() else "%s: 数が違います。今 %d、記録 %d" % [at, got.size(), want.size()]
	if _is_number(got) and _is_number(want):
		var a: float = float(got)
		var b: float = float(want)
		return "" if a == b or absf(a - b) <= TOLERANCE else "%s: 今 %s、記録 %s" % [at, got, want]
	return "" if typeof(got) == typeof(want) and got == want else "%s: 今 %s、記録 %s" % [at, got, want]


static func _is_number(v: Variant) -> bool:
	return v is float or v is int


## JSON に無限大と NAN はないので null にする。
static func num(v: float) -> Variant:
	return v if is_finite(v) else null


# ---- 数値とマップ ----

static func _constants(names: Array[String], prefix: String) -> Dictionary:
	var made: Dictionary = {}
	for name: String in names:
		made[name.trim_prefix(prefix).to_lower().to_camel_case()] = (Rules as Script).get(name)
	return made


static func _rules() -> Dictionary:
	var names: Array[String] = []
	for name: String in _rule_names():
		if name not in BODY and name not in SCAN and name not in SCOPED:
			names.append(name)
	return _constants(names, "")


## const と static var の、すべての数値の名前。
static func _rule_names() -> Array:
	var variables: Array = (Rules as Script).get_property_list().map(func(p: Dictionary) -> String: return p.name)
	return (Rules as Script).get_script_constant_map().keys() + variables.filter(func(name: String) -> bool: return name == name.to_upper())


static func _spawns() -> Array:
	return Arena.spawns.map(func(s: Vector2i) -> Array: return [s.x, s.y])


## [x, z, 高さ]
static func _waypoints() -> Array:
	return range(0, Arena.waypoints.size(), 3).map(func(i: int) -> Array: return [Arena.waypoints[i], Arena.waypoints[i + 2], Arena.waypoints[i + 1]])


static func _boxes() -> Array:
	return Arena.boxes.map(func(b: MapBox) -> Array: return [b.x0, b.y0, b.z0, b.x1, b.y1, b.z1, b.color])


## Wire.VERSION のうち、通信の形とマップ1の地形から作る部分。
static func version() -> String:
	var boxes: Array = Arena.boxes.map(func(b: MapBox) -> String: return "[[%s],[%s]]" % [_plain([b.x0, b.y0, b.z0]), _plain([b.x1, b.y1, b.z1])])
	var hash: int = 0
	for c: String in "[%s,[%s]]" % [_plain([Arena.HALF]), ",".join(PackedStringArray(boxes))]:
		hash = (hash * 31 + c.unicode_at(0)) & 0xffffffff
	return "4+scan+hitfrom+guard+map" + String.num_int64(hash, 36)


## 数を、ちょうど同じ数に戻るいちばん短い小数で並べる。組み込みの変換は最後の桁の扱いが場所で違い、版が変わってしまうので使わない。
static func _plain(numbers: Array) -> String:
	return ",".join(PackedStringArray(numbers.map(func(v: float) -> String:
		for places: int in 16:
			var whole: float = roundf(absf(v) * 10.0 ** places)
			if whole >= 2.0 ** 53: # これより大きい整数は、1つずつ区別できない
				break
			if whole / 10.0 ** places == absf(v):
				var digits: String = str(int(whole)).lpad(places + 1, "0")
				return ("-" if v < 0.0 else "") + (digits if places == 0 else digits.insert(digits.length() - places, "."))
		return JSON.stringify(v, "", false, true).replace("e-0", "e-"))))


# ---- 動き ----

const FORWARD: Dictionary = {"forward": 1}
const RUN: Dictionary = {"forward": 1, "sprint": true}


## segments は、同じ操作を続けるフレーム数と操作の列。every フレームごとの体の状態を残す。
static func _run(name: String, start: Array, segments: Array, rate: int = 60, every: int = 1) -> Dictionary:
	var body: PlayerBody = PlayerBody.at(start[0], start[1], start[2])
	var full: Array = []
	var samples: Array = []
	var frame: int = 0
	for segment: Dictionary in segments:
		var s: Dictionary = {"forward": 0, "side": 0, "yaw": 0, "pitch": 0, "jump": false, "sprint": false, "crouch": false}.merged(segment, true)
		full.append(s)
		var input: MoveInput = MoveInput.new()
		for key: String in s:
			if key != "frames":
				input.set(key, s[key])
		for i: int in s.frames:
			body.step(input, 1.0 / rate)
			frame += 1
			if frame % every == 0:
				samples.append([body.x, body.y, body.z, body.vy, body.crouch, body.step_offset, body.slide_speed, body.blink_wait,
					int(body.on_ground), int(body.sprinting), int(body.sliding)])
	return {"name": name, "start": start, "rate": rate, "every": every, "segments": full, "samples": samples}


## 操作 what を frames フレーム続ける。
static func _keep(frames: int, what: Dictionary = {}, more: Dictionary = {}) -> Dictionary:
	return {"frames": frames}.merged(what).merged(more, true)


static func _movement() -> Array:
	var corner: Array = [-18, 0, 18]
	var side: Array = [-18, 0, 0]
	var jump: Dictionary = {"jump": true}
	var crouch: Dictionary = {"crouch": true}
	var made: Array = [
		_run("歩く", [0, 0, -18], [_keep(30, FORWARD)]),
		_run("斜めに歩いても速くならない", [0, 0, -18], [_keep(30, FORWARD, {"side": 1, "yaw": 0.7})]),
		_run("ダッシュ", corner, [_keep(40, RUN)]),
		_run("しゃがみ歩き", corner, [_keep(40, FORWARD, crouch), _keep(20)]),
		_run("ジャンプ", corner, [_keep(1, jump), _keep(60)]),
		_run("ダッシュジャンプは着地まで勢いが続く", corner, [_keep(10, RUN), _keep(2, RUN, jump), _keep(60, FORWARD)]),
		_run("スライディング", corner, [_keep(10, RUN), _keep(90, RUN, crouch), _keep(20)]),
		_run("空中で押して着地で滑り出す", corner, [_keep(10, RUN), _keep(1, RUN, jump), _keep(10, RUN), _keep(90, FORWARD, crouch)]),
		_run("続けて滑れない", corner, [_keep(10, RUN), _keep(20, RUN, crouch), _keep(5, RUN), _keep(40, RUN, crouch)]),
	]
	var ways: Dictionary[String, Dictionary] = {"前": {"yaw": 0}, "後ろ": {"forward": -1}, "右": {"side": 1}, "左上": {"side": -1, "pitch": 0.6}, "真上": {"pitch": 1.5}, "下": {"pitch": -1}}
	for way: String in ways:
		made.append(_run("ブリンク(%s)" % way, side, [_keep(1, jump), _keep(15), _keep(1, jump, ways[way]), _keep(150, ways[way])]))
	made.append_array([
		_run("細かい刻みのブリンク", side, [_keep(2, jump), _keep(40), _keep(2, jump, {"pitch": 0.5}), _keep(200, {"pitch": 0.5})], 144),
		_run("階段を上って橋を渡る", [-9, 0, 12.2], [_keep(100, FORWARD), _keep(60, FORWARD, {"yaw": 0.2}), _keep(120, RUN, {"yaw": -PI / 2.0})]),
		_run("2階の踊り場から屋上へ上がる", [-15.75, 3.3, 3.6], [_keep(90, FORWARD), _keep(40, FORWARD, {"yaw": -PI / 2.0})]),
		_run("離れの上から屋上へ上がる", [-13.2, 3.3, -11.8], [_keep(90, FORWARD, {"yaw": PI})]),
		_run("低い通路をしゃがんで通り、出るまで立てない", [-5.5, 0, -10], [_keep(60, FORWARD, {"yaw": -PI / 2.0, "crouch": true}), _keep(200, FORWARD, {"yaw": -PI / 2.0})]),
		_run("木箱に跳び乗る", [-3, 0, 2.5], [_keep(1, FORWARD, jump), _keep(60, FORWARD)]),
		_run("天井に当たる", [-11, 0, 0], [_keep(1, jump), _keep(12), _keep(1, jump, {"pitch": 1.5}), _keep(60, {"pitch": 1.5})]),
	])
	# でたらめな入力。場所と操作の組み合わせを広く通す
	var random: SeededRandom = SeededRandom.new(7)
	var starts: Array = Arena.spawns.map(func(s: Vector2i) -> Array: return [s.x, 0, s.y])
	starts.append_array([[-10, 0, 0], [-9.5, 3.3, 0], [0, 3.3, 0], [9, 0, 6.5], [-9.5, 6.6, 2.5]])
	var rates: Array[int] = [60, 60, 45, 144]
	for n: int in 48:
		var yaw: float = random.next() * 7.0 - 3.5
		var segments: Array = []
		for i: int in 40:
			yaw += (random.next() - 0.5) * 2.0
			segments.append({"frames": 1 + floori(random.next() * 30.0), "forward": 1 if random.next() < 0.75 else 0 if random.next() < 0.5 else -1,
				"side": [-1, 0, 0, 1][floori(random.next() * 4.0)], "yaw": yaw, "pitch": (random.next() - 0.4) * 2.4,
				"jump": random.next() < 0.35, "sprint": random.next() < 0.6, "crouch": random.next() < 0.35})
		made.append(_run("でたらめな操作 %d" % (n + 1), starts[n % starts.size()], segments, rates[n % rates.size()], 25))
	return made


# ---- 弾と武器 ----

static func _rays(random: SeededRandom = SeededRandom.new(11)) -> Array:
	var made: Array = []
	var wide: float = Arena.HALF * 2.0 - 2.0
	for i: int in 400:
		var from: PackedFloat64Array = PackedFloat64Array([(random.next() - 0.5) * wide, random.next() * 5.0, (random.next() - 0.5) * wide])
		var dir: PackedFloat64Array = Spread.scatter(random.next() * 7.0, random.next() * 2.0 - 1.0, 0.0, random)
		made.append({"from": Array(from), "dir": Array(dir), "dist": BodyPhysics.ray_map(from, dir)})
	return made


static func _targets() -> Array:
	var random: SeededRandom = SeededRandom.new(11)
	_rays(random) # 乱数の列を、弾の場面の続きから使う
	var made: Array = []
	for i: int in 300:
		var p: Dictionary = {"x": (random.next() - 0.5) * 4.0, "y": random.next(), "z": -3.0 - random.next() * 10.0, "crouch": 0.0 if random.next() < 0.5 else random.next()}
		var dir: PackedFloat64Array = PackedFloat64Array([p.x + (random.next() - 0.5), p.y + random.next() * 2.0 - 1.6, p.z])
		var length: float = sqrt(dir[0] ** 2 + dir[1] ** 2 + dir[2] ** 2)
		for axis: int in 3:
			dir[axis] /= length
		var hit: BodyPhysics.PlayerHit = BodyPhysics.ray_player(PackedFloat64Array([0.0, 1.6, 0.0]), dir, p.x, p.y, p.z, p.crouch)
		made.append({"p": p, "from": [0, 1.6, 0], "dir": Array(dir), "dist": num(hit.dist), "head": hit.head})
	return made


## [距離, 頭以外, 頭, スコープで頭以外, スコープで頭]
static func _damage() -> Array:
	return [0.0, 2.0, 5.0, 10.0, 15.0, 20.0, 27.5, 30.0, 33.0, 39.9, 40.0, 60.0, 79.9, 80.0, 100.0].map(func(d: float) -> Array:
		return [d, Rules.bullet_damage(false, d, false), Rules.bullet_damage(true, d, false), Rules.bullet_damage(false, d, true), Rules.bullet_damage(true, d, true)])


static func _weapons() -> Array:
	var random: SeededRandom = SeededRandom.new(3)
	var made: Array = []
	for burst: int in [1, 4]:
		var weapon: Weapon = Weapon.new(burst)
		var steps: Array = []
		for i: int in 500:
			var dt: float = 0.01 + random.next() * 0.09
			var roll: float = random.next()
			var act: String = "fire" if roll < 0.6 else "all" if roll < 0.62 else "reload" if roll < 0.64 else "wait"
			var grace: float = 0.0 if random.next() < 0.5 else 0.25
			weapon.update(dt)
			var result: int = 0
			match act:
				"fire", "all":
					result = weapon.try_fire(grace, act == "all")
				"reload":
					result = int(weapon.start_reload())
			steps.append([dt, act, grace, result, weapon.ammo, weapon.reload_left, weapon.heat, weapon.shot_heat])
		made.append({"burst": burst, "steps": steps})
	return made


static func _spread() -> Array:
	var made: Array = []
	for row: Array in [[0, 0, -18, 0, false], [0, 0, -18, 1, false], [0, 0, -18, 0.5, false], [0, 0, -18, 1, true], [0, 1, -18, 0, false], [-9.5, 3.3, 0, 0, false], [-3, 1, 0, 1, false]]:
		var body: Body = Body.new()
		body.x = row[0]
		body.y = row[1]
		body.z = row[2]
		body.crouch = row[3]
		body.sliding = row[4]
		for heat: float in [0.0, 0.125, 0.5, 1.0]:
			made.append({"pose": {"x": row[0], "y": row[1], "z": row[2], "crouch": row[3], "sliding": row[4], "stepOffset": 0}, "heat": heat,
				"ground": body.stands_on_ground(), "angle": Spread.angle(heat, body)})
	return made


## [しゃがみ, 段のずれ, 高さ2mに立つ人の目の高さ]
static func _eyes() -> Array:
	return [[0.0, 0.0], [1.0, 0.0], [0.5, 0.3], [0.0, 0.6], [1.0, -0.6]].map(func(row: Array) -> Array:
		var body: Body = Body.new()
		body.y = 2.0
		body.crouch = row[0]
		body.step_offset = row[1]
		return [row[0], row[1], body.eye_height()])


static func _scatters() -> Array:
	var random: SeededRandom = SeededRandom.new(5)
	return range(60).map(func(i: int) -> Dictionary:
		var yaw: float = i * 0.37 - 9.0
		var pitch: float = sin(i) * 1.4
		var angle: float = (i % 6) * 0.015
		return {"yaw": yaw, "pitch": pitch, "angle": angle, "dir": Array(Spread.scatter(yaw, pitch, angle, random))})


# ---- 名前と、オンラインの知らせ ----

## 前後から取り除く空白すべてと、似ていても取り除かない文字(ゼロ幅の空白など)を試す。
static func _names() -> Array:
	var spaces: Array = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0xa0, 0x1680] + range(0x2000, 0x200b) + [0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff]
	var names: Array = ["", "名前", "  a\tb\n ", "\u0001名\u007f前", "\u0001\u3000 ", "あいうえおかきくけこさしすせそ", "\u3000あいうえおかきくけこさ\u3000しす", "😀".repeat(7), "名😀前"]
	for code: int in spaces + [0x85, 0x180e, 0x200b, 0x2060]:
		var c: String = String.chr(code)
		names.append_array([c + c, "%s名%s前%s" % [c, c, c]])
	return names.map(func(name: String) -> Array: return [name, PlayerName.clean(name)])


## 参加者から届く知らせの検査。[届いたもの, 検査の答え]。1欄ずつ壊して、どれを断るかまで比べる。
static func _guest_messages() -> Array:
	var pose: Dictionary = {"x": 1.5, "y": 3.3, "z": -18, "yaw": 7, "pitch": -0.4, "crouch": 0.5, "sliding": true, "stepOffset": -0.2, "life": 3}
	var broken: Dictionary[String, Array] = {"x": [Arena.HALF - 1.0, -1e9, "1", null], "y": [-0.1, 20.1], "z": [99], "yaw": [2e6], "pitch": [1.7, true], "crouch": [1.1, -0.1],
		"sliding": [1, null], "stepOffset": [null, 0.7, "a"], "life": [1.5, "1", null]}
	var sent: Array = [{}, {"type": "unknown"}, {"type": 3}, {"type": "hello"}, {"type": "hello", "version": "x", "name": 5}, {"type": "hello", "version": version(), "name": " 名前\u0001 "}]
	for type: String in ["reload", "unguard"]:
		sent.append_array([{"type": type, "life": 2}, {"type": type}, {"type": type, "life": 1.5}, {"type": type, "life": "2"}])
	for type: String in ["state", "scan", "fire"]:
		var good: Dictionary = {"type": type}.merged(pose)
		if type == "fire":
			good.merge({"viewTime": 12.5, "scoped": false})
		var without: Dictionary = good.duplicate()
		without.erase("stepOffset")
		sent.append_array([good, good.merged({"extra": 1}), without])
		for key: String in broken:
			for value: Variant in broken[key]:
				sent.append(good.merged({key: value}, true))
	for bad: Dictionary in [{"viewTime": -1}, {"viewTime": null}, {"scoped": 1}]:
		sent.append({"type": "fire", "viewTime": 1, "scoped": true}.merged(pose).merged(bad, true))
	return sent.map(func(m: Dictionary) -> Array: return [m, _parsed(Wire.parse_guest(m))])


## 検査を通った知らせを、送る形に戻す。断ったものは null。
static func _parsed(m: Wire.GuestMessage) -> Variant:
	if m == null:
		return null
	match m.type:
		"hello":
			var hello: Dictionary = Wire.hello(m.name)
			hello.version = m.version
			if m.version.is_empty():
				hello.erase("version")
			return hello
		"fire":
			return Wire.fire(m.pose, m.view_time, m.scoped)
		"state", "scan":
			return Wire.with_pose(m.type, m.pose)
	return Wire.with_life(m.type, m.life)


static func _codes() -> Array:
	return ["", "abc234", " ABC-234 ", "ABC23", "ABC2345", "あABC234", "ａｂｃ２３４"].map(func(text: String) -> Array:
		var code: String = Network.normalize_code(text)
		return [text, null if code.is_empty() else code])


# ---- 画面の表示 ----

## 倒した記録(左上)。1手ごとに [経過秒, 倒した人(なければ null), 倒された人, 出ている行]。
static func _kill_log() -> Array:
	var random: SeededRandom = SeededRandom.new(13)
	var fighters: Array[String] = ["自分", "ボット1", "ボット2", "プレイヤー", "名 前"]
	var kill_log: KillLog = KillLog.new()
	var steps: Array = []
	for i: int in 200:
		var dt: float = random.next() * (0.8 if i % 40 < 20 else 10.0) # 続けて倒す所(行数の上限)と、間の空く所(時間で消える)
		kill_log.update(dt)
		var by: String = fighters[floori(random.next() * 5.0)]
		var target: String = fighters[floori(random.next() * 5.0)]
		var kill: bool = random.next() < 0.7
		if kill:
			kill_log.add(by, target)
		steps.append([dt, by if kill else null, target, Array(kill_log.texts())])
	return steps


## 撃たれた向き。1手ごとに [経過秒, 目の位置, 向き, 撃たれた分 [撃った人, 位置, 威力], 出ている分 [向き, 濃さ, 太さ, 真上か真下か, 高い所から = 1・低い所から = -1]]。
static func _hurt_from() -> Array:
	var random: SeededRandom = SeededRandom.new(17)
	var near: Callable = func(v: float, by: float) -> float: return v + (random.next() - 0.5) * by
	var hurt: HurtFrom = HurtFrom.new()
	var steps: Array = []
	for i: int in 400:
		var dt: float = random.next() * 0.25
		var eye: Array = [near.call(0.0, 40.0), random.next() * 8.0, near.call(0.0, 40.0)]
		var yaw: float = near.call(0.0, 14.0)
		var hits: Array = []
		while random.next() < 0.4:
			hits.append([1 + floori(random.next() * 4.0), [near.call(eye[0], 1.0), near.call(eye[1], 3.0), near.call(eye[2], 1.0)] if random.next() < 0.3
				else [near.call(0.0, 40.0), random.next() * 8.0, near.call(0.0, 40.0)], 1 + floori(random.next() * 90.0)])
		for hit: Array in hits:
			hurt.add(hit[0], PackedFloat64Array(hit[1]), hit[2])
		hurt.update(PackedFloat64Array(eye), yaw, dt)
		steps.append([dt, eye, yaw, hits, hurt.marks.values().map(func(m: HurtFrom.Mark) -> Array: return [m.angle, m.opacity, m.width, int(m.here), m.rise])])
	hurt.free()
	return steps


## 能力のアイコン。1手ごとに [能力, 生きているか, 待ち時間, 効果の残り, 状態, 縁の割合, 秒数, 使える回数(なければ -1), 使えるようになった瞬間か]。
static func _abilities() -> Array:
	var random: SeededRandom = SeededRandom.new(19)
	var before: Dictionary[String, Ability] = {}
	var steps: Array = []
	for i: int in 300:
		var name: String = "scan" if random.next() < 0.5 else "blink"
		var alive: bool = random.next() < 0.8
		var wait: float = 0.0 if random.next() < 0.4 else random.next() * (Rules.SCAN_INTERVAL if name == "scan" else Rules.BLINK_INTERVAL)
		var effect: float = random.next() * Rules.SCAN_SHOW_TIME if name == "scan" and random.next() < 0.4 else 0.0
		var now: Ability = Ability.scan(alive, wait, effect) if name == "scan" else Ability.blink(alive, wait)
		steps.append([name, alive, wait, effect, (Ability.State.find_key(now.state) as String).to_lower(), now.fill, now.seconds, now.uses, Ability.became_ready(before.get(name), now)])
		before[name] = now
	return steps


## 画面に出す、ほかの人の位置の補間。
static func _interpolation() -> Array:
	var random: SeededRandom = SeededRandom.new(9)
	var buffer: SnapshotBuffer = SnapshotBuffer.new()
	var made: Array = []
	for i: int in 90:
		var snapshot: Snapshot = Snapshot.new()
		var time: float = i / 30.0
		var now: float = time + 5.0 + random.next() * 0.03
		var p: Snapshot.PlayerView = Snapshot.PlayerView.new()
		p.id = 1
		p.life = 1 if i < 60 else 2
		p.x = sin(time)
		p.y = fmod(time, 1.0)
		p.z = time
		p.yaw = time * 4.0
		p.pitch = cos(time)
		p.crouch = fmod(time, 1.0)
		snapshot.time = time
		snapshot.players.append(p)
		buffer.push(snapshot, now)
		var at: float = now + 0.01
		var shown: Snapshot.PlayerView = buffer.sample(at)[0]
		made.append({"time": time, "now": now, "at": at, "player": [p.life, p.x, p.y, p.z, p.yaw, p.pitch, p.crouch],
			"view": buffer.view_time(at), "shown": [shown.x, shown.y, shown.z, shown.yaw, shown.pitch, shown.crouch]})
	return made


# ---- ボットの道 ----

static func _paths() -> Array:
	var points: Array = _waypoints()
	var made: Array = range(points.size()).map(func(i: int) -> Dictionary:
		var a: Array = points[i]
		var b: Array = points[(i * 17 + 5) % points.size()]
		return _path([a[0], a[2], a[1]], [b[0], b[2], b[1]]))
	made.append(_path([-18, 0, -18], [0, 1.7, -10]))
	return made


static func _path(from: Array, to: Array) -> Dictionary:
	return {"from": from, "to": to, "path": Nav.find_path(from[0], from[1], from[2], to[0], to[1], to[2]).map(func(p: Nav.PathPoint) -> Array: return [p.x, p.y, p.z, int(p.jump)])}

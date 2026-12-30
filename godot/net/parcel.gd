class_name Parcel
extends RefCounted
## 部屋の親から配る知らせを、1回に送れる大きさに収める。分身が増えると試合のようすが大きくなり、そのままでは送れない。
## 圧縮したものを読めるのは Godot 版の参加者だけ。JS 版の参加者には、収まる数の人だけを、近い順に見せる。

## 1回に送れるバイト数。PeerJS は 16300 バイト以上を送ろうとすると失敗し、js/net/peer.js がその接続を切る
const LIMIT: int = 16000
## これより大きければ圧縮する。小さければ、読むのも送るのも軽いそのままの形にする
const PACK_FROM: int = 4000
## 圧縮を解いた後の大きさの上限。壊れた知らせでメモリを使い切らないようにする
const LARGEST: int = 1 << 20
const MODE: FileAccess.CompressionMode = FileAccess.COMPRESSION_DEFLATE


static func size_of(message: Dictionary) -> int:
	return JSON.stringify(message).to_utf8_buffer().size()


## message のうち key の中身だけを圧縮する。ほかの欄は、送る側(js/net/peer.js)が混んでいるときに捨ててよいかを見るので、そのまま残す。
static func pack(message: Dictionary, key: String) -> Dictionary:
	if size_of(message) <= PACK_FROM:
		return message
	var small: Dictionary = message.duplicate()
	small.erase(key)
	small.packed = Marshalls.raw_to_base64(JSON.stringify({key: message[key]}).to_utf8_buffer().compress(MODE))
	return small


## 圧縮してあれば元の形に戻す。壊れていれば、中身の欄がないままになり、読む側が捨てる。
static func unpack(message: Dictionary) -> Dictionary:
	if not message.get("packed") is String:
		return message
	var json: JSON = JSON.new()
	var raw: PackedByteArray = Marshalls.base64_to_raw(message.packed)
	if raw.is_empty() or json.parse(raw.decompress_dynamic(LARGEST, MODE).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return message
	return message.merged(json.data)


## 試合のようす(message.snapshot)を、id の人に1回で送れる形にする。packs は、圧縮したものを読める人か。
## どうしても収まらなければ、遠くの分身から除く。人とボットの本人は必ず入れる。
static func fit(message: Dictionary, snapshot: Snapshot, id: int, packs: bool) -> Dictionary:
	var made: Dictionary = pack(message, "snapshot") if packs else message
	var size: int = size_of(made)
	if size <= LIMIT:
		return made
	var me: Snapshot.PlayerView = snapshot.find(id)
	var order: Array[Snapshot.PlayerView] = snapshot.players.duplicate()
	order.sort_custom(func(a: Snapshot.PlayerView, b: Snapshot.PlayerView) -> bool: return _far_from(me, a) < _far_from(me, b))
	var cut: Snapshot = Snapshot.new()
	cut.time = snapshot.time
	while size > LIMIT and order.size() > 1:
		order.resize(clampi(floori(order.size() * 0.97 * LIMIT / size), 1, order.size() - 1))
		cut.players = order
		made = message.merged({"snapshot": Wire.from_snapshot(cut)}, true)
		if packs:
			made = pack(made, "snapshot")
		size = size_of(made)
	return made


## 本人どうしは分身より先に並べる。
static func _far_from(me: Snapshot.PlayerView, p: Snapshot.PlayerView) -> float:
	return -1.0 if p.owner == 0 else Vector3(p.x - me.x, p.y - me.y, p.z - me.z).length()

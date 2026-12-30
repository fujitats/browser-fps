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


var _snapshot: Snapshot
## 1人分ずつの JSON と、そのバイト数。何人に送っても、作るのは1回だけにする
var _rows: PackedStringArray = PackedStringArray()
var _sizes: PackedInt32Array = PackedInt32Array()
## 全員を入れた形。[圧縮したか] ごとに1回だけ作る
var _whole: Dictionary[bool, String] = {}


func _init(snapshot: Snapshot) -> void:
	_snapshot = snapshot
	for p: Snapshot.PlayerView in snapshot.players:
		var row: String = JSON.stringify(Wire.from_player(p))
		_rows.append(row)
		_sizes.append(row.to_utf8_buffer().size() + 1) # 1 は区切りのカンマの分


## 試合のようすを message に足して、id の人に1回で送れる JSON にする。packs は、圧縮したものを読める人か。
## 収まらなければ、遠くの分身から除く。人とボットの本人は必ず入れる。
func fit(message: Dictionary, id: int, packs: bool) -> String:
	var shell: String = JSON.stringify(message).trim_suffix("}")
	if not _whole.has(packs):
		_whole[packs] = _inside(_rows, packs)
	var made: String = "%s,%s}" % [shell, _whole[packs]]
	var size: int = made.to_utf8_buffer().size()
	if size <= LIMIT:
		return made
	var order: PackedInt64Array = _nearest_first(id)
	var room: int = LIMIT - ("%s,%s}" % [shell, _inside(PackedStringArray(), false)]).to_utf8_buffer().size()
	var most: int = _fewer(order.size(), size) if packs else order.size()
	while size > LIMIT and most > 0:
		var rows: PackedStringArray = PackedStringArray()
		var used: int = 0
		for key: int in order.slice(0, most):
			var i: int = key & 0xffff
			used += _sizes[i]
			if not packs and used > room:
				break
			rows.append(_rows[i])
		made = "%s,%s}" % [shell, _inside(rows, packs)]
		size = made.to_utf8_buffer().size()
		most = _fewer(most, size)
	return made


## size バイトになった count 人を、何人に減らせば収まりそうか。圧縮した大きさは、作ってみないと分からない。
func _fewer(count: int, size: int) -> int:
	return mini(count - 1, floori(count * 0.97 * LIMIT / size))


func _inside(rows: PackedStringArray, packs: bool) -> String:
	var body: String = '"snapshot":{"time":%s,"players":[%s]}' % [JSON.stringify(_snapshot.time), ",".join(rows)]
	if packs and body.length() > PACK_FROM:
		return '"packed":"%s"' % _squeeze("{%s}" % body)
	return body


## 本人どうしを先に、そのあと分身を近い順に並べた、_rows の番号。並べ替えを軽くするため、距離(mm)と番号を1つの整数にする。
func _nearest_first(id: int) -> PackedInt64Array:
	var me: Snapshot.PlayerView = _snapshot.find(id)
	var keys: PackedInt64Array = PackedInt64Array()
	for i: int in _snapshot.players.size():
		var p: Snapshot.PlayerView = _snapshot.players[i]
		var far: float = 0.0 if p.owner == 0 else 1.0 + Vector3(p.x - me.x, p.y - me.y, p.z - me.z).length()
		keys.append(roundi(far * 1000.0) << 16 | i)
	keys.sort()
	return keys


static func size_of(message: Dictionary) -> int:
	return JSON.stringify(message).to_utf8_buffer().size()


static func _squeeze(json: String) -> String:
	return Marshalls.raw_to_base64(json.to_utf8_buffer().compress(MODE))


## message のうち key の中身だけを圧縮する。ほかの欄は、送る側(js/net/peer.js)が混んでいるときに捨ててよいかを見るので、そのまま残す。
static func pack(message: Dictionary, key: String) -> Dictionary:
	var inside: String = JSON.stringify({key: message[key]})
	if inside.length() <= PACK_FROM:
		return message
	var small: Dictionary = message.duplicate()
	small.erase(key)
	small.packed = _squeeze(inside)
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

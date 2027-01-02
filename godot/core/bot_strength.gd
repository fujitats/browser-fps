class_name BotStrength
extends RefCounted
## ボットの強さと、その数値。強さで変わる数値を知っているのは、このファイルだけ。
## 「中」の撃ち方(狙い・反応・撃つ割合)は正解の記録(tests/golden/golden.json)に入っている。食い違うと tests/unit/test_golden.gd が止める。

enum Level { WEAK, NORMAL, STRONG }

const DEFAULT: Level = Level.NORMAL

## 狙いのぶれの幅(ラジアン)。横は左右にこの角度まで、縦は上下にその半分まで
var aim_error: float
## 相手を見つけてから撃ち始めるまでの秒
var reaction: float

# ここから下は、使える場面にいる間、1秒あたり何回使おうとするか。間隔はばらつく。待ち時間などの決まりは人と同じ
## 通常の射撃
var fire_rate: float
## 残りの弾をまとめて撃つ一発(人の右クリック中の射撃)
var full_shot_rate: float
var blink_rate: float
var dash_rate: float
var slide_rate: float
var scan_rate: float
var shield_rate: float

static var _table: Dictionary[Level, BotStrength] = {
	#                               狙い   反応  射撃  一発  ブリンク ダッシュ スライディング サーチ シールド
	Level.WEAK: BotStrength.new(0.12, 1.0, 1.8, 0.05, 0.08, 0.15, 0.1, 0.02, 0.15),
	Level.NORMAL: BotStrength.new(0.07, 0.5, 3.0, 0.2, 0.25, 0.5, 0.35, 0.06, 0.6),
	Level.STRONG: BotStrength.new(0.045, 0.25, 4.5, 0.6, 1.0, 1.2, 2.0, 0.2, 2.0),
}


func _init(p_aim_error: float, p_reaction: float, p_fire_rate: float, p_full_shot_rate: float,
		p_blink_rate: float, p_dash_rate: float, p_slide_rate: float, p_scan_rate: float, p_shield_rate: float) -> void:
	aim_error = p_aim_error
	reaction = p_reaction
	fire_rate = p_fire_rate
	full_shot_rate = p_full_shot_rate
	blink_rate = p_blink_rate
	dash_rate = p_dash_rate
	slide_rate = p_slide_rate
	scan_rate = p_scan_rate
	shield_rate = p_shield_rate


static func of(level: Level) -> BotStrength:
	return _table[level]


## 中。試合の設定によらず、分身はいつもこの強さにする。
static func medium() -> BotStrength:
	return of(Level.NORMAL)

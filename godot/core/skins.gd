class_name Skins
extends RefCounted
## キャラクターのスキンの一覧。見た目だけのもので、体の大きさ・当たり判定・銃の性能は、どのスキンでも同じ。
## 試合と通信では、この並びの番号を使う。数を変えると Wire.VERSION も変わる。数を変えずに並びだけを変えたら、net/marks/ に印を足す。
## 絵は view/skin_art.gd、銃の形は view/gun_art.gd が持つ。

## 保存するときの名前。絵のファイルの名前でもある
const KEYS: Array[String] = ["plain", "black_cat", "panda", "shark", "owl", "one_eye", "skeleton", "mummy", "ninja", "astronaut", "explorer"]
## いつもの姿。胴の色は、試合に入った順に決まる
const PLAIN: int = 0
## 同じスキンの人を見分けるための色違いの数。0 はもとの色。1人に1つ割り当てるので、部屋の全員が同じスキンでも足りる。色は view/skin_tint.gd が決める
const TINTS: int = Rules.MAX_HUMANS + 1


static func has(number: int) -> bool:
	return number >= 0 and number < KEYS.size()


## skin を着る人の色違いの番号。used は、同じスキンのほかの人が使っている番号。先に着た人の色は変えず、空いている小さい番号を選ぶ。
## いつもの姿のもとの色(0)はボットのものなので、人は 1 から使う。
static func free_tint(skin: int, used: Array[int]) -> int:
	for tint: int in range(1 if skin == PLAIN else 0, TINTS):
		if not used.has(tint):
			return tint
	return TINTS - 1


## 知らない名前なら、いつもの姿。
static func from_key(key: String) -> int:
	return maxi(PLAIN, KEYS.find(key))

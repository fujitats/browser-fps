class_name Skins
extends RefCounted
## キャラクターのスキンの一覧。見た目だけのもので、体の大きさ・当たり判定・銃の性能は、どのスキンでも同じ。
## 試合と通信では、この並びの番号を使う。COUNT を変えると Wire.VERSION も変わる。数を変えずに並びだけを変えたら、Wire.VERSION の印も手で変える。
## 絵は view/skin_art.gd、銃の形は view/gun_art.gd が持つ。

## 保存するときの名前。絵のファイルの名前でもある
const KEYS: Array[String] = ["plain", "black_cat", "panda", "shark", "owl", "one_eye", "skeleton", "mummy", "ninja", "astronaut", "explorer"]
## KEYS の数。Wire.VERSION に入れるため、定数の式で書く。合っているかはテストが見る
const COUNT: int = 11
## いつもの姿。胴の色は、試合に入った順に決まる
const PLAIN: int = 0


static func has(number: int) -> bool:
	return number >= 0 and number < KEYS.size()


## 知らない名前なら、いつもの姿。
static func from_key(key: String) -> int:
	return maxi(PLAIN, KEYS.find(key))


## ボットに着せる順番。いつもの姿は入れない。試合の流れを決める乱数とは別のもので混ぜる。
static func shuffled() -> Array[int]:
	var order: Array[int] = []
	order.assign(range(PLAIN + 1, KEYS.size()))
	order.shuffle()
	return order

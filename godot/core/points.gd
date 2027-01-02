class_name Points
extends RefCounted
## ポイントの決まり。小数の誤差が出ないよう、0.1 点を 1 とした整数で持ち、画面に出すときだけ小数にする。
## ポイントそのものは覚えず、いつも数えた数から求める。

## 本人(人かボット)を倒した
const KILL: int = 10
## 敵の分身を倒した。自分の分身を倒しても増えない
const CLONE_KILL: int = 1
## 懸賞金がかかった人(Bounty)を倒したとき、KILL に加わる分
const BOUNTY: int = 5
## 倒された
const DEATH: int = -5


static func of(kills: int, deaths: int, clone_kills: int, bounties: int) -> int:
	return kills * KILL + deaths * DEATH + clone_kills * CLONE_KILL + bounties * BOUNTY


## 小数1桁の文字。
static func text(points: int) -> String:
	return "%.1f" % (points / 10.0)

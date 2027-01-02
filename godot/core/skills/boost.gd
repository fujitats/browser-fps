class_name Boost
extends RefCounted
## スピードの決まり。短い間、歩き・ダッシュ・しゃがみ歩きが速くなる。撃っても終わらない。

static var TIME: float = 5.0
static var INTERVAL: float = 14.0
## 速さの倍率。走りでも、ほかの人の画面でブリンクと聞き違えない速さ(Soundscape の 16m/秒)に収める
static var SPEED: float = 1.35

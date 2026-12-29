class_name RandomSource
extends RefCounted
## 0 以上 1 未満の乱数。テストでは決まった列を返すものに差し替える。


func next() -> float:
	return randi() / 4294967296.0 # randf() は 1.0 も返すので使わない

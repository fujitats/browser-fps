class_name SeededRandom
extends RandomSource
## 種で決まる乱数(mulberry32)。tools/golden.mjs の seeded() と同じ列になる。

const MASK: int = 0xffffffff

var _state: int


func _init(p_seed: int) -> void:
	_state = p_seed & MASK


func next() -> float:
	_state = (_state + 0x6d2b79f5) & MASK
	var a: int = _state
	var t: int = ((a ^ (a >> 15)) * (a | 1)) & MASK
	t = (t ^ (t + (((t ^ (t >> 7)) * (t | 61)) & MASK))) & MASK
	return ((t ^ (t >> 14)) & MASK) / 4294967296.0

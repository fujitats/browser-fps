class_name SoundSection
extends VBoxContainer
## 設定の「音」。

signal volume_changed(kind: Settings.Volume, value: int)
## つまみを離して、音量を決めたとき
signal volume_chosen


## 音量のつまみ1本。
class Bar extends RefCounted:
	var kind: Settings.Volume
	var bar: HSlider
	var number: Label


var _sliders: Array[Bar] = []


func _init() -> void:
	for item: Control in [MenuParts.make_heading("音"), _volume("全体の音量", Settings.Volume.MASTER), _volume("効果音", Settings.Volume.EFFECTS)]:
		add_child(item)


func show_volume(volumes: Dictionary[Settings.Volume, int]) -> void:
	for slider: Bar in _sliders:
		slider.bar.set_value_no_signal(volumes[slider.kind])
		slider.number.text = str(volumes[slider.kind])


func _volume(text: String, kind: Settings.Volume) -> HBoxContainer:
	var slider: Bar = Bar.new()
	slider.kind = kind
	slider.bar = MenuParts.make_bar()
	slider.number = MenuParts.make_number()
	_sliders.append(slider)
	slider.bar.step = 5.0
	slider.bar.value_changed.connect(func(value: float) -> void: volume_changed.emit(kind, int(value)))
	slider.bar.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			volume_chosen.emit())
	return MenuParts.make_row([MenuParts.make_caption(text), slider.bar, slider.number])

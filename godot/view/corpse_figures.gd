class_name CorpseFigures
extends Node3D
## その場に残っている体の全部の見た目。届いた試合のようすと、吸収の知らせに合わせて、出す・動かす・消す。

## 自分が倒れている間だけ、視点からこの距離(m)より近い体は描かない。視点が自分の体の中に入るため
const HIDE_WITHIN: float = 1.3

var _shown: Dictionary[int, CorpseFigure] = {}
## 吸い込まれている体と、吸った人の番号
var _sucked: Dictionary[CorpseFigure, int] = {}
## 吸収された体。映すようすは少し過去のものなので、そこにまだ残っていても出さない
var _gone: Dictionary[int, bool] = {}


## eye は視点、fallen は自分が倒れているか。
func show_all(corpses: Array[Snapshot.CorpseView], eye: Vector3, fallen: bool) -> void:
	var missing: Array[int] = _shown.keys()
	for c: Snapshot.CorpseView in corpses:
		if _gone.has(c.id):
			continue
		missing.erase(c.id)
		if not _shown.has(c.id):
			_shown[c.id] = CorpseFigure.new(c)
			add_child(_shown[c.id])
		_shown[c.id].show_state(c)
		_shown[c.id].visible = not (fallen and _shown[c.id].position.distance_to(eye) < HIDE_WITHIN)
	for id: int in missing:
		_shown[id].queue_free()
		_shown.erase(id)


func absorb(e: GameEvent) -> void:
	_gone[e.corpse] = true
	if not _shown.has(e.corpse):
		return
	var view: CorpseFigure = _shown[e.corpse]
	_shown.erase(e.corpse)
	view.visible = true
	view.suck()
	_sucked[view] = e.by


## where は、番号の人の体の真ん中を返す。映っていなければ null。
func advance(dt: float, where: Callable) -> void:
	for view: CorpseFigure in _sucked.keys():
		var to: Variant = where.call(_sucked[view])
		if not view.advance(dt, to if to != null else view.position):
			_sucked.erase(view)
			view.queue_free()


func clear() -> void:
	for view: CorpseFigure in _shown.values() + _sucked.keys():
		view.queue_free()
	_shown.clear()
	_sucked.clear()
	_gone.clear()

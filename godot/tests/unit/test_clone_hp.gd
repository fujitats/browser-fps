extends GutTest
## 分身の体力の上限は、本人の半分。影の色は test_clone_ghost.gd にある。

var _world: GameWorld
var _me: Fighter
var _foe: Fighter
var _clone: Fighter


func before_each() -> void:
	_world = GameWorld.new(SeededRandom.new(5))
	_me = _world.add("自分")
	_foe = _world.add("相手")
	_world._damage(_foe, _me, false, Rules.MAX_HP)
	_world.update(1.0 / 60.0)
	_clone = _world.clones_of(_me.id)[0]


func after_each() -> void:
	Tuning.apply({})


func test_分身は体力50で出て_本人は100で復活する() -> void:
	assert_eq([_clone.hp, _clone.max_hp()], [50, 50])
	_world.respawn(_me.id, _me.life)
	assert_eq([_me.hp, _me.max_hp()], [100, 100])


func test_分身は_胴に2発か_頭に1発で倒れる() -> void:
	_world._damage(_foe, _clone, false, Rules.BODY_DAMAGE)
	assert_eq([_clone.hp, _clone.alive], [25, true])
	_world._damage(_foe, _clone, false, Rules.BODY_DAMAGE)
	assert_false(_clone.alive)
	before_each()
	_world._damage(_foe, _clone, true, Rules.HEAD_DAMAGE)
	assert_false(_clone.alive)


func test_試合中に体力の上限を変えても_分身は本人の半分で_割合を保つ() -> void:
	_clone.hp = 25
	_foe.hp = 50
	for row: Array in [[300, 75, 150], [100, 25, 50], [1, 1, 1]]: # [本人の上限, 分身の体力, 相手の体力]
		Tuning.apply({"Rules.MAX_HP": row[0]})
		_world.fit_rules()
		assert_eq([_clone.hp, _foe.hp], [row[1], row[2]], "上限 %d" % row[0])
	assert_eq(Clone.max_hp(), 1, "0 にはならない")


func test_前の版の人とは_部屋が分かれる() -> void:
	assert_has(WireVersion.marks(), "clonehp")

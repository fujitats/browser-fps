extends GutTest
## 開いている部屋の一覧に、出る・消える・選んで入れるを、通信を偽物に差し替えて確かめる。

const DT: float = 1.0 / 60.0

var _rooms: Dictionary
var _hosts: Array[HostSession]
var _list: RoomList


func before_each() -> void:
	_rooms = {}
	_hosts = []
	_list = null


func after_each() -> void:
	for network: FakeNetwork in _rooms.values():
		network._links.clear() # 互いに持ち合っているので、放すと消える
	_rooms.clear()
	Arena.use(Arena.FIRST)


func _host(name: String, code: String, listed: bool = true, board_full: bool = false) -> HostSession:
	var network: FakeNetwork = FakeNetwork.new(_rooms)
	network.own_code = code
	network.board_full = board_full
	var session: HostSession = HostSession.new(name, 0, network, SeededRandom.new(1))
	session.listed = listed
	session.open()
	session.wait(DT)
	_hosts.append(session)
	return session


func _watch() -> void:
	_list = RoomList.new(FakeNetwork.new(_rooms))


func _run(seconds: float) -> void:
	for i: int in ceili(seconds / DT):
		for session: HostSession in _hosts:
			session.tick(DT)
		if _list != null:
			_list.update(DT)


func _names() -> Array:
	return _list.cards.values().map(func(card: RoomCard) -> String: return card.name)


func _enter(code: String) -> GuestSession:
	var guest: GuestSession = GuestSession.new("参加者", code, FakeNetwork.new(_rooms))
	guest.open()
	for i: int in 4:
		guest.wait(DT)
		_run(DT)
	return guest


func _card(more: Dictionary = {}) -> Dictionary:
	return Wire.card("ABC234", "親", 1, 1, RoundClock.new()).merged(more, true)


func test_作った部屋が_中身と一緒に一覧に出る() -> void:
	_host("あおい", "AAAAAA")
	_watch()
	_run(0.1)
	assert_eq(_names(), ["あおい"])
	var card: RoomCard = _list.cards.values()[0]
	assert_eq([card.code, card.humans, card.max_humans, card.map, card.resting], ["AAAAAA", 1, Rules.MAX_HUMANS, Arena.FIRST, false])
	assert_almost_eq(card.left, RoundClock.PLAY_SECONDS, 0.5)
	assert_true(card.can_enter())


func test_見ている間に_開いた部屋が出て_閉じた部屋は消える() -> void:
	_watch()
	_run(0.1)
	assert_eq(_names(), [])
	assert_false(_list.searching, "探し終えた")
	var first: HostSession = _host("あおい", "AAAAAA")
	_host("みどり", "BBBBBB")
	_run(0.1)
	assert_eq(_names(), ["あおい", "みどり"])
	_hosts.erase(first)
	first.leave()
	_run(0.1)
	assert_eq(_names(), ["みどり"])


func test_返事のなくなった部屋は_しばらくすると消える() -> void:
	_host("あおい", "AAAAAA")
	_watch()
	_run(0.1)
	_hosts.clear() # 部屋を作った人の画面が固まった
	_run(RoomList.SILENT_LIMIT - 1.0)
	assert_eq(_names(), ["あおい"])
	_run(2.0)
	assert_eq(_names(), [])


func test_一覧に出さない部屋は出ず_招待コードでは入れる() -> void:
	_host("ひみつ", "AAAAAA", false)
	_watch()
	_run(3.0)
	assert_eq(_names(), [])
	assert_ne(_enter("AAAAAA").my_id, 0)


func test_人数と残り時間が自動で新しくなり_満員になると入れない() -> void:
	_host("あおい", "AAAAAA")
	_watch()
	_run(0.1)
	for i: int in Rules.MAX_HUMANS - 1:
		_enter("AAAAAA")
		var card: RoomCard = _list.cards.values()[0]
		assert_eq(card.humans, i + 2, "人が入ると、すぐに変わる")
		assert_eq(card.can_enter(), i + 2 < Rules.MAX_HUMANS)
	var before: float = _list.cards.values()[0].left
	_run(3.0)
	assert_almost_eq(_list.cards.values()[0].left as float, before - 3.0, 0.3)


func test_一覧の場所が空いていなければ_出せていないと知らせる() -> void:
	var host: HostSession = _host("あおい", "AAAAAA", true, true)
	watch_signals(host)
	_run(0.1)
	assert_signal_emitted_with_parameters(host, "listing_changed", [false])


func test_壊れた知らせは一覧に出さない() -> void:
	assert_not_null(Wire.to_card(_card()))
	for broken: Dictionary in [{}, {"type": "hello"}, _card({"code": "ABC"}), _card({"code": 5}), _card({"name": null}), _card({"version": 1}),
			_card({"humans": 0}), _card({"humans": "1"}), _card({"max": INF}), _card({"map": -1}), _card({"left": NAN}), _card({"resting": 1}),
			_card({"humans": 1.5}), _card({"max": 4.5}), _card({"map": 1.5}), _card({"humans": 5}), _card({"humans": 4, "max": 99}), _card({"max": 3}),
			_card({"map": Arena.COUNT + 1}), _card({"version": "別の版", "humans": 9, "max": 8})]:
		assert_null(Wire.to_card(broken), str(broken))
	assert_eq(Wire.to_card(_card({"name": "あ".repeat(50)})).name.length(), PlayerName.MAX_LENGTH)


func test_版が違う部屋は_上限やマップが違っていても_選べない部屋として出す() -> void:
	var card: RoomCard = Wire.to_card(_card({"version": "別の版", "humans": 5, "max": 8, "map": 99}))
	assert_eq([card.humans, card.max_humans, card.can_enter()], [5, 8, false])


# ---- 画面 ----

func _main() -> Main:
	var main: Main = (load("res://main.tscn") as PackedScene).instantiate()
	main.make_network = func() -> Network: return FakeNetwork.new(_rooms)
	add_child_autofree(main)
	main.set_physics_process(false) # 時間はテストが進める
	return main


func _step(main: Main, frames: int) -> void:
	for i: int in frames:
		_run(DT)
		main._physics_process(DT)


func _row(main: Main, title: String) -> RoomBrowser.Row:
	for row: RoomBrowser.Row in main.browser._rows.values():
		if row.title.words() == title:
			return row
	return null


func test_一覧から選ぶと_招待なしで入れる() -> void:
	var host: HostSession = _host("あおい", "AAAAAA")
	_host("みどり", "BBBBBB")
	var main: Main = _main()
	main.menu.online._browse.pressed.emit()
	assert_eq(main.browser._message.text, "部屋を探しています…")
	_step(main, 3)
	assert_eq(main.browser._rows.size(), 2)
	assert_false(main.browser._message.visible)
	var row: RoomBrowser.Row = _row(main, "あおい の部屋")
	assert_eq([row.enter.text, row.enter.disabled, row.count.text], ["入る", false, "1 / 4人"])
	assert_true(row.detail.text.begins_with("屋上の町　残り "), row.detail.text)
	row.enter.pressed.emit()
	assert_false(main.browser.visible)
	await wait_process_frames(4)
	_step(main, 5)
	assert_not_null(main.play)
	assert_eq(main.play.session.code, "AAAAAA")
	assert_eq(host._world.human_count(), 2)
	assert_false(main.menu.invite._listing.visible, "参加者には、一覧に出ているかを出さない")
	main.leave()


func test_満員の部屋と_版が違う部屋は_選べない() -> void:
	var main: Main = _main()
	main._open_browser()
	main._rooms.cards = {1: Wire.to_card(_card({"name": "満員", "humans": 4})), 2: Wire.to_card(_card({"name": "別の版", "version": "古い版"}))}
	main.browser.show_list(main._rooms)
	var full: RoomBrowser.Row = _row(main, "満員 の部屋")
	assert_eq([full.enter.text, full.enter.disabled], ["満員", true])
	var other: RoomBrowser.Row = _row(main, "別の版 の部屋")
	assert_eq([other.enter.text, other.enter.disabled], ["入れません", true])
	assert_string_contains(other.detail.text, "再読み込み")
	assert_eq(main.browser._first(), main.browser._close, "キーボードでも、入れない部屋は飛ばす")


func test_部屋がなければ_ないと分かり_閉じると探すのをやめる() -> void:
	var main: Main = _main()
	main._open_browser()
	_step(main, 2)
	assert_string_starts_with(main.browser._message.text, "今、開いている部屋はありません。")
	main.browser.close()
	assert_null(main._rooms)
	assert_true(main.menu.visible)


func test_つながらないときは理由を出し_自動でやり直す() -> void:
	var main: Main = _main()
	main._open_browser()
	main._rooms._network.failed.emit("つながりません。")
	main.browser.show_list(main._rooms)
	assert_eq(main.browser._message.text, "つながりません。")
	_host("あおい", "AAAAAA")
	_step(main, 2)
	assert_eq(main.browser._rows.size(), 1)
	assert_false(main.browser._message.visible)


func test_部屋はあるのにつながらないときは_そう知らせる() -> void:
	var main: Main = _main()
	main._open_browser()
	var network: FakeNetwork = main._rooms._network
	network.missed = 1
	_step(main, 2)
	assert_string_starts_with(main.browser._message.text, "部屋はありますが、この回線からはつながりません。")
	_host("あおい", "AAAAAA")
	_step(main, 2)
	assert_eq(main.browser._rows.size(), 1)
	assert_string_starts_with(main.browser._message.text, "ほかにも部屋はありますが、")
	network.missed = 0
	_step(main, 2)
	assert_false(main.browser._message.visible)


func test_知らない人とつながることを_押す前に知らせる() -> void:
	var main: Main = _main()
	await wait_process_frames(2)
	for note: String in [OnlineSection.BROWSE_NOTE, OnlineSection.LISTED_NOTE]:
		assert_string_contains(note, "IP アドレス")
		var shown: Array = main.menu.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text == note and l.is_visible_in_tree())
		assert_eq(shown.size(), 1, note)
	assert_string_contains(OnlineSection.LISTED_NOTE, "誰でも入れ")


func test_作る部屋は初めは一覧に出し_外すと招待だけになる() -> void:
	var main: Main = _main()
	assert_true(main.menu.online.listed)
	for listed: bool in [true, false]:
		main.menu.online._listed.button_pressed = listed
		main.create_room()
		await wait_process_frames(4)
		for i: int in 3:
			main._physics_process(DT)
		_watch()
		_list.update(DT)
		assert_eq(_list.cards.size(), int(listed))
		assert_true(main.menu.invite._listing.is_visible_in_tree())
		assert_string_contains(main.menu.invite._listing.text, "誰でも入れます" if listed else "招待した人だけ")
		main.leave()

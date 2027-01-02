class_name Browser
extends RefCounted
## Web で動いているときだけ要る、ブラウザへの頼みごと。ほかの環境では何もしない。


## 返事が届くまで、受け取る関数が消えないように持っておく
static var _copied: JavaScriptObject = null


## 試合中かを伝える。試合中に Ctrl を押したままタブが閉じられそうになったら、ブラウザが確かめる。
## 受け取る側は export_presets.cfg の head_include にある。
static func set_playing(playing: bool) -> void:
	_run("window.__playing = %s" % ("true" if playing else "false"))


## 部屋や試合の用意をしている間かを伝える。用意の途中で別のタブに移っても、部屋ができて一覧に出るように、裏でも進める。
## 受け取る側は godot/web/background.js。
static func set_preparing(preparing: bool) -> void:
	_run("window.__preparing = %s" % ("true" if preparing else "false"))


## 全画面の間、対応しているブラウザでは Ctrl+W(前進しながらしゃがむ)をゲームに渡してもらう。
static func keep_keys() -> void:
	_run("navigator.keyboard?.lock?.(['KeyW', 'Escape'])?.catch?.(() => {})")


## 招待URL(?room=…)で開かれたときの、招待コードの欄。招待でなければ空。
static func invited_code() -> String:
	return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('room') ?? ''", true)) if OS.has_feature("web") else ""


## 開発とテストのための、ラウンドの長さ(秒)。アドレスの ?round=20 か、手元で起動するときの -- --round=20 で決める。なければ 0。
static func round_seconds() -> float:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('round') ?? ''", true)).to_float()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--round="):
			return arg.trim_prefix("--round=").to_float()
	return 0.0


## 開発者向けの画面を使えるようにするか。アドレスの ?debug=1 か、手元で起動するときの -- --debug=1 で決める。
static func debugging() -> bool:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('debug') ?? ''", true)) == "1"
	return OS.get_cmdline_user_args().has("--debug=1")


## 開発者向け。アドレスの ?map=番号 で決めた、最初のマップの番号。なければ空。
static func first_map() -> String:
	return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('map') ?? ''", true)) if OS.has_feature("web") else ""


## 今開いているページに招待コードを付けた、相手に送るアドレス。
static func invite_url(code: String) -> String:
	if not OS.has_feature("web"):
		return ""
	return str(JavaScriptBridge.eval("(() => { const url = new URL(location.href); url.search = url.hash = ''; url.searchParams.set('room', '%s'); return url.href; })()" % code, true))


## 文字をコピーする。できたかどうかを、後で done(bool) に知らせる。
static func copy(text: String, done: Callable) -> void:
	if not OS.has_feature("web"):
		DisplayServer.clipboard_set(text)
		done.call(true)
		return
	_copied = JavaScriptBridge.create_callback(func(args: Array) -> void: done.call(args[0]))
	JavaScriptBridge.get_interface("window").__copied = _copied
	_run("(async () => { try { await navigator.clipboard.writeText(%s); __copied(true); } catch { __copied(false); } })()" % JSON.stringify(text))


static func _run(code: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval(code, true)

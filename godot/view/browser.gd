class_name Browser
extends RefCounted
## Web で動いているときだけ要る、ブラウザへの頼みごと。ほかの環境では何もしない。


## 試合中かを伝える。試合中に Ctrl を押したままタブが閉じられそうになったら、ブラウザが確かめる。
## 受け取る側は export_presets.cfg の head_include にある。
static func set_playing(playing: bool) -> void:
	_run("window.__playing = %s" % ("true" if playing else "false"))


## 全画面の間、対応しているブラウザでは Ctrl+W(前進しながらしゃがむ)をゲームに渡してもらう。
static func keep_keys() -> void:
	_run("navigator.keyboard?.lock?.(['KeyW', 'Escape'])?.catch?.(() => {})")


static func _run(code: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval(code, true)

class_name HelpPage
extends VBoxContainer
## 操作方法。操作を足したら、ここの一覧にも足す。

## 操作の一覧。[すること, キー…, 説明]。「~」で始まるものは、キーではなくつなぎの言葉。説明は、カーソルを合わせると出る
const MOVES: Array[Array] = [
	["走る", "W", "A", "S", "D", "いつも走ります。足音は遠くまで聞こえます。"],
	["視点を動かす", "マウス", ""],
	["ジャンプ", "Space", ""],
	["ブリンク", "~空中で", "Space", "移動キーの向きへ一気に進みます。上を向くと高く上がります。"],
	["しゃがむ", "Shift", "~か", "C", "足音が小さくなり、低い通路を通れます。撃つ弾も散りにくくなります。"],
	["スライディング", "~前へ走りながら", "Shift", "~か", "C", ""],
]
const FIGHTS: Array[Array] = [
	["撃つ", "左クリック", "撃ち続けると弾が散ります。止めると戻ります。"],
	["ショットガン", "右クリック", "~を短く押す", "残っている弾をすべて使います。近いほど多く当たり、威力も上がります。"],
	["スコープ", "右クリック", "~を押し続ける", ""],
	["残りの弾を一発で撃つ", "~スコープ中に", "左クリック", "残っている弾をすべて使う、強力な一発です。"],
	["リロード", "R", ""],
	["スキルを使う", "E", "~選ぶ", "Tab", "サーチ（相手の位置を見る）・グラップル（ワイヤーで飛ぶ。移動キーで好きな向きへ曲がれる）・シールド（前からの弾を防ぐ）・スピード（速く動く）から、\n試合中いつでも選べます。待ち時間は共通で、替えても変わりません。"],
	["すぐに復活", "~倒された後に", "Space", "復活した直後は無敵です。撃つと終わります。"],
	["懸賞金のかかった1位を倒す", "~1.5 点", "2位を 1 点以上離した1位には、得点の表に的の印が付き、体の輪郭の線が少しピンク寄りになります。分身を倒しても、懸賞金は入りません。"],
]
const OTHERS: Array[Array] = [["一時停止と設定", "Esc", ""]]
const CLOSE_WARNING: String = "Ctrl でもしゃがめますが、Ctrl + W はブラウザーのタブを閉じます。"


func _init() -> void:
	var warning: Label = MenuParts.make_note(CLOSE_WARNING)
	for item: Control in [MenuParts.make_heading("動く"), _keys(MOVES), MenuParts.make_gap(), MenuParts.make_heading("戦う"), _keys(FIGHTS), MenuParts.make_gap(), _keys(OTHERS), warning]:
		add_child(item)


func _keys(list: Array[Array]) -> VBoxContainer:
	var rows: Array[Control] = []
	for each: Array in list:
		var action: Label = MenuParts.make_text(each[0])
		action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row: HBoxContainer = MenuParts.make_row([action])
		row.theme_type_variation = "Keys"
		row.tooltip_text = each[-1]
		for part: String in each.slice(1, -1):
			row.add_child(MenuParts.make_text(part.trim_prefix("~"), "Small" if part.begins_with("~") else "KeyCap"))
		rows.append(row)
	return MenuParts.make_column(rows)

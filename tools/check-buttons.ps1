# 画面のボタンの位置。画面はすべて1枚の絵(canvas)なので、ボタンは場所で押す。1280×720 のときの、ボタンの真ん中。
# 画面の並びを変えたら、-Shots の写しを見て直す。ボタンは1行に1つ、その画面のまとまりに足す。
$buttons = @{}

# ホーム(view/menu.gd、view/menu/online_section.gd)
$buttons.skin = @(266, 152)
$buttons.solo = @(210, 207)
$buttons.browse = @(210, 351)
$buttons.create = @(117, 428)
$buttons.listed = @(303, 441) # 「一覧に出す」
$buttons.join = @(117, 506)
$buttons.rules = @(266, 632)

# 一時停止(view/menu.gd)
$buttons.resume = @(210, 109)
$buttons.leave = @(210, 675)
$buttons.pauseRules = @(266, 590)

# ルール(view/menu/rules_page.gd)。ホームでも一時停止でも同じ所に出る
$buttons.noClones = @(841, 72)
$buttons.healthHalf = @(619, 213)
$buttons.healthDouble = @(873, 213)

# スキンを選ぶ画面(view/skin_picker.gd)
$buttons.shark = @(656, 283) # サメ
$buttons.skinDone = @(640, 628)

# 開いている部屋の一覧(view/room_browser.gd)
$buttons.firstRoom = @(922, 206) # いちばん上の部屋の「入る」
$buttons.firstRoomWithRules = @(922, 228) # いちばん上が、いつもと違うルールの部屋のとき

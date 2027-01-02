# 試合の決まりとボット

作りと、変えるときに守ること。全体に共通のことは [README](../README.md) の「ゲームの作り」にあります。

- ゲームの数値のうち `static var` のものは、README の「数値を変えて試す」の画面で変えられます。既定の値は、これまでどおり `godot/core/rules.gd` などに書いたものです。変えてよいのは `godot/core/tuning.gd` だけで、変えられる数値の一覧・説明・範囲もここにあります。数値を足すときは、元の場所を `static var` にして、この一覧に1行足します。試合中に残り時間などを合わせ直すものは、各所の `fit_rules` に書きます。
- 部屋に入れる人の数（`Rules.MAX_HUMANS`）は、部屋に入るときに比べる版に入っているので、この画面では変えられません。
- ボットの強さで変わる数値は `godot/core/bot_strength.gd` だけに置きます。「中」の撃ち方（狙い・反応・撃つ割合）は正解の記録に入っています。スキルや特別な動きをいつ使うかは `bot_brain.gd`、動き方は `bot_moves.gd` にあります。正解の記録の試合では、`GameWorld.bots_use_skills` を false にして止めます。試合の設定によらず強さを決めたいボットは、`GameWorld.add` に `BotStrength` を渡します。
- ラウンドの長さと進み方は `godot/core/round_clock.gd`、ポイントの点数は `godot/core/points.gd`、順位の決め方は `godot/core/ranking.gd`、投票から次のマップを決める決まりは `godot/core/map_vote.gd`、投票の画面は `godot/view/round_vote.gd` にあります。投票の画面には `Arena` に登録したマップがすべて自動で出ます。ポイントは 0.1 点を 1 とした整数で計算し、画面に出すときだけ小数にします。ラウンドの変わり目にすること（ラウンドの記録を0にし、投票で決まったマップに切り替えて全員を出し直す）は、`GameWorld._start_round` にまとめてあります。確かめるときは、アドレスに `?round=20` を付けると、1ラウンドを20秒にできます（オンラインでは部屋を作る人だけ。手元で起動するときは `-- --round=20`）。ラウンドの長さを変えたら、記録し直します。
- 1位の懸賞金は、かかる条件が `godot/core/bounty.gd`、加わる点が `godot/core/points.gd` の `BOUNTY`、表の印が `godot/view/bounty_mark.gd` にあります。だれにかかっているかは送らず、判定する側も画面も、ポイントから同じ式で求めます。
- 分身の数になる順位は `godot/core/ranking.gd` の `place_of`（ラウンドの順位）、出す場所は `godot/core/clone_spots.gd`、1人の上限・体力・強さ・名前は `godot/core/clone.gd` にあります。体の見た目は持ち主と同じで、敵の輪郭の線の色だけが違います。強さにはいつも「中」を渡すので、設定でボットの強さを変えても分身は変わりません。どれかを変えたら、記録し直します。
- ショットガンの威力・離れたときの減り方・散弾の数・散る範囲・スコープとの押し分けの時間は `godot/core/shotgun.gd` にあります。減り方は通常の射撃の減る割合（`Rules.falloff`）の何倍かで持つので、通常の射撃の減り方を変えると一緒に変わります。右ボタンの短い押しと長押しの区別は `godot/game/controls.gd` が行います。
- 倒された人と分身の体の数値（戻る体力・残る秒・触れる距離など）は `godot/core/corpse.gd`、残す・消す・吸収する決まりは `godot/core/corpses.gd` にあります。頭をなくすかは、とどめの射撃でその人に当たった弾の半分以上が頭かどうかで、`game_world.gd` が1人ずつ決め、`Corpse.headless` として全員に届けます。ボットが吸収しに行く条件は `bot_brain.gd` の `HUNGRY_HP`・`CORPSE_RANGE` です。数値を変えたら、記録し直します。

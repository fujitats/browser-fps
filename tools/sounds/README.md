# 効果音の素材

`godot/assets/sounds/` の音は、下の録音を切り出し、重ね、音量をそろえて作ったものです（キルの音と、全弾の一発に重ねる音は、録音を使わずに合成しています。後の「キルの音」と「全弾の一発の衝撃とこだま」を見てください）。元の録音は大きいので、リポジトリには入れていません。

元の録音は、すべて **CC0 1.0**（著作権を放棄したもの。商用でも、表記なしで使えます）です。2027年1月1日に、それぞれの配布ページの表示で確かめました。作者の名前は、義務ではありませんが、お礼として残します。

| フォルダー | 元の録音 | 作者 | 使っている所 |
| --- | --- | --- | --- |
| `guns/` | [The Free Firearm Sound Library](https://opengameart.org/content/the-free-firearm-sound-library)（`AK-47`・`SKS`・`Tikka`） | Ben Jaszczak、Brian Nelson、Kevin Heras、Matthew Nanney | 銃声（近く・遠く）、全弾の一発 |
| `reload/` | [Gun reload sounds](https://opengameart.org/content/gun-reload-sounds)（`assaultriflereload1.wav`） | SpringySpringo | リロード |
| `reload/` | [Gun Reload Sound Effects](https://opengameart.org/content/gun-reload-sound-effects)（`clipload1.wav`・`clipload2.wav`） | BMacZero（Brian MacIntosh） | リロード、スコープの操作 |
| `rpg/` | [50 RPG sound effects](https://opengameart.org/content/50-rpg-sound-effects) | Kenney | 木の足音、衣擦れ、金具 |
| `steps/` | [Fantozzi's Footsteps (Grass/Sand & Stone)](https://opengameart.org/content/fantozzis-footsteps-grasssand-stone)（`flac`） | Fantozzi | コンクリートと金属の足音、滑る音、壁の破片 |
| `sfx/` | [100 CC0 SFX](https://opengameart.org/content/100-cc0-sfx) | rubberduck | 壁への着弾、着地、ラウンドの鐘 |
| `woodmetal/` | [100 CC0 metal and wood SFX](https://opengameart.org/content/100-cc0-metal-and-wood-sfx) | rubberduck | 金属の足音、壁と頭への着弾 |
| `punch/` | [37 hits/punches](https://opengameart.org/content/37-hitspunches) | Independent.nu | 体と頭への着弾、被弾 |

## 作り直す

素材を変えるときだけ要ります。上の録音を、表のフォルダーの名前で1か所に展開し（フォルダーの中は、音のファイルを直接置きます。`guns/` だけは銃の名前のフォルダーごと置きます）、Python に `numpy`・`scipy`・`soundfile` を入れて流します。

```bash
python tools/sounds/make_sounds.py <録音のフォルダー> godot/assets/sounds
godot --headless --path godot --import
```

素材の名前や数を変えたら、`godot/view/sound_clips.gd` の一覧も直します。

## キルの音

`bat_1`〜`bat_3`（金属バットの「カキーン」）と `splat_1`〜`splat_3`（スイカが爆ぜる音）は、`make_kill_sounds.py` が波とノイズの計算だけで合成した、このリポジトリの自作の音です。録音や、ほかの人の素材は使っていません。**CC0 1.0** とし、商用でも、表記なしで使えます。

```bash
python tools/sounds/make_kill_sounds.py godot/assets/sounds
godot --headless --path godot --import
```

## 全弾の一発の衝撃とこだま

`boom_1`・`boom_2`（スコープの一発の録音に重ねる、低い「ドン」と太い破裂、まわりから返るこだま）は、`make_heavy_sounds.py` が波とノイズの計算だけで合成した、このリポジトリの自作の音です。録音や、ほかの人の素材は使っていません。**CC0 1.0** とし、商用でも、表記なしで使えます。

```bash
python tools/sounds/make_heavy_sounds.py godot/assets/sounds
godot --headless --path godot --import
```

重ねる強さは `godot/view/sound_recipes.gd` の `HEAVY_` で始まる値です。変えたら、次の行で、試合と同じ残響と音割れの防止を通した wav を書き出して聞き比べます。後の「スキンごとの足音と銃声」の `LEVELS` も測り直します。

```bash
godot --headless --path godot -s tests/export_heavy_shot.gd -- <書き出すフォルダー>
```

## 体を吸収する音

`eat_1`〜`eat_3`（かじり、噛みちぎり、ぐちゃぐちゃと噛んで飲み込む音）は、`make_eat_sounds.py` が波とノイズの計算だけで合成した、このリポジトリの自作の音です。録音や、ほかの人の素材は使っていません。**CC0 1.0** とし、商用でも、表記なしで使えます。

```bash
python tools/sounds/make_eat_sounds.py godot/assets/sounds
godot --headless --path godot --import
```

噛む合間を空けています。さらに、ほかの人の足音が鳴り始めた瞬間だけ、`sound_mixer.gd` の `GIVE_WAY` の倍率まで下げます（10m 先の一歩より小さくなる値）。変えたら `godot/tests/unit/test_absorb_sound.gd` で確かめ、次の行で聞き比べる wav を書き出します。

```bash
godot --headless --path godot -s tests/export_absorb_sound.gd -- <書き出すフォルダー>
```

## スキンごとの足音と銃声

新しい素材のファイルはありません。上の録音の高さを変えたものと、ゲームの中で波とノイズから作る短い音を重ねています（`godot/view/skin_sounds.gd`）。波とノイズの分は、このリポジトリの自作です。

音を変えたら、次の行で聞き比べる wav を書き出し、最後に出る大きさの値を `LEVELS` に書き写します。

```bash
godot --headless --path godot -s tests/export_skin_sounds.gd -- <書き出すフォルダー>
```

"""全弾の一発(スコープの狙撃)に重ねる「ドン」と残響の素材(boom_*.ogg)を、計算だけで合成する。録音は使わない。音を変えるときだけ流す。

使い方(Python に numpy・scipy・soundfile を入れる):
  python tools/sounds/make_heavy_sounds.py godot/assets/sounds
"""
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

RATE = 44100
SECONDS = 1.5
OUT = Path(sys.argv[1])


def band(x, low, high):
    return sosfilt(butter(2, (low, high), "bandpass", fs=RATE, output="sos"), x)


def unit(x):
    return x / np.abs(x).max()


def boom(random, height, echoes):
    """腹に響く低い衝撃、太い破裂、地鳴り、まわりの建物から返るこだまを重ねる。echoes は [遅れの秒, 大きさ]。"""
    t = np.arange(int(SECONDS * RATE)) / RATE

    def noise(low, high, decay, attack):
        return unit(band(random.normal(size=len(t)), low, high)) * np.minimum(1, t / attack) * np.exp(-t / decay)

    # 高さが急に落ちる低い波。歪ませて倍音を足し、低い音の出ない小さなスピーカーでも太く聞こえるようにする
    hertz = height * (56 + 120 * np.exp(-t / 0.045))
    thump = np.tanh(2.6 * np.sin(2 * np.pi * np.cumsum(hertz) / RATE) * np.exp(-t / 0.085)) * np.minimum(1, t / 0.004)
    made = 0.9 * thump + 1.0 * noise(180, 1500, 0.08, 0.002) + 1.1 * noise(90, 500, 0.17, 0.008)
    made = np.tanh(1.6 * made)
    # こだま。返るたびに、小さく、低く、ぼやける
    for i, (delay, gain) in enumerate(echoes):
        back = noise(150, 2200 / (1 + 0.4 * i), 0.1 + 0.035 * i, 0.012 + 0.012 * i)
        start = int(delay * RATE)
        made[start:] += gain * back[:len(t) - start]
    made += 0.26 * noise(110, 900, 0.45, 0.06)  # こだまの間をつなぐ残響
    fade = int(0.45 * RATE)
    made[-fade:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, fade))
    return made


OUT.mkdir(parents=True, exist_ok=True)
for i, (height, echoes) in enumerate(((1.0, ((0.15, 0.75), (0.29, 0.6), (0.48, 0.45), (0.74, 0.28))), (0.94, ((0.17, 0.75), (0.33, 0.58), (0.53, 0.43), (0.8, 0.26))))):
    sound = unit(boom(np.random.default_rng(60 + i), height, echoes)) * 0.9
    sf.write(OUT / f"boom_{i + 1}.ogg", sound, RATE, format="OGG", subtype="VORBIS", compression_level=0.5)
    print(f"boom_{i + 1}: {len(sound) / RATE:.2f}s")

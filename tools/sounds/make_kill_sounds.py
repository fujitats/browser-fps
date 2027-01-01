"""キルの音の素材(bat_*.ogg と splat_*.ogg)を、計算だけで合成する。録音は使わない。音を変えるときだけ流す。

使い方(Python に numpy・scipy・soundfile を入れる):
  python tools/sounds/make_kill_sounds.py godot/assets/sounds
"""
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

RATE = 44100
OUT = Path(sys.argv[1])


def times(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def band(x, low, high):
    return sosfilt(butter(2, (low, high), "bandpass", fs=RATE, output="sos"), x)


def sweep(start, end, seconds):
    """高さが start から end へ変わる波。"""
    return np.sin(2 * np.pi * np.cumsum(np.geomspace(start, end, int(seconds * RATE))) / RATE)


def unit(x):
    return x / np.abs(x).max()


def add(made, x, gain, at):
    """made に x を重ねる。at は秒。はみ出した分は捨てる。"""
    start = int(at * RATE)
    count = min(len(x), len(made) - start)
    made[start:start + count] += x[:count] * gain


def save(name, x, drive):
    """大きい所をなだらかに抑え、終わりを無音へ絞って書き出す。"""
    x = np.tanh(unit(x) * drive)
    fade = int(len(x) * 0.25)
    x[-fade:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, fade))
    sf.write(OUT / f"{name}.ogg", unit(x) * 0.9, RATE, format="OGG", subtype="VORBIS", compression_level=0.5)
    print(f"{name}: {len(x) / RATE:.2f}s")


def bat(random, height):
    """金属バットの「カキーン」。中が空の筒の、胴のふくらみの響き(高く長い)と、棒の曲がりの響き(低く短い)を重ねる。"""
    t = times(0.95)
    made = np.zeros(len(t))
    # (高さ Hz, 大きさ, 消える速さの秒)
    for hertz, gain, decay in ((2130, 1.0, 0.30), (2790, 0.36, 0.20), (4180, 0.42, 0.15), (5730, 0.24, 0.08), (7350, 0.14, 0.045),
                               (1180, 0.35, 0.05), (590, 0.45, 0.035), (185, 0.7, 0.03)):
        hertz *= height * random.uniform(0.99, 1.01)
        for off in (-1.7, 1.7):  # 筒はわずかにゆがんでいるので、近い高さの2つが鳴り、うなる
            made += 0.5 * gain * np.exp(-t / decay) * np.sin(2 * np.pi * (hertz + off) * t + random.uniform(0, 0.6))
    knock = band(random.normal(size=int(0.03 * RATE)), 1500, 9000) * np.exp(-times(0.03) / 0.003)
    add(made, unit(knock), 1.1, 0)  # 球が当たる「カッ」
    add(made, unit(knock), 0.6, 0.011)  # はね返りの「キ」
    return made


def splat(random):
    """スイカが爆ぜる音。皮が割れる音、中身が飛び出す湿った音、泡と滴を重ねる。"""
    made = np.zeros(int(0.8 * RATE))
    thump = sweep(random.uniform(150, 180), 52, 0.16) * np.exp(-times(0.16) / 0.045)
    add(made, thump, 1.0, 0)
    for at in np.concatenate(([0.0], np.sort(random.uniform(0.003, 0.05, 7)))):  # 皮が続けて割れる
        low = random.uniform(700, 1900)
        crack = band(random.normal(size=int(0.03 * RATE)), low, low * 2.4) * np.exp(-times(0.03) / random.uniform(0.003, 0.008))
        add(made, unit(crack), random.uniform(0.35, 0.7), at)
    # 飛び散る果汁。細かく途切れる雑音の、高い音から先に消していく
    t = times(0.42)
    gush = np.zeros(len(t))
    for low, high, decay in ((250, 700, 0.13), (700, 1700, 0.085), (1700, 4200, 0.05)):
        gate = np.abs(sosfilt(butter(2, 48, fs=RATE, output="sos"), random.normal(size=len(t))))
        gush += unit(band(random.normal(size=len(t)), low, high) * gate) * np.exp(-t / decay)
    add(made, unit(gush) * np.minimum(1, t / 0.006), 1.1, 0.008)
    for at in random.exponential(0.1, 34):  # 泡がはじける「ブチュ」。短く上がる音
        start, seconds = random.uniform(240, 900), random.uniform(0.014, 0.04)
        bubble = sweep(start, start * random.uniform(1.4, 2.3), seconds) * np.hanning(int(seconds * RATE))
        add(made, bubble, random.uniform(0.12, 0.42) * np.exp(-at / 0.25), min(0.6, 0.012 + at))
    for at in random.uniform(0.2, 0.62, 9):  # 落ちてくる滴
        drop = band(random.normal(size=int(0.02 * RATE)), 900, 3200) * np.exp(-times(0.02) / 0.004)
        add(made, unit(drop), random.uniform(0.05, 0.14), at)
    return made


OUT.mkdir(parents=True, exist_ok=True)
for i, high in enumerate((1.0, 1.045, 0.96)):
    save(f"bat_{i + 1}", bat(np.random.default_rng(20 + i), high), 1.4)
    save(f"splat_{i + 1}", splat(np.random.default_rng(40 + i)), 2.0)

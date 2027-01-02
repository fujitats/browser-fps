"""体を吸収した音の素材(eat_*.ogg)を、計算だけで合成する。録音は使わない。音を変えるときだけ流す。

使い方(Python に numpy・scipy・soundfile を入れる):
  python tools/sounds/make_eat_sounds.py godot/assets/sounds
"""
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

RATE = 44100
OUT = Path(sys.argv[1])
SECONDS = 1.1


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


def crunch(random, made, at, seconds, count, gain):
    """歯で砕ける、硬く細かい音の集まり。"""
    for off in np.sort(random.uniform(0, seconds, count)):
        low = random.uniform(600, 2000)
        crack = band(random.normal(size=int(0.025 * RATE)), low, low * 2.2) * np.exp(-times(0.025) / random.uniform(0.002, 0.007))
        add(made, unit(crack), gain * random.uniform(0.4, 1.0), at + off)


def tear(random, seconds):
    """筋を噛みちぎる音。引っ掛かっては切れるのを、だんだん速く繰り返す。"""
    t = times(seconds)
    made = np.zeros(len(t))
    at = 0.0
    while at < seconds - 0.02:
        share = at / seconds
        low = 420 + 900 * share
        snap = band(random.normal(size=int(0.03 * RATE)), low, low * 3.2) * np.exp(-times(0.03) / 0.006)
        add(made, unit(snap), (0.45 + 0.55 * share) * random.uniform(0.6, 1.0), at)
        at += (0.026 - 0.016 * share) * random.uniform(0.7, 1.3)
    return made


def chew(random, seconds):
    """湿った肉を噛む「ぐちゃっ」。つぶれる低い音、口の中で動く水気、はじける泡、離れる「チャッ」を重ねる。"""
    t = times(seconds)
    made = np.zeros(len(t))
    add(made, sweep(random.uniform(170, 220), 75, 0.09) * np.exp(-times(0.09) / 0.03), 0.75, 0)
    # 水気。口の開け閉めで、通る高さが上がって下がる
    gate = np.abs(sosfilt(butter(2, 42, fs=RATE, output="sos"), random.normal(size=len(t))))
    hiss = random.normal(size=len(t))
    open_wide = np.sin(np.pi * np.minimum(1, t / seconds))
    for low, high, when in ((260, 620, 1 - 0.5 * open_wide), (620, 1400, 0.4 + 0.6 * open_wide), (1400, 3000, 0.5 * open_wide ** 2)):
        made += unit(band(hiss, low, high) * gate) * when * np.exp(-t / (seconds * 0.55)) * 0.8
    for at in random.uniform(0.0, seconds * 0.8, 16):
        start, long = random.uniform(220, 850), random.uniform(0.012, 0.035)
        add(made, sweep(start, start * random.uniform(1.5, 2.6), long) * np.hanning(int(long * RATE)), random.uniform(0.15, 0.5), at)
    smack = band(random.normal(size=int(0.018 * RATE)), 1100, 3600) * np.exp(-times(0.018) / 0.0035)
    add(made, unit(smack), 0.5, seconds * 0.72)
    return made * np.minimum(1, t / 0.003)


def eat(random):
    made = np.zeros(int(SECONDS * RATE))
    add(made, sweep(150, 55, 0.12) * np.exp(-times(0.12) / 0.035), 0.9, 0)  # かぶりつく
    crunch(random, made, 0.0, 0.085, 15, 0.85)
    add(made, unit(tear(random, 0.22)), 0.8, 0.09)
    at = 0.31
    for i in range(3):  # だんだん小さく噛む。間を空け、そこでほかの音が聞こえるようにする
        seconds = random.uniform(0.115, 0.13)
        add(made, unit(chew(random, seconds)), 1.0 - 0.13 * i, at)
        crunch(random, made, at, 0.04, 3, 0.3 - 0.06 * i)
        at += seconds + random.uniform(0.085, 0.1)
    gulp = np.concatenate((sweep(210, 95, 0.05), sweep(95, 260, 0.06)))  # 飲み込む「ごくっ」
    add(made, gulp * np.hanning(len(gulp)), 0.55, at)
    return made


def save(name, x):
    """大きい所をなだらかに抑え、終わりを無音へ絞って書き出す。"""
    x = np.tanh(unit(x) * 1.8)
    fade = int(len(x) * 0.08)
    x[-fade:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, fade))
    sf.write(OUT / f"{name}.ogg", unit(x) * 0.9, RATE, format="OGG", subtype="VORBIS", compression_level=0.5)
    print(f"{name}: {len(x) / RATE:.2f}s")


OUT.mkdir(parents=True, exist_ok=True)
for i in range(3):
    save(f"eat_{i + 1}", eat(np.random.default_rng(60 + i)))

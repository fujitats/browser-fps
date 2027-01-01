"""効果音の素材(godot/assets/sounds/*.ogg)を、CC0 の録音から切り出して作る。素材を変えるときだけ流す。

使い方(Python に numpy・scipy・soundfile を入れる):
  python tools/sounds/make_sounds.py <録音を展開したフォルダー> godot/assets/sounds
録音の入手先と、フォルダーの名前(guns・reload・rpg・sfx・woodmetal・punch・steps)は、同じ場所の README.md にある。
"""
import sys
from math import gcd
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, resample_poly, sosfilt

RATE = 44100
SOURCE, OUT = Path(sys.argv[1]), Path(sys.argv[2])


def load(name, start=0.0, seconds=None):
    """1つの録音をモノラルの 44.1kHz で読む。start は録音の中の秒。"""
    path = SOURCE / name
    with sf.SoundFile(path) as f:
        f.seek(int(start * f.samplerate))
        x = f.read(-1 if seconds is None else int(seconds * f.samplerate), always_2d=True)
        rate = f.samplerate
    x = x[:, 0] if "guns" in name else x.mean(1)  # 銃は左右のマイクが離れていて、混ぜると音が濁る
    if rate != RATE:
        g = gcd(rate, RATE)
        x = resample_poly(x, RATE // g, rate // g)
    return x


def onset(x, level=0.1):
    """鳴り始めの直前から後ろ。"""
    at = np.flatnonzero(np.abs(x) > np.abs(x).max() * level)[0]
    return x[max(0, at - 40):]


def cut(x, seconds, fade=0.4):
    """長さをそろえ、終わりの fade の割合を無音へ絞る。"""
    n = int(seconds * RATE)
    x = np.pad(x[:n], (0, max(0, n - len(x))))
    x = x.copy()
    x[:20] *= np.linspace(0, 1, 20)
    k = int(n * fade)
    x[n - k:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, k))
    return x


def band(x, low=None, high=None, order=2):
    if low:
        x = sosfilt(butter(order, low, "highpass", fs=RATE, output="sos"), x)
    if high:
        x = sosfilt(butter(order, high, "lowpass", fs=RATE, output="sos"), x)
    return x


def mix(*parts):
    """(音, 大きさ, 遅れの秒) を重ねる。"""
    made = np.zeros(max(len(x) + int(d * RATE) for x, _, d in parts))
    for x, gain, delay in parts:
        at = int(delay * RATE)
        made[at:at + len(x)] += unit(x) * gain
    return made


def unit(x):
    return x / max(1e-9, np.abs(x).max())


def pitch(x, ratio):
    """ratio 倍の高さにする(長さは縮む)。"""
    return np.interp(np.arange(0, len(x) - 1, ratio), np.arange(len(x)), x)


def push(x, drive):
    """大きい所をなだらかに抑え、余韻を相対的に持ち上げる。"""
    return np.tanh(unit(x) * drive)


def save(name, x):
    sf.write(OUT / f"{name}.ogg", unit(x) * 0.9, RATE, format="OGG", subtype="VORBIS", compression_level=0.5)
    print(f"{name}: {len(x) / RATE:.2f}s")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    # ---- 銃声。近くの録音の鋭い破裂に、少し離れた録音の響きを重ねる ----
    tails = [onset(load("guns/SKS/U_19P.wav", t, 1.6)) for t in (2.58, 7.99, 12.76)]
    for i, t in enumerate((0.58, 3.22, 5.99, 9.12)):
        near = onset(band(load("guns/AK-47/C_28P.wav", t, 0.9), 45))  # 風や揺れの、耳に聞こえない低さを落とす
        save(f"shot_{i + 1}", cut(push(mix((near, 1.0, 0), (tails[i % 3], 0.35, 0.004)), 2.2), 0.75, 0.6))
    for i, tail in enumerate(tails):
        save(f"shot_far_{i + 1}", cut(push(tail, 1.8), 1.0, 0.6))
    far = [onset(load("guns/Tikka/W_24P.wav", t, 2.0)) for t in (0.72, 5.35)]
    for i, t in enumerate((0.54, 5.63)):
        near = onset(band(load("guns/Tikka/W_29P.wav", t, 2.0), 45))
        boom = np.sin(2 * np.pi * np.cumsum(np.geomspace(95, 38, int(0.35 * RATE))) / RATE) * np.geomspace(1, 0.01, int(0.35 * RATE))
        save(f"heavy_{i + 1}", cut(push(mix((near, 1.0, 0), (far[i], 0.45, 0.004), (boom, 0.35, 0)), 3.0), 1.4, 0.6))
        save(f"heavy_far_{i + 1}", cut(push(far[i], 2.2), 1.3, 0.6))
    # ---- 手元 ----
    belt, leather = load("rpg/clothBelt.ogg"), load("rpg/handleSmallLeather2.ogg")
    save("reload", cut(mix((load("reload/assaultriflereload1.wav", 0.14), 1.0, 0), (onset(load("reload/clipload1.wav")), 0.45, 0.86), (band(belt, 300), 0.12, 0.35)), 1.38, 0.1))
    save("bolt", cut(onset(load("rpg/metalLatch.ogg")), 0.12))
    save("click", cut(onset(load("reload/clipload2.wav"), 0.3), 0.1))
    save("cloth_1", cut(onset(band(belt, 250)), 0.35))
    save("cloth_2", cut(onset(band(load("rpg/clothBelt2.ogg"), 250)), 0.35))
    save("cloth_3", cut(onset(leather), 0.2))
    # ---- 足音。コンクリート(地面)、木(箱や階段)、金属の板(橋・屋上・上の階) ----
    stones = [onset(load(f"steps/Fantozzi-Stone{n}.flac"), 0.05) for n in ("L1", "R1", "L2", "R2", "L3", "R3")]
    for i, x in enumerate(stones):
        save(f"step_stone_{i + 1}", cut(band(x, 60), 0.3))
    for i, n in enumerate(("00", "01", "02", "03", "07")):
        save(f"step_wood_{i + 1}", cut(mix((onset(load(f"rpg/footstep{n}.ogg")), 1.0, 0), (band(stones[i], 900, 6000), 0.3, 0.004)), 0.24))
    plates = [onset(load(f"woodmetal/{n}.ogg")) for n in ("metal_sheet_05", "metal_hit_03", "metal_sheet_05", "metal_hit_03", "metal_sheet_05")]
    for i, x in enumerate(plates):
        ring = band(pitch(x, (0.8, 0.75, 0.9, 0.85, 1.0)[i]), 120, 2600)
        save(f"step_metal_{i + 1}", cut(mix((stones[i], 0.7, 0), (ring, 0.6, 0.003)), 0.32))
    for i, n in enumerate(("slam_02", "slam_03")):
        save(f"thud_{i + 1}", cut(band(onset(load(f"sfx/{n}.ogg")), 40, 2500), 0.35))
    # 滑る音: 砂の足音を細かく切って、ずらしながら敷き詰める
    sands = [onset(load(f"steps/Fantozzi-Sand{n}.flac")) for n in ("L1", "R1", "L2", "R2", "L3", "R3")]
    random = np.random.default_rng(5)
    slide = np.zeros(int(1.3 * RATE))
    grain = int(0.09 * RATE)
    for at in range(0, int(1.15 * RATE), grain // 5):
        sand = sands[random.integers(6)]
        start = random.integers(200, len(sand) - grain)
        piece = sand[start:start + grain] * np.hanning(grain)
        slide[at:at + grain] += piece / (np.sqrt((piece ** 2).mean()) + 1e-3) * random.uniform(0.7, 1.0)
    slide *= np.interp(np.arange(len(slide)) / RATE, (0, 0.05, 0.3, 1.1, 1.3), (0.3, 1.0, 0.8, 0.25, 0))
    save("slide", cut(band(slide, 150, 7000), 1.15, 0.3))
    # ---- 当たる音 ----
    for i, n in enumerate(("sfx/hit_01", "sfx/hit_02", "woodmetal/wood_hit_06")):
        save(f"wall_{i + 1}", cut(mix((onset(load(f"{n}.ogg")), 1.0, 0), (band(sands[i], 1500), 0.3, 0.03)), 0.35))
    for i, n in enumerate((12, 13, 16)):
        flesh = onset(load(f"punch/hit{n}.mp3.flac"))
        save(f"flesh_{i + 1}", cut(flesh, 0.28))
        save(f"head_{i + 1}", cut(mix((flesh, 0.8, 0), (onset(load(f"woodmetal/wood_cracking_0{i + 2}.ogg")), 0.8, 0)), 0.3))
    # ---- ラウンドの鐘 ----
    save("gong", cut(onset(load("sfx/gong_01.ogg")), 1.35, 0.5))


main()

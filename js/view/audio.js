// 効果音の中身。すべてその場で合成する(音声ファイルなし)。いつ鳴らすかは soundscape.js が決める。
import { Mixer } from './mixer.js';

// 鳴る数が上限に達したときに残す順
const FAINT = 0, WORLD = 1, OWN = 2;
const GUN_NEAR = 7;

const place = (at) => ({ at, priority: at ? WORLD : OWN });

/** 相手の動きの音が届く距離(m)。しゃがめば忍び足になり、ダッシュは遠くまで聞こえる。 */
export const REACH = Object.freeze({ stepCrouch: 5, stepWalk: 16, stepSprint: 28, crouch: 5, jump: 14, slide: 24, landSoft: 10, landHard: 32 });

// 床の材質ごとの響き。thud: 低い響きの高さと強さ、grit: こする音の高さと強さ、ring: 板の鳴り
const FLOORS = {
  ground: { thud: 1, thudGain: 1, grit: 1, gritGain: 1, ring: 0 },
  block: { thud: 1.35, thudGain: 0.9, grit: 1.5, gritGain: 0.8, ring: 0 },
  deck: { thud: 0.85, thudGain: 1.3, grit: 0.75, gritGain: 0.7, ring: 0.16 },
};

/**
 * 足元で鳴る音に共通の決まり。where = { at, floor, indoor, blocked, level }
 * level は聞く人から見た階。上(1)の音は低く響き、下(-1)の音は軽く、反響を増やす。
 */
const underfoot = ({ at, floor = 'ground', indoor = false, blocked = false, level = 0 }, reach) => {
  const f = FLOORS[floor];
  return {
    place: { at, blocked, reach, near: Math.max(1.5, Math.min(4, reach / 6)), priority: at ? (reach > REACH.stepWalk ? WORLD : FAINT) : WORLD,
      echo: 0.08 + (indoor ? 0.22 : 0) + (level < 0 ? 0.3 : 0) },
    thud: f.thud * (level > 0 ? 0.75 : 1), thudGain: f.thudGain * (level > 0 ? 1.8 : level < 0 ? 0.45 : 1),
    grit: f.grit * (level > 0 ? 0.6 : 1), gritGain: f.gritGain * (level > 0 ? 0.7 : 1), ring: f.ring,
  };
};

/** 足音。weight は踏む強さ。left は左右の足で、交互に少し高さを変える。 */
const step = (name, weight, bright) => (mix, where = {}) => {
  const f = underfoot(where, REACH[name]), foot = where.left ? 0.95 : 1.05;
  return mix.play({ ...f.place, volume: where.at ? 1.7 : 0.9 }, (v) => {
    v.tone({ from: 120 * f.thud * foot, to: 55 * f.thud, time: 0.07, gain: 0.22 * weight * f.thudGain });
    v.noise({ from: bright * f.grit * foot, to: bright * f.grit * 0.5, time: 0.06, gain: 0.24 * weight * f.gritGain, attack: 0.004 });
    v.noise({ type: 'highpass', from: 3200, time: 0.035, gain: 0.03 * weight * f.gritGain, delay: 0.025, attack: 0.008 }); // つま先が離れる音
    if (f.ring) v.tone({ type: 'triangle', from: 235 * foot, to: 205, time: 0.13, gain: f.ring * weight });
  });
};

/** 名前ごとの音の作り方。at を渡すと、その位置から聞こえる。 */
export const recipes = {
  // 射撃。heat(0〜1)は連射の度合いで、続けて撃つほど銃声が高く、余韻が長くなる
  shot: (mix, { at, heat = 0 } = {}) => mix.play({ ...place(at), near: GUN_NEAR, volume: 1.1, echo: 0.22 + heat * 0.12 }, (v) => {
    const up = 1 + heat * 0.18;
    v.noise({ type: 'highpass', from: 2600 * up, time: 0.045, gain: 0.32, attack: 0.001 });
    v.noise({ from: 1500 * up, to: 320, time: 0.13, gain: 0.55, attack: 0.001 });
    v.tone({ type: 'triangle', from: 210 * up, to: 46, time: 0.12, gain: 0.5, attack: 0.001 });
    v.noise({ type: 'lowpass', from: 800, to: 160, time: 0.28 + heat * 0.14, gain: 0.16, delay: 0.02, attack: 0.02 });
    if (!at) v.noise({ from: 4200, q: 4, time: 0.025, gain: 0.12, delay: 0.07 }); // 手元の機構の音
  }),
  // スコープの一発。鋭い破裂に、低い衝撃と長い余韻を重ねる
  heavyShot: (mix, { at } = {}) => mix.play({ ...place(at), near: GUN_NEAR * 1.6, volume: at ? 1.1 : 0.85, echo: 0.55 }, (v) => {
    v.noise({ type: 'highpass', from: 1800, time: 0.07, gain: 0.5, attack: 0.001 });
    v.tone({ type: 'sawtooth', from: 1500, to: 80, time: 0.1, gain: 0.22, attack: 0.001 });
    v.noise({ from: 900, to: 140, time: 0.4, gain: 0.7, attack: 0.001 });
    v.tone({ from: 130, to: 28, time: 0.6, gain: 0.7, attack: 0.002 });
    v.noise({ type: 'lowpass', from: 500, to: 80, time: 1, gain: 0.25, delay: 0.05, attack: 0.05 });
  }),
  reload: (mix) => mix.play({ priority: OWN, volume: 0.6, echo: 0.08 }, (v) => {
    const click = (delay, from, gain) => {
      v.noise({ from, q: 3, time: 0.04, gain, delay, attack: 0.001 });
      v.tone({ type: 'square', from: from / 9, to: from / 14, time: 0.03, gain: gain * 0.25, delay });
    };
    click(0, 2600, 0.4); // 弾倉を外す
    v.noise({ from: 900, to: 1700, time: 0.16, gain: 0.08, delay: 0.3, attack: 0.05 });
    click(0.75, 1700, 0.5); // 差し込む
    click(1.15, 3000, 0.35); // 引いて戻す
    click(1.25, 2200, 0.45);
  }),

  // 着弾。壁は硬く乾いた音、体は鈍い音、頭は高く響く音
  impactWall: (mix, { at } = {}) => mix.play({ at, near: 3, reach: 35, priority: FAINT, volume: 0.8, echo: 0.2 }, (v) => {
    v.noise({ from: 3400, to: 1200, q: 1.5, time: 0.05, gain: 0.5, attack: 0.001 });
    v.tone({ type: 'triangle', from: 900, to: 380, time: 0.05, gain: 0.14, attack: 0.001 });
    v.noise({ type: 'highpass', from: 3800, time: 0.14, gain: 0.05, delay: 0.04, attack: 0.02 }); // こぼれる破片
  }),
  impactBody: (mix, { at } = {}) => mix.play({ at, near: 4, reach: 40, priority: WORLD, volume: 0.9, echo: 0.08 }, (v) => {
    v.noise({ type: 'lowpass', from: 900, to: 250, time: 0.09, gain: 0.7, attack: 0.002 });
    v.tone({ from: 170, to: 70, time: 0.1, gain: 0.4 });
  }),
  impactHead: (mix, { at } = {}) => mix.play({ at, near: 5, reach: 40, priority: WORLD, volume: 0.9, echo: 0.2 }, (v) => {
    v.noise({ from: 2200, to: 900, q: 1.2, time: 0.06, gain: 0.5, attack: 0.001 });
    v.tone({ type: 'triangle', from: 1250, to: 1180, time: 0.2, gain: 0.2, attack: 0.001 });
    v.tone({ from: 220, to: 80, time: 0.08, gain: 0.35 });
  }),
  // 自分の弾が当たった合図。頭なら2つ重ねた高い音にする
  hit: (mix, { head = false } = {}) => mix.play({ priority: OWN, volume: 1, echo: 0 }, (v) => {
    v.noise({ from: head ? 5200 : 3600, q: 2, time: 0.03, gain: 0.35, attack: 0.001 });
    v.tone({ type: 'triangle', from: head ? 1900 : 1200, to: head ? 1850 : 950, time: head ? 0.12 : 0.06, gain: 0.3 });
    if (head) v.tone({ from: 2850, time: 0.16, gain: 0.16, delay: 0.035 });
  }),
  kill: (mix) => mix.play({ priority: OWN, volume: 0.35, echo: 0.3 }, (v) => {
    v.tone({ from: 150, to: 50, time: 0.18, gain: 0.5 });
    [[660, 0.04], [990, 0.11], [1320, 0.18]].forEach(([from, delay]) => {
      v.tone({ type: 'triangle', from, time: 0.28, gain: 0.26, delay, attack: 0.004 });
      v.tone({ from: from * 2, time: 0.14, gain: 0.08, delay, attack: 0.004 });
    });
  }),
  // amount は受けたダメージ。大きいほど重く響く
  hurt: (mix, { amount = 25 } = {}) => mix.play({ priority: OWN, volume: 0.55 + Math.min(1, amount / 75) * 0.4, echo: 0.05 }, (v) => {
    v.noise({ type: 'lowpass', from: 1300, to: 260, time: 0.12, gain: 0.6, attack: 0.001 });
    v.tone({ from: 190, to: 60, time: 0.22, gain: 0.6 });
    v.tone({ type: 'sawtooth', from: 330, to: 210, time: 0.13, gain: 0.08, delay: 0.015 });
  }),
  death: (mix) => mix.play({ priority: OWN, volume: 0.5, echo: 0.45 }, (v) => {
    v.noise({ type: 'lowpass', from: 1500, to: 120, time: 0.5, gain: 0.5 });
    v.tone({ type: 'triangle', from: 330, to: 55, time: 0.9, gain: 0.35, attack: 0.01 });
    v.tone({ type: 'triangle', from: 247, to: 41, time: 1.1, gain: 0.3, attack: 0.01 });
    v.tone({ from: 90, to: 32, time: 0.35, gain: 0.6, delay: 0.32 }); // 倒れ込む音
  }),
  respawn: (mix) => mix.play({ priority: OWN, volume: 0.4, echo: 0.5 }, (v) => {
    v.noise({ from: 400, to: 3600, q: 2, time: 0.45, gain: 0.14, attack: 0.3 });
    [[392, 0.05], [523, 0.15], [784, 0.25]].forEach(([from, delay]) => v.tone({ type: 'triangle', from, time: 0.45, gain: 0.22, delay, attack: 0.02 }));
  }),

  stepWalk: step('stepWalk', 0.8, 750),
  stepSprint: step('stepSprint', 1.35, 1050),
  stepCrouch: step('stepCrouch', 0.3, 520),
  // strength(0〜1)は落ちてきた勢い。強いほど重く、遠くまで聞こえる
  land: (mix, { strength = 0.5, ...where } = {}) => {
    const f = underfoot(where, REACH.landSoft + (REACH.landHard - REACH.landSoft) * strength);
    return mix.play({ ...f.place, volume: (where.at ? 1.1 : 0.75) * (0.4 + strength * 0.9) }, (v) => {
      v.tone({ from: 130 * f.thud, to: 40 * f.thud, time: 0.12 + strength * 0.1, gain: 0.6 * f.thudGain });
      v.noise({ type: 'lowpass', from: 1400 * f.grit, to: 250, time: 0.11, gain: 0.45 * f.gritGain });
      v.noise({ from: 900 * f.grit, time: 0.05, gain: 0.18, delay: 0.045 }); // もう片方の足
      if (f.ring) v.tone({ type: 'triangle', from: 190, to: 150, time: 0.22, gain: f.ring });
      if (strength > 0.5) v.tone({ from: 85, to: 38, time: 0.3, gain: 0.45, attack: 0.005 }); // 高い所から落ちた衝撃
    });
  },
  jump: (mix, where = {}) => {
    const f = underfoot(where, REACH.jump);
    return mix.play({ ...f.place, volume: where.at ? 1.1 : 0.7 }, (v) => {
      v.tone({ from: 110 * f.thud, to: 170 * f.thud, time: 0.08, gain: 0.35 * f.thudGain }); // 踏み切り
      v.noise({ from: 1100 * f.grit, to: 700, time: 0.05, gain: 0.25 * f.gritGain });
      v.noise({ from: 500, to: 1500, time: 0.13, gain: 0.28, delay: 0.02, attack: 0.02 }); // 服の擦れ
    });
  },
  // elapsed は滑り始めてからの秒。途中から聞こえたときは、残りの時間だけを鳴らす
  slide: (mix, { elapsed = 0, ...where } = {}) => {
    const f = underfoot(where, REACH.slide), left = Math.max(0.1, 1 - elapsed / 1.1);
    return mix.play({ ...f.place, volume: where.at ? 1.2 : 0.7 }, (v) => {
      v.noise({ from: 420 + (1700 * f.grit - 420) * left, to: 420, q: 0.7, time: 1.1 * left, gain: 0.42 * left, attack: 0.03 });
      v.noise({ type: 'highpass', from: 3500, to: 2200, time: 0.6 * left, gain: 0.07 * f.gritGain * left, attack: 0.03 });
      if (elapsed < 0.1) v.tone({ from: 100 * f.thud, to: 48, time: 0.14, gain: 0.4 * f.thudGain }); // 滑り出し
    });
  },
  crouch: (mix, { up = false, ...where } = {}) => mix.play({ ...underfoot(where, REACH.crouch).place, volume: 0.5, echo: 0 }, (v) => {
    v.noise({ from: up ? 700 : 1300, to: up ? 1300 : 600, time: 0.12, gain: 0.24, attack: 0.03 });
    v.tone({ from: up ? 90 : 120, to: up ? 120 : 70, time: 0.07, gain: 0.12, delay: 0.03 });
  }),
  blink: (mix, { at } = {}) => mix.play({ ...place(at), near: 5, reach: 35, volume: at ? 0.9 : 0.5, echo: 0.3 }, (v) => {
    v.noise({ from: 600, to: 4200, q: 1.4, time: 0.2, gain: 0.5, attack: 0.03 });
    v.tone({ from: 260, to: 1250, time: 0.15, gain: 0.25, attack: 0.01 });
    v.tone({ from: 160, to: 50, time: 0.2, gain: 0.4 });
  }),
  scope: (mix, { out = false } = {}) => mix.play({ priority: WORLD, volume: 0.4, echo: 0 }, (v) => {
    v.noise({ from: out ? 2400 : 1200, to: out ? 1000 : 3000, q: 2, time: 0.09, gain: 0.25, attack: 0.02 });
    v.noise({ from: out ? 2000 : 3400, q: 5, time: 0.025, gain: 0.5, delay: out ? 0.02 : 0.08, attack: 0.001 });
  }),

  // 透視。使った側は広がっていく探知音、見られた側は低く濁った2回の警告
  scan: (mix) => mix.play({ priority: OWN, volume: 0.28, echo: 0.6 }, (v) => {
    v.tone({ from: 700, to: 1500, time: 0.2, gain: 0.3, attack: 0.01 });
    v.tone({ from: 1500, time: 0.6, gain: 0.25, delay: 0.17, attack: 0.005 });
    v.tone({ from: 1507, time: 0.6, gain: 0.15, delay: 0.17, attack: 0.005 });
    v.noise({ from: 700, to: 5000, q: 3, time: 0.6, gain: 0.12, attack: 0.1 });
  }),
  scanned: (mix) => mix.play({ priority: OWN, volume: 0.32, echo: 0.25 }, (v) => {
    for (const [delay, from] of [[0, 740], [0.17, 554]]) {
      v.tone({ type: 'triangle', from, time: 0.16, gain: 0.45, delay, attack: 0.004 });
      v.tone({ type: 'sawtooth', from: from * 1.03, time: 0.12, gain: 0.1, delay, attack: 0.004 });
    }
  }),
  // 待ち時間が終わった合図
  blinkReady: (mix) => mix.play({ priority: WORLD, volume: 0.4, echo: 0.2 }, (v) => {
    v.tone({ from: 880, to: 1180, time: 0.12, gain: 0.35, attack: 0.01 });
  }),
  scanReady: (mix) => mix.play({ priority: WORLD, volume: 0.28, echo: 0.35 }, (v) => {
    v.tone({ from: 1050, time: 0.14, gain: 0.3, attack: 0.005 });
    v.tone({ from: 1570, time: 0.24, gain: 0.3, delay: 0.09, attack: 0.005 });
  }),
};

let mixer = null;
let volume = { master: 1, effects: 1 };

/** 音を出せるようにする。ブラウザの決まりで、クリックなどの操作の中から呼ぶ。 */
export async function unlockAudio() {
  try {
    if (!mixer) { mixer = new Mixer(new AudioContext()); mixer.setVolume(volume); }
    await mixer.context.resume();
  } catch { /* 音が出せない環境では無音で遊ぶ */ }
}

export function setVolume(next) {
  volume = next;
  mixer?.setVolume(next);
}

export function listen(ear, yaw) { mixer?.listen(ear, yaw); }

/** 鳴らす。音が止まっている間に頼まれた分は、後でまとめて鳴らないように捨てる。続く音は返り値の move と stop で動かす。 */
export const sounds = Object.fromEntries(Object.entries(recipes).map(([name, recipe]) =>
  [name, (options) => (mixer?.context.state === 'running' ? recipe(mixer, options) : null)]));

/** 自動確認用。今の音の状態。 */
export const audioState = () => mixer && { state: mixer.context.state, voices: mixer.voices.size, max: mixer.maxVoices,
  master: mixer.master.gain.value, effects: mixer.effects.gain.value };

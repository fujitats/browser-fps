// 効果音はその場で合成する(音声ファイルなし)。
let context = null;

export function unlockAudio() {
  try {
    context ??= new AudioContext();
    context.resume();
  } catch { /* 音が出せない環境では無音で遊ぶ */ }
}

function tone(type, from, to, seconds, volume, delay = 0) {
  if (!context) return;
  const t = context.currentTime + delay;
  const osc = context.createOscillator(), gain = context.createGain();
  osc.type = type;
  osc.frequency.setValueAtTime(from, t);
  osc.frequency.exponentialRampToValueAtTime(to, t + seconds);
  gain.gain.setValueAtTime(volume, t);
  gain.gain.exponentialRampToValueAtTime(0.001, t + seconds);
  osc.connect(gain).connect(context.destination);
  osc.start(t);
  osc.stop(t + seconds);
}

export const sounds = {
  shot: (volume = 1) => tone('sawtooth', 500, 60, 0.12, 0.12 * volume),
  // スコープの一発。低く長い音に、鋭い立ち上がりと余韻を重ねる
  heavyShot: (volume = 1) => {
    tone('sawtooth', 1800, 90, 0.08, 0.16 * volume);
    tone('square', 160, 32, 0.45, 0.22 * volume);
    tone('triangle', 90, 28, 0.9, 0.25 * volume, 0.05);
  },
  blink: () => tone('sine', 300, 1300, 0.14, 0.12),
  scan: () => { tone('sine', 700, 1500, 0.18, 0.1); tone('sine', 1500, 1500, 0.25, 0.06, 0.16); },
  scanned: () => { tone('triangle', 980, 940, 0.1, 0.16); tone('triangle', 740, 700, 0.16, 0.16, 0.13); },
  hit: () => tone('square', 1400, 900, 0.06, 0.08),
  hurt: () => tone('triangle', 220, 80, 0.2, 0.2),
  reload: () => { tone('square', 300, 200, 0.05, 0.08); tone('square', 420, 280, 0.05, 0.08, 1.2); },
  kill: () => { tone('square', 700, 700, 0.08, 0.08); tone('square', 1050, 1050, 0.12, 0.08, 0.08); },
};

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
  hit: () => tone('square', 1400, 900, 0.06, 0.08),
  hurt: () => tone('triangle', 220, 80, 0.2, 0.2),
  reload: () => { tone('square', 300, 200, 0.05, 0.08); tone('square', 420, 280, 0.05, 0.08, 1.2); },
  kill: () => { tone('square', 700, 700, 0.08, 0.08); tone('square', 1050, 1050, 0.12, 0.08, 0.08); },
};

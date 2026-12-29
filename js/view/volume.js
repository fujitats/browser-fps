// 音量の設定。全体と効果音の2つを 0〜100 で選び、ブラウザに覚える。
import { setVolume, sounds, unlockAudio } from './audio.js';

const DEFAULTS = { master: 80, effects: 80 };

// 保存を禁じたブラウザでは localStorage に触るだけで例外になる。覚えられないだけで、音量は変えられるようにする
function load(kind) {
  try {
    const saved = localStorage.getItem(`volume.${kind}`), value = Number(saved);
    return saved !== null && saved !== '' && value >= 0 && value <= 100 ? value : DEFAULTS[kind];
  } catch { return DEFAULTS[kind]; }
}
function save(kind) {
  try { localStorage.setItem(`volume.${kind}`, levels[kind]); } catch { /* 覚えられなくても続ける */ }
}

const levels = { master: load('master'), effects: load('effects') };
const sliders = document.querySelectorAll('.volume input'); // タイトルと一時停止の両方にある
function show() {
  setVolume({ master: levels.master / 100, effects: levels.effects / 100 });
  for (const slider of sliders) {
    slider.value = levels[slider.name];
    slider.nextElementSibling.textContent = levels[slider.name];
  }
}
for (const slider of sliders) {
  slider.oninput = () => { levels[slider.name] = Number(slider.value); save(slider.name); show(); };
  slider.onchange = async () => { await unlockAudio(); sounds.shot(); }; // 決めた音量を聞かせる
}
show();

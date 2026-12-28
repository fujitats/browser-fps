// 照準の形(点か、真ん中の空いた十字)の切り替え。選んだ形はブラウザに覚える。
const NAMES = { dot: '点', cross: '十字' };

// 保存を禁じたブラウザでは localStorage に触るだけで例外になる。覚えられないだけで、切り替えはできるようにする
function load() {
  try { return localStorage.getItem('reticle') === 'cross' ? 'cross' : 'dot'; } catch { return 'dot'; }
}
function save(shape) {
  try { localStorage.setItem('reticle', shape); } catch { /* 覚えられなくても続ける */ }
}

let shape = load();
function show() {
  document.getElementById('crosshair').className = shape;
  for (const button of document.querySelectorAll('.reticle')) {
    button.querySelector('i').className = shape; // ボタンの中の見本
    button.querySelector('b').textContent = NAMES[shape];
  }
}
for (const button of document.querySelectorAll('.reticle')) {
  button.onclick = () => { shape = shape === 'cross' ? 'dot' : 'cross'; save(shape); show(); };
}
show();

// タブを裏に回すと、ブラウザは画面の更新(requestAnimationFrame)を止める。Godot はそれで動いているので、部屋を作った人が
// 別のタブを見ると、全員の試合が止まり、用意の途中なら部屋ができず一覧にも出ない。用意の間と試合中だけ、裏でも止まらない Worker の時計で同じ更新を呼ぶ。
const native = window.requestAnimationFrame.bind(window), waiting = new Map();
window.requestAnimationFrame = (run) => {
  const id = native((time) => { if (waiting.delete(id)) run(time); });
  waiting.set(id, run);
  return id;
};
const cancel = window.cancelAnimationFrame.bind(window);
window.cancelAnimationFrame = (id) => { waiting.delete(id); cancel(id); };

const ticker = new Worker(URL.createObjectURL(new Blob(['setInterval(() => postMessage(0), 1000 / 60)'], { type: 'text/javascript' })));
ticker.onmessage = () => {
  if (!document.hidden || !(window.__preparing || window.__playing)) return;
  const due = [...waiting];
  waiting.clear();
  for (const [id, run] of due) { cancel(id); run(performance.now()); }
};

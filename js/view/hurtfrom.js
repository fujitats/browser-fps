// 撃たれた向き。照準のまわりの円の上に、撃った人のいた方を指す弧を短い時間だけ出す。文字は使わない。
const SVG = 'http://www.w3.org/2000/svg';
const FULL = 75; // この威力をまとめて受けると、最も濃く・長く・太くなる
const FADE = 0.5; // 消えていくのにかける秒
const STEP = 1.5; // 目の高さがこれより違う相手から撃たれたら、上は外側・下は内側に細い弧を足す
const HERE = 0.5; // 水平の差がこれより小さければ、向きは決まらない。弧の代わりに輪を出し、上下だけを伝える
const HERE_STEP = 0.5; // そのときに上下を分ける、目の高さの差

/** 今の視線から見た from の向き(ラジアン)。0 = 正面、時計回りに増え、右が π/2、真後ろが ±π。 */
export function directionTo(eye, yaw, from) {
  const turn = yaw - Math.atan2(eye[0] - from[0], eye[2] - from[2]);
  return Math.atan2(Math.sin(turn), Math.cos(turn));
}

/** 受けた威力の強さ。0〜1。 */
const strength = (amount) => Math.min(1, amount / FULL);

// 真上を中心に、左右 half ラジアンずつの弧と、同じ半径の輪。どちらか一方だけを見せる
function shapes(name, radius, half) {
  const circle = document.createElementNS(SVG, 'circle');
  circle.setAttribute('r', radius);
  circle.setAttribute('class', name);
  const path = document.createElementNS(SVG, 'path'), x = radius * Math.sin(half), y = -radius * Math.cos(half);
  path.setAttribute('d', `M ${-x} ${y} A ${radius} ${radius} 0 0 1 ${x} ${y}`);
  path.setAttribute('class', name);
  return [path, circle];
}

export class HurtFrom {
  constructor(root) {
    this.root = root;
    this.clear();
  }

  clear() {
    this.marks = new Map(); // 撃った人の番号 -> { el, from, amount, left }
    this.root.replaceChildren();
  }

  /** from は撃った時点の目の位置。同じ人に続けて撃たれたら、1つの弧を強くして新しい位置へ移す。 */
  add(by, from, amount) {
    let mark = this.marks.get(by);
    if (!mark) {
      const el = document.createElementNS(SVG, 'svg');
      el.setAttribute('viewBox', '-60 -60 120 120');
      el.append(...shapes('main', 50, 0.38), ...shapes('above', 57, 0.2), ...shapes('below', 43, 0.2));
      this.root.append(el);
      this.marks.set(by, mark = { el, amount: 0 });
    }
    mark.from = from;
    mark.amount = Math.min(FULL, mark.amount + amount);
    mark.left = 1 + strength(mark.amount);
  }

  /** 撃たれた場所は動かさず、自分の今の位置と向きから毎コマ向きを出し直す。 */
  update(eye, yaw, dt) {
    for (const [by, mark] of this.marks) {
      mark.left -= dt;
      if (mark.left <= 0) { mark.el.remove(); this.marks.delete(by); continue; }
      const power = strength(mark.amount), rise = mark.from[1] - eye[1];
      const here = Math.hypot(mark.from[0] - eye[0], mark.from[2] - eye[2]) < HERE, step = here ? HERE_STEP : STEP;
      mark.el.style.transform = here ? '' : `rotate(${directionTo(eye, yaw, mark.from)}rad)`;
      mark.el.style.opacity = (0.5 + 0.5 * power) * Math.min(1, mark.left / FADE);
      mark.el.style.setProperty('--width', 4 + 4 * power);
      mark.el.setAttribute('class', `${here ? 'here' : ''} ${rise > step ? 'high' : rise < -step ? 'low' : ''}`.trim());
    }
  }
}

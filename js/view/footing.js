// 足元の様子。マップに書き足さず、箱の形だけから読むので、マップを作り直してもそのまま使える。
import { BOXES } from '../core/map.js';
import { RULES } from '../core/rules.js';
import { above } from '../core/physics.js';

/**
 * 足元の床。height は床から足までの高さ、floor は材質、indoor は頭の上に屋根があるか。
 * ground: 地面、block: 地面から積まれた箱や段、deck: 下が空いた板(橋・屋上・上の階)
 */
export function footing(p) {
  let top = 0, floor = 'ground', indoor = false;
  for (const b of BOXES) {
    if (!above(p, b)) continue;
    // 階段の途中では、滑らかに補った位置が段より少し低いことがある
    if (b.max[1] > top && b.max[1] <= p.y + RULES.stepHeight) { top = b.max[1]; floor = b.min[1] > 0.3 ? 'deck' : 'block'; }
    if (b.min[1] > p.y + 1) indoor = true;
  }
  return { height: p.y - top, floor, indoor };
}

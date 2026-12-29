// 能力のアイコンに出す状態の計算。画面の部品には触らない。
import { RULES } from '../core/rules.js';
import { SCAN } from '../core/scan.js';

const share = (left, whole) => Math.max(0, Math.min(1, left / whole));

/**
 * state は ready(使える) / active(効果中) / cooling(待ち時間中) / off(倒れていて使えない)。
 * fill は縁を塗る割合。待ち時間中は 0 から 1 へ戻り、効果中は 1 から 0 へ減る。seconds は画面に出す残り秒数(0 なら出さない)。
 */
function ability({ alive, wait, interval, effect = 0, effectTime = 1 }) {
  if (alive && effect > 0) return { state: 'active', fill: share(effect, effectTime), seconds: 0 };
  return { state: !alive ? 'off' : wait > 0 ? 'cooling' : 'ready', fill: 1 - share(wait, interval), seconds: Math.ceil(wait) };
}

/** 透視。effect は影が見えている残り秒数。倒れている間も待ち時間は進む。 */
export const scanAbility = ({ alive, wait, effect }) => ability({ alive, wait, interval: SCAN.interval, effect, effectTime: SCAN.showTime });

/** ブリンク。uses は今使える回数(ためられるのは1回)。倒れると待ち時間は止まり、復活で消えるので、倒れている間は秒数を出さない。 */
export function blinkAbility({ alive, wait }) {
  const now = ability({ alive, wait: alive ? wait : 0, interval: RULES.blinkInterval });
  return { ...now, uses: now.state === 'ready' ? 1 : 0 };
}

/** 使えるようになった瞬間か。最初の表示(before なし)では光らせない。 */
export const becameReady = (before, now) => !!before && before.state !== 'ready' && now.state === 'ready';

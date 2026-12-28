// 参加者から部屋の親へ届くメッセージの検査。相手の画面は信用しない。
import { HALF } from './map.js';

export const PROTOCOL = 5; // 2: 姿勢(crouch, sliding)、3: スコープの一発(scoped)と威力(amount)、5: サーチ(scan)を足した。4 は高低差のあるマップで使う

const num = (v, min, max) => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;

export function cleanName(name) {
  const s = typeof name === 'string' ? name.replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, 12) : '';
  return s || 'プレイヤー';
}

/** 位置・向き・姿勢・何回目の命か。おかしな値があれば null。 */
function parsePose(m) {
  if (!num(m.x, -HALF, HALF) || !num(m.y, 0, 20) || !num(m.z, -HALF, HALF) ||
    !num(m.yaw, -1e6, 1e6) || !num(m.pitch, -1.6, 1.6) || !Number.isInteger(m.life) ||
    !num(m.crouch, 0, 1) || typeof m.sliding !== 'boolean') return null;
  return { x: m.x, y: m.y, z: m.z, yaw: m.yaw, pitch: m.pitch, crouch: m.crouch, sliding: m.sliding, life: m.life };
}

/** 正しければ必要な欄だけを写して返し、そうでなければ null。 */
export function parseGuestMessage(m) {
  if (!m || typeof m !== 'object') return null;
  switch (m.type) {
    case 'hello':
      return { type: 'hello', version: m.version, name: cleanName(m.name) };
    case 'state': {
      const pose = parsePose(m);
      return pose && { type: 'state', ...pose };
    }
    case 'fire': {
      const pose = parsePose(m);
      return pose && num(m.viewTime, 0, 1e9) && typeof m.scoped === 'boolean' ? { type: 'fire', ...pose, viewTime: m.viewTime, scoped: m.scoped } : null;
    }
    case 'reload':
      return Number.isInteger(m.life) ? { type: 'reload', life: m.life } : null;
    case 'scan':
      return Number.isInteger(m.life) ? { type: 'scan', life: m.life } : null;
    default:
      return null;
  }
}

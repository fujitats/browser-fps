// 参加者から部屋の親へ届くメッセージの検査。相手の画面は信用しない。
import { BOXES, HALF } from './map.js';

export const PROTOCOL = 4; // 2: 姿勢(crouch, sliding)、3: スコープの一発(scoped)と威力(amount)、4: 高低差のあるマップと、段を上り下りする途中の目のずれ(stepOffset)

const num = (v, min, max) => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;

export function cleanName(name) {
  const s = typeof name === 'string' ? name.replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, 12) : '';
  return s || 'プレイヤー';
}

/** 位置・向き・姿勢・何回目の命か。おかしな値があれば null。 */
function parsePose(m) {
  if (!num(m.x, -HALF, HALF) || !num(m.y, 0, 20) || !num(m.z, -HALF, HALF) ||
    !num(m.yaw, -1e6, 1e6) || !num(m.pitch, -1.6, 1.6) || !Number.isInteger(m.life) ||
    !num(m.crouch, 0, 1) || typeof m.sliding !== 'boolean' || !num(m.stepOffset ?? 0, -0.6, 0.6)) return null;
  return { x: m.x, y: m.y, z: m.z, yaw: m.yaw, pitch: m.pitch, crouch: m.crouch, sliding: m.sliding, stepOffset: m.stepOffset ?? 0, life: m.life };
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
    case 'unguard':
      return Number.isInteger(m.life) ? { type: 'unguard', life: m.life } : null;
    case 'scan': {
      const pose = parsePose(m);
      return pose && { type: 'scan', ...pose };
    }
    default:
      return null;
  }
}

/** 番号・足した機能の名前・地形から作る版。別々に作った変更が同じ番号を選んでも、中身が違えば違う版になる。 */
export function versionOf(protocol, features, boxes) {
  let hash = 0;
  for (const c of JSON.stringify([HALF, boxes.map((b) => [b.min, b.max])])) hash = (Math.imul(hash, 31) + c.charCodeAt(0)) >>> 0;
  return [protocol, ...features, `map${hash.toString(36)}`].join('+');
}

// 部屋に入るときに比べる版。通信の形を変えたら、PROTOCOL を上げるか、ここに名前を足す。地形の違いは自動で分かる
export const VERSION = versionOf(PROTOCOL, ['scan', 'hitfrom', 'guard'], BOXES);

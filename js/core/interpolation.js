// 届いた状態の間を補って、少し過去の時点を滑らかに描く。
export const INTERP_DELAY = 0.1;

export class SnapshotBuffer {
  constructor() {
    this.list = [];
    this.offset = null; // 親の時刻 − 自分の時刻
  }

  push(snapshot, now) {
    const offset = snapshot.time - now;
    // 早く届いた知らせほど正確。遅れた知らせにはゆっくり合わせる
    if (this.offset === null || offset > this.offset || this.offset - offset > 1) this.offset = offset;
    else this.offset += (offset - this.offset) * 0.02;
    this.list.push(snapshot);
    if (this.list.length > 60) this.list.shift();
  }

  get latest() { return this.list[this.list.length - 1] ?? null; }

  viewTime(now) { return Math.max(0, now + (this.offset ?? 0) - INTERP_DELAY); }

  sample(now) {
    const t = this.viewTime(now);
    let a = this.list[0], b = this.list[0];
    for (const s of this.list) {
      b = s;
      if (s.time >= t) break;
      a = s;
    }
    if (!b) return [];
    const k = Math.max(0, Math.min(1, (t - a.time) / (b.time - a.time || 1)));
    const before = new Map(a.players.map((p) => [p.id, p]));
    return b.players.map((p) => {
      const q = before.get(p.id);
      if (!q || q.life !== p.life) return p;
      let turn = p.yaw - q.yaw;
      turn = Math.atan2(Math.sin(turn), Math.cos(turn));
      return {
        ...p,
        x: q.x + (p.x - q.x) * k, y: q.y + (p.y - q.y) * k, z: q.z + (p.z - q.z) * k,
        yaw: q.yaw + turn * k, pitch: q.pitch + (p.pitch - q.pitch) * k,
        crouch: q.crouch + (p.crouch - q.crouch) * k,
      };
    });
  }
}

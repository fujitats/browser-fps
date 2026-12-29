// 1試合の音のきっかけ。届いた知らせと、自分と相手の動きの変わり目から、どの音をどこで鳴らすかを決める。
import { RULES } from '../core/rules.js';
import { eyeHeight, rayMap } from '../core/physics.js';
import { sounds } from './audio.js';
import { footing } from './footing.js';

const STRIDE = { stepWalk: 2.1, stepSprint: 2.8, stepCrouch: 1.5 }; // 1歩で進む距離(m)
const gait = (crouch, speed) => (crouch > 0.5 ? 'stepCrouch' : speed > (RULES.walkSpeed + RULES.sprintSpeed) / 2 ? 'stepSprint' : 'stepWalk');
/** 着地の強さ。その場のジャンプで約0.3、3m 落ちると約0.6、7m で約0.9。しゃがんで受ければ弱まる。 */
const landing = (fall, crouch) => Math.max(0, Math.min(1, (fall - 2) / 16)) * (1 - 0.4 * crouch);
const STOREY = 1.5; // これより高低差があれば、上や下の階として鳴らし分ける

const PACE_SECONDS = 0.25; // 歩きかダッシュかは、この長さの平均の速さで決める。1コマの速さは、位置の更新の揺れで大きく変わる
const REST_SECONDS = 0.4; // これより長く動かなければ、立ち止まったとみなす

/** 進んだ距離をため、1歩ぶんになったら鳴らす。ためた距離は止まっても捨てないので、小刻みに止まっても足音は消せない。 */
class Steps {
  constructor() {
    this.walked = STRIDE.stepWalk / 2; // 歩き出してすぐ鳴るように、半歩ためておく
    this.left = false;
    this.rest = 0;
    this.recent = []; // 最近の [進んだ距離, かかった秒]
  }

  /** where() は、鳴らすときにだけ足元を調べるための関数。 */
  add(distance, dt, crouch, where) {
    this.recent.push([distance, dt]);
    let far = 0, time = 0;
    for (const [d, s] of this.recent) { far += d; time += s; }
    while (this.recent.length > 1 && time - this.recent[0][1] >= PACE_SECONDS) { const [d, s] = this.recent.shift(); far -= d; time -= s; }
    if (distance < 1e-4) {
      this.rest += dt;
      if (this.rest < REST_SECONDS) return;
      this.walked = Math.max(this.walked, STRIDE.stepWalk / 2);
      this.recent = []; // 次の歩き出しの速さに、立ち止まっていた時間を混ぜない
      return;
    }
    this.rest = 0;
    this.walked += distance;
    const kind = gait(crouch, far / time);
    if (this.walked < STRIDE[kind]) return;
    this.walked = Math.min(this.walked - STRIDE[kind], STRIDE[kind] / 2); // 余りは次の1歩に回す
    this.left = !this.left;
    sounds[kind]({ ...where(), left: this.left });
  }
}

export class Soundscape {
  constructor() {
    this.me = null; // 前の更新での自分
    this.mySteps = new Steps();
    this.players = new Map(); // 相手ごとの、前のコマの様子
    this.bursts = new Map(); // 相手ごとの連射の度合い
    this.shots = new Map(); // まだ着弾の音を決めていない射撃
  }

  /** 相手の足元で鳴る音の、位置・床・聞こえ方。 */
  from(p) {
    const at = [p.x, p.y + 0.2, p.z], { floor, indoor } = footing(p);
    if (!this.me) return { at, floor, indoor };
    // 足元は低い箱でも隠れるので、壁や床に遮られているかは腰の高さで見る
    const { ear } = this.me, way = [p.x - ear[0], p.y + 0.9 - ear[1], p.z - ear[2]], far = Math.hypot(...way) || 1;
    const rise = p.y - this.me.y;
    return { at, floor, indoor, blocked: rayMap(ear, way.map((v) => v / far)) < far, level: Math.abs(rise) > STOREY ? Math.sign(rise) : 0 };
  }

  /** 相手の連射の度合い。0.4秒より空いたら戻る。 */
  heat(id) {
    const now = performance.now(), last = this.bursts.get(id);
    const count = last && now - last.at < 400 ? last.count + 1 : 0;
    this.bursts.set(id, { at: now, count });
    return Math.min(1, count * RULES.spreadPerShot);
  }

  event(e, myId) {
    const mine = e.by === myId;
    if (e.type === 'shot') {
      if (!mine) sounds[e.scoped ? 'heavyShot' : 'shot']({ at: e.from, heat: this.heat(e.by) });
      const shot = { part: 'impactWall', at: e.to };
      this.shots.set(e.by, shot);
      // 命中の知らせは射撃のすぐ後に続けて届くので、それを見てから着弾の音を決める
      queueMicrotask(() => {
        const far = Math.hypot(...e.to.map((v, i) => v - e.from[i])) >= RULES.range - 0.01; // 空へ飛んだ弾
        if (shot.part && !far) sounds[shot.part]({ at: shot.at });
      });
    } else if (e.type === 'hit') {
      const shot = this.shots.get(e.by);
      if (shot) shot.part = e.target === myId ? null : e.head ? 'impactHead' : 'impactBody'; // 自分が受けた分は hurt が鳴る
      if (mine) sounds.hit({ head: e.head });
    } else if (e.type === 'kill') {
      if (mine) sounds.kill();
    } else if (e.type === 'scan') {
      if (e.marks) sounds.scan();
    } else if (e.type === 'scanned') {
      sounds.scanned();
    }
  }

  /** 自分の動き。体を1回進めるたびに呼ぶ。status = { life, alive, hp, scoping, scanWait } */
  own(body, status, dt) {
    const last = this.me;
    const { x, y, z, vy, onGround, crouch, sliding, blinkWait } = body;
    const here = () => { const { floor, indoor } = footing(body); return { floor, indoor }; };
    this.me = { x, y, z, ear: [x, eyeHeight(body), z], vy, onGround, crouch, sliding, blinkWait, ...status };
    if (status.life > 0 && status.life !== last?.life) { this.endSlide(); sounds.respawn(); return; }
    if (!last) return;
    if (last.scanWait > 0 && status.scanWait === 0) sounds.scanReady();
    if (!status.alive) {
      if (last.alive) { this.endSlide(); sounds.death(); }
      return;
    }
    if (status.hp < last.hp) sounds.hurt({ amount: last.hp - status.hp });
    if (status.scoping !== last.scoping) sounds.scope({ out: !status.scoping });

    if (last.onGround && !onGround && vy > 0) sounds.jump(here());
    if (blinkWait > last.blinkWait) sounds.blink();
    else if (last.blinkWait > 0 && blinkWait === 0) sounds.blinkReady();
    if (!last.onGround && onGround && last.vy < -2) sounds.land({ ...here(), strength: landing(-last.vy, crouch) });
    if (sliding && !last.sliding) this.slide = sounds.slide(here());
    else if (!sliding && last.sliding) this.endSlide();
    else if (!sliding && crouch > 0 && last.crouch === 0) sounds.crouch();
    else if (crouch < 1 && last.crouch === 1) sounds.crouch({ up: true });
    if (onGround && !sliding) this.mySteps.add(Math.hypot(x - last.x, z - last.z), dt, crouch, here);
  }

  endSlide() { this.slide?.stop(); this.slide = null; }

  /** 相手の動き。画面に映した位置から読むので、見た目と音がずれない。now は秒。 */
  others(players, myId, now) {
    const seen = new Set();
    for (const p of players) {
      if (p.id === myId || !p.alive) continue;
      seen.add(p.id);
      const last = this.players.get(p.id), where = () => this.from(p);
      const dt = last ? now - last.now : 0;
      if (last && dt <= 0) continue;
      const flat = last ? Math.hypot(p.x - last.x, p.z - last.z) : 0, rise = last ? p.y - last.y : 0;
      // 復活や、通信が途切れた後の飛び移りは、動きとして扱わない
      if (!last || last.life !== p.life || Math.hypot(flat, rise) > 2.5) {
        last?.slide?.stop();
        this.players.set(p.id, { x: p.x, y: p.y, z: p.z, life: p.life, crouch: p.crouch, now, steps: new Steps(), air: false, fall: 0, rush: 0, slide: null, slid: 0 });
        continue;
      }
      const gap = footing(p).height;
      if (!last.air && gap > 0.5) {
        last.air = true;
        last.fall = 0;
        if (rise / dt > 2) sounds.jump(where());
      } else if (last.air && gap < 0.15) {
        last.air = false;
        if (last.fall > 2) sounds.land({ ...where(), strength: landing(last.fall, p.crouch) });
      }
      if (last.air) last.fall = Math.max(last.fall, -rise / dt);

      // ブリンクの知らせは届かないので、続けて走りより速く動いたことで見分ける。高い所から落ちるときも速いので、下向きは数えない
      if (Math.hypot(flat, Math.max(0, rise)) / dt > 16) {
        if (last.rush < 0.04 && last.rush + dt >= 0.04) sounds.blink({ at: where().at });
        last.rush += dt;
      } else last.rush = 0;

      if (p.sliding) {
        // 遠くで滑り始めたときは鳴らないので、範囲に入るまで頼み直し、入ったところから残りの時間を鳴らす
        last.slid = last.sliding ? last.slid + dt : 0;
        last.slide ??= sounds.slide({ ...where(), elapsed: last.slid });
      } else if (last.sliding) { last.slide?.stop(); last.slide = null; }
      else if (p.crouch > 0 && last.crouch === 0) sounds.crouch(where());
      else if (p.crouch < 1 && last.crouch === 1) sounds.crouch({ ...where(), up: true });
      last.slide?.move([p.x, p.y + 0.2, p.z]);
      if (!last.air && !p.sliding) last.steps.add(flat, dt, p.crouch, where);
      Object.assign(last, { x: p.x, y: p.y, z: p.z, crouch: p.crouch, sliding: p.sliding, now });
    }
    for (const [id, last] of this.players) if (!seen.has(id)) { last.slide?.stop(); this.players.delete(id); }
  }
}

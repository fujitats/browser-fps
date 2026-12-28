// ゲームの数値と、武器の状態。描画・通信・画面を知らない。
export const RULES = Object.freeze({
  maxHp: 100,
  bodyDamage: 25,
  headDamage: 50,
  // 距離による威力の減り方。falloffStart m までは満額、falloffEnd m 以上は falloffMin 倍
  falloffStart: 15,
  falloffEnd: 40,
  falloffMin: 0.4,
  magazine: 12,
  fireInterval: 0.18,
  reloadTime: 1.4,
  respawnDelay: 3,
  maxHumans: 6,
  soloBots: 3,
  roomBots: 2,
  walkSpeed: 6,
  sprintSpeed: 9,
  crouchSpeed: 3,
  crouchTime: 0.12, // 立つ・しゃがむの切り替えにかかる秒
  slideSpeed: 10.5, // 滑り出しの速さ。slideFriction ずつ落ち、crouchSpeed まで落ちたら終わる
  slideFriction: 7,
  slideInterval: 1.5, // 続けて滑って走るより速くならないための間隔
  jumpSpeed: 7,
  blinkSpeed: 24, // 空中でもう一度跳ぶと、blinkTime 秒だけこの速さになる
  blinkTime: 0.15,
  blinkCarry: 3, // ブリンクの終わりに残る、上下の速さの上限
  blinkInterval: 2,
  gravity: 20,
  range: 100,
});

/** 弾1発の威力。distance は撃った場所から当たった場所まで。 */
export function bulletDamage(head, distance) {
  const far = Math.max(0, Math.min(1, (distance - RULES.falloffStart) / (RULES.falloffEnd - RULES.falloffStart)));
  return Math.round((head ? RULES.headDamage : RULES.bodyDamage) * (1 - far * (1 - RULES.falloffMin)));
}

/** 武器。burst は、通信の揺らぎで射撃がまとめて届いても受け付ける数(部屋の親の側だけ 1 より大きくする)。 */
export class Weapon {
  constructor(burst = 1) {
    this.burst = burst;
    this.refill();
  }

  refill() {
    this.ammo = RULES.magazine;
    this.reloadLeft = 0;
    this.credit = this.burst;
  }

  get reloading() { return this.reloadLeft > 0; }

  update(dt) {
    this.credit = Math.min(this.burst, this.credit + dt / RULES.fireInterval);
    if (this.reloadLeft > 0) {
      this.reloadLeft -= dt;
      if (this.reloadLeft <= 0) { this.reloadLeft = 0; this.ammo = RULES.magazine; }
    }
  }

  /** 撃てたら使った弾の数、撃てなければ 0 を返す。all なら残弾をすべて使う。grace 秒以内に終わるリロードは、終わったことにして撃つ。 */
  tryFire(grace = 0, all = false) {
    if (this.reloading && this.reloadLeft <= grace) { this.reloadLeft = 0; this.ammo = RULES.magazine; }
    if (this.reloading || this.ammo <= 0 || this.credit < 1) return 0;
    const bullets = all ? this.ammo : 1;
    this.credit -= 1;
    this.ammo -= bullets;
    return bullets;
  }

  startReload() {
    if (this.reloading || this.ammo === RULES.magazine) return false;
    this.reloadLeft = RULES.reloadTime;
    return true;
  }
}

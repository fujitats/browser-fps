// ゲームの数値と、武器の状態。描画・通信・画面を知らない。
export const RULES = Object.freeze({
  maxHp: 100,
  bodyDamage: 25,
  headDamage: 50,
  // 距離による威力の減り方。falloffStart m までは満額、falloffEnd m 以上は falloffMin 倍
  falloffStart: 15,
  falloffEnd: 40,
  falloffMin: 0.4,
  // 連射による弾の散らばり。1発ごとに増え、撃つのを止めて spreadDelay 秒たつと戻り始める
  spreadMax: 0.06, // 最も広がったときの角度(ラジアン)
  spreadPerShot: 0.14, // 1発で増える割合
  spreadDelay: 0.25,
  spreadRecover: 2, // 1秒で戻る割合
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
  blinkInterval: 2,
  gravity: 20,
  stepHeight: 0.45, // 跳ばずに上り下りできる段差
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
    this.heat = 0; // 連射の度合い(0〜1)
    this.idle = 0; // 最後に撃ってからの秒
  }

  /** 次の弾が散らばる角度(ラジアン)。 */
  get spread() { return this.heat * RULES.spreadMax; }

  get reloading() { return this.reloadLeft > 0; }

  update(dt) {
    this.credit = Math.min(this.burst, this.credit + dt / RULES.fireInterval);
    this.idle += dt;
    if (this.idle > RULES.spreadDelay) this.heat = Math.max(0, this.heat - RULES.spreadRecover * dt);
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
    this.heat = Math.min(1, this.heat + RULES.spreadPerShot);
    this.idle = 0;
    return bullets;
  }

  startReload() {
    if (this.reloading || this.ammo === RULES.magazine) return false;
    this.reloadLeft = RULES.reloadTime;
    return true;
  }
}

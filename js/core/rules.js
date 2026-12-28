// ゲームの数値と、武器の状態。描画・通信・画面を知らない。
export const RULES = Object.freeze({
  maxHp: 100,
  bodyDamage: 25,
  headDamage: 50,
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
  gravity: 20,
  range: 100,
  spreadMax: 0.05, // 撃ち続けたときに弾が散る半径(ラジアン)。10m 先で約50cm
  spreadPerShot: 1 / 8, // 1発ごとの広がり。8発で最大になる
  spreadDelay: 0.3, // 最後に撃ってから戻り始めるまでの秒。fireInterval より長くし、射撃の届く間隔が揺れても連射中は戻さない
  spreadRecovery: 2.5, // 1秒に戻る割合。最大からは0.4秒で戻りきる
  spreadCrouch: 0.6, // しゃがみきったときの倍率
  spreadAir: 1.5, // 空中の倍率
});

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
    this.heat = 0; // 連射の度合い。0 = まっすぐ飛ぶ、1 = 最も散る
    this.shotHeat = 0; // 今撃った弾に効く度合い(その弾で増える前の heat)
    this.sinceShot = Infinity;
  }

  get reloading() { return this.reloadLeft > 0; }

  update(dt) {
    this.credit = Math.min(this.burst, this.credit + dt / RULES.fireInterval);
    this.sinceShot += dt;
    const cooling = Math.min(dt, this.sinceShot - RULES.spreadDelay); // この dt のうち、戻り始めてからの分
    if (cooling > 0) this.heat = Math.max(0, this.heat - cooling * RULES.spreadRecovery);
    if (this.reloadLeft > 0) {
      this.reloadLeft -= dt;
      if (this.reloadLeft <= 0) { this.reloadLeft = 0; this.ammo = RULES.magazine; }
    }
  }

  /** grace 秒以内に終わるリロードは、終わったことにして撃つ。 */
  tryFire(grace = 0) {
    if (this.reloading && this.reloadLeft <= grace) { this.reloadLeft = 0; this.ammo = RULES.magazine; }
    if (this.reloading || this.ammo <= 0 || this.credit < 1) return false;
    this.credit -= 1;
    this.ammo -= 1;
    this.shotHeat = this.heat;
    this.heat = Math.min(1, this.heat + RULES.spreadPerShot);
    this.sinceShot = 0;
    return true;
  }

  startReload() {
    if (this.reloading || this.ammo === RULES.magazine) return false;
    this.reloadLeft = RULES.reloadTime;
    return true;
  }
}

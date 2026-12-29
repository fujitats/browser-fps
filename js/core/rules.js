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
  guardTime: 5, // 復活してから無敵でいられる秒。左右どちらかのクリックか、撃った時点で先に終わる
  maxHumans: 6,
  soloBots: 3,
  roomBots: 2,
  walkSpeed: 6,
  sprintSpeed: 9,
  crouchSpeed: 3,
  stepHeight: 0.45, // 跳ばずに上り下りできる段差
  crouchTime: 0.12, // 立つ・しゃがむの切り替えにかかる秒
  slideSpeed: 10.5, // 滑り出しの速さ。slideFriction ずつ落ち、crouchSpeed まで落ちたら終わる
  slideFriction: 7,
  slideInterval: 1.5, // 続けて滑って走るより速くならないための間隔
  jumpSpeed: 7,
  blinkSpeed: 24, // 空中でもう一度跳ぶと、blinkTime 秒だけこの速さになる
  blinkTime: 0.15,
  blinkCarry: 2, // ブリンクの終わりに残る、上下の速さの上限。跳ぶ高さ・ブリンクの距離と合わせて、地面から5m未満に収まる値
  blinkInterval: 2,
  gravity: 20,
  range: 100,
  spreadMax: 0.05, // 撃ち続けたときに弾が散る半径(ラジアン)。10m 先で約50cm
  spreadPerShot: 1 / 8, // 1発ごとの広がり。8発で最大になる
  spreadDelay: 0.3, // 最後に撃ってから戻り始めるまでの秒。fireInterval より長くし、射撃の届く間隔が揺れても連射中は戻さない
  spreadRecovery: 2.5, // 1秒に戻る割合。最大からは0.4秒で戻りきる
  spreadCrouch: 0.6, // しゃがみきったときの倍率
  spreadAir: 1.5, // 空中の倍率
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

  /** 撃てたら使った弾の数、撃てなければ 0 を返す。all なら残弾をすべて使う。grace 秒以内に終わるリロードは、終わったことにして撃つ。 */
  tryFire(grace = 0, all = false) {
    if (this.reloading && this.reloadLeft <= grace) { this.reloadLeft = 0; this.ammo = RULES.magazine; }
    if (this.reloading || this.ammo <= 0 || this.credit < 1) return 0;
    const bullets = all ? this.ammo : 1;
    this.credit -= 1;
    this.ammo -= bullets;
    this.shotHeat = this.heat;
    this.heat = Math.min(1, this.heat + RULES.spreadPerShot);
    this.sinceShot = 0;
    return bullets;
  }

  startReload() {
    if (this.reloading || this.ammo === RULES.magazine) return false;
    this.reloadLeft = RULES.reloadTime;
    return true;
  }
}

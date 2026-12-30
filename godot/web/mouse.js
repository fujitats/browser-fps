// マウスの固定(ポインターロック)を、動きをマウスから直接読む方式(unadjustedMovement)で頼む。
// ふつうの方式の Windows の Chrome や Edge は、見えないポインターの位置の差で動きを読み、端に近づくと真ん中へ戻す。
// 戻せない環境では、ポインターが画面の端で止まり、その向きに視点が回らなくなる。
const request = Element.prototype.requestPointerLock;
let direct = true; // 直接読む方式を使うか。使えないと分かったら、ページを閉じるまでふつうの方式にする

Element.prototype.requestPointerLock = async function () {
  try {
    if (direct) {
      try { return await request.call(this, { unadjustedMovement: true }); } catch (e) {
        if (e?.name !== 'NotSupportedError') throw e;
        direct = false;
      }
    }
    await request.call(this);
  } catch { /* 断られたら、ゲーム(main.gd)が頼み直し、クリックするように知らせる */ }
};

// リモート操作やペンのように、動いた量ではなく場所を送ってくるマウスは、直接読む方式では画面の端で止まる。
// 端では動きが0の知らせだけが続くので、続いたらふつうの方式に戻す。ボタンの上げ下げでも0の知らせが来るので、それは数えない
const STUCK = 20;
let still = 0, buttons = 0;
addEventListener('pointermove', (e) => {
  const locked = document.pointerLockElement;
  still = direct && locked && !e.movementX && !e.movementY && e.buttons === buttons ? still + 1 : 0;
  buttons = e.buttons;
  if (still < STUCK) return;
  still = 0;
  direct = false;
  locked.requestPointerLock();
}, true);

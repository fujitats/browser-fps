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
// 端では動きが0の知らせだけが続くので、1回の固定の間に続いたら、固定したままふつうの方式に変える。ボタンの上げ下げでも0の知らせが来るので、それは数えない
const STUCK = 20, RETRY_MS = 1000, TRIES = 3;
let still = 0, buttons = 0, hold = 0, changing = false, refused = 0, next = 0;
document.addEventListener('pointerlockchange', () => { hold++; still = buttons = refused = next = 0; });
addEventListener('pointermove', (e) => {
  const locked = document.pointerLockElement;
  still = direct && locked && !e.movementX && !e.movementY && e.buttons === buttons ? still + 1 : 0;
  buttons = e.buttons;
  if (still >= STUCK && !changing && performance.now() >= next) change(locked);
}, true);

async function change(locked) {
  const mine = hold;
  still = 0;
  changing = true;
  try { await request.call(locked); } catch {
    if (mine !== hold) return; // 前の固定への答えが遅れて届いた。今の固定の頼み方は変えない
    if (++refused < TRIES) { next = performance.now() + RETRY_MS; return; }
    document.exitPointerLock(); // 外すと一時停止になり、「ゲームに戻る」でふつうの方式で固定できる
  } finally { changing = false; }
  direct = false;
}

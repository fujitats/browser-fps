// サーチ(E キー)。使えるかどうかと、誰の位置を渡すかを決める。動くのは試合の正本(world.js)の中だけ。
export const SCAN = Object.freeze({
  range: 25, // 届く距離(m)。向きと壁は関係ない
  showTime: 3, // 見つけた位置を表示する秒
  interval: 12, // 使ってから、次に使えるまでの秒。倒されても戻らない
});

/**
 * 結果は、使った人だけに届く知らせ(only)にする。位置は押した瞬間のもので、その後の動きは渡さない。
 * まだ使えないときは marks を null にし、残りの待ち時間だけを返す。
 */
export function scan(world, user) {
  const left = user.scanReadyAt - world.time;
  if (left > 0) {
    world.events.push({ type: 'scan', only: user.id, wait: left, marks: null });
    return;
  }
  user.scanReadyAt = world.time + SCAN.interval;
  const found = [...world.players.values()].filter((p) => p !== user && p.alive &&
    Math.hypot(p.x - user.x, p.y - user.y, p.z - user.z) <= SCAN.range);
  world.events.push({ type: 'scan', only: user.id, wait: SCAN.interval,
    marks: found.map((p) => ({ id: p.id, life: p.life, x: p.x, y: p.y, z: p.z, crouch: p.crouch })) });
  // 見られた人には、見られたことだけを知らせる。誰がどこから見たかは渡さない
  for (const p of found) if (!p.bot) world.events.push({ type: 'scanned', only: p.id });
}

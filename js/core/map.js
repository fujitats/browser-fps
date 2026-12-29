// マップは直方体の集まり。x, z は中心、y は下面の高さ。
// ボットは1m の升目の真ん中(x.5)を歩く。面が真ん中からちょうど体の半径(0.4)にあると、わずかなずれで引っかかる。
// 西側だけを書き、東側は中心のまわりに180度回して作る(どちらの側でも有利不利がない)。
export const HALF = 22;

const box = (x, z, w, d, h, color, y = 0) => ({
  min: [x - w / 2, y, z - d / 2],
  max: [x + w / 2, y + h, z + d / 2],
  color,
});
const span = (x0, x1, z0, z1, y0, y1, color) => ({ min: [x0, y0, z0], max: [x1, y1, z1], color });
const turned = (b) => ({ min: [-b.max[0], b.min[1], -b.max[2]], max: [-b.min[0], b.max[1], -b.min[2]], color: b.color });

const WALL = 0x46536e, CRATE = 0xb9824a, BLOCK = 0x6f8f9f, TOWER = 0x8a6fa8, HOUSE = 0xa9a08c, ROOF = 0x9a5a48, STAIR = 0x8c94a3, DECK = 0x7d6a52;

const FLOOR = 3.3, THICK = 0.4; // 1階ぶんの高さと、壁の厚さ
const LEVEL2 = FLOOR, TOP = FLOOR * 2; // 2階の床・橋と、いちばん高い屋上
const SLAB = 0.3, DECK_THICK = 0.4;
const DOOR = [0, 2.3], WINDOW = [1, 2]; // 床からの高さ

/** 開口部つきの、1階ぶんの壁。openings = [始点, 終点, [下端, 上端]] を位置の順に並べる。base は床の高さ。 */
function wall(axis, at, from, to, openings, base = 0) {
  const ceiling = FLOOR - SLAB, pieces = [];
  const piece = (a, b, y0, y1) => { // 壁が x 方向に伸びるか、z 方向に伸びるか
    if (b <= a) return;
    pieces.push(axis === 'x'
      ? span(a, b, at - THICK / 2, at + THICK / 2, base + y0, base + y1, HOUSE)
      : span(at - THICK / 2, at + THICK / 2, a, b, base + y0, base + y1, HOUSE));
  };
  let cursor = from;
  for (const [a, b, [bottom, top]] of openings) {
    piece(cursor, a, 0, ceiling);
    piece(a, b, top, ceiling);
    if (bottom > 0) piece(a, b, 0, bottom);
    cursor = b;
  }
  piece(cursor, to, 0, ceiling);
  return pieces;
}

const STEP_DEPTH = 0.6, STEP_RISE = FLOOR / 10;
/**
 * 階段。[x0, x1, z0, z1] の範囲を、toward('x-' など)へ向かって from から to まで上る。
 * 上り始めの床から見て、下を立って通れる高さになった段は板だけにする。solid なら、どの段も床まで詰める。
 */
function stairs([x0, x1, z0, z1], toward, from, to, solid = false) {
  const count = Math.round((to - from) / STEP_RISE);
  return Array.from({ length: count }, (_, i) => {
    const top = from + ((i + 1) * (to - from)) / count, near = i * STEP_DEPTH, far = near + STEP_DEPTH;
    const bottom = !solid && top - DECK_THICK - from >= 1.9 ? top - DECK_THICK : from;
    if (toward === 'x+') return span(x0 + near, x0 + far, z0, z1, bottom, top, STAIR);
    if (toward === 'x-') return span(x1 - far, x1 - near, z0, z1, bottom, top, STAIR);
    if (toward === 'z+') return span(x0, x1, z0 + near, z0 + far, bottom, top, STAIR);
    return span(x0, x1, z1 - far, z1 - near, bottom, top, STAIR);
  });
}

const deck = (x0, x1, z0, z1, top) => span(x0, x1, z0, z1, top - DECK_THICK, top, DECK);
/** 床の縁の低い壁。 */
const rail = (x0, x1, z0, z1, floor, height, color = HOUSE) => span(x0, x1, z0, z1, floor, floor + height, color);
const HIGH_RAIL = 0.6; // いちばん高い所は、立つと下から撃たれるように低くする
const TUNNEL_TOP = 1.7;

const west = [
  // ---- 2階建ての建物(x -15〜-8、z -5〜5)。1階は出入り口が3つ、窓が3つ ----
  ...wall('z', -8.2, -5, 5, [[-4, -2.5, WINDOW], [-1, 1, DOOR], [2.5, 4, WINDOW]]),
  ...wall('z', -14.8, -5, 5, [[-1.5, 1.5, WINDOW]]),
  ...wall('x', 4.8, -14.6, -8.4, [[-13.6, -11.9, DOOR]]),
  ...wall('x', -4.8, -14.6, -8.4, [[-11.1, -9.4, DOOR]]),
  span(-15, -8, -5, 5, LEVEL2 - SLAB, LEVEL2, ROOF),
  box(-13.4, -3, 1.6, 1.6, 1.0, CRATE),
  // 2階。東は中央の橋、西は屋上への階段、南は見張り台と地上への階段、北は離れへ出る
  ...wall('z', -8.2, -5, 5, [[-4, -2.5, WINDOW], [-1, 1, DOOR], [2.5, 4, WINDOW]], LEVEL2),
  ...wall('z', -14.8, -5, 5, [[-4.4, -2.9, WINDOW], [2.9, 4.4, DOOR]], LEVEL2),
  ...wall('x', 4.8, -14.6, -8.4, [[-13.6, -11.9, DOOR], [-10, -8.4, DOOR]], LEVEL2),
  ...wall('x', -4.8, -14.6, -8.4, [[-11.1, -9.4, DOOR]], LEVEL2),
  span(-15, -8, -5, 5, TOP - SLAB, TOP, ROOF),
  box(-12, 1, 1.5, 1.5, 1.0, CRATE, LEVEL2),
  // 屋上。上り口は西の階段・離れからの階段・上の橋の3つ
  rail(-15, -14.7, -3.4, 5, TOP, HIGH_RAIL), rail(-14.7, -8, 4.7, 5, TOP, HIGH_RAIL),
  rail(-12.6, -8, -5, -4.7, TOP, HIGH_RAIL), rail(-8.3, -8, -4.7, 2.6, TOP, HIGH_RAIL),
  box(-11.2, 0, 1.6, 2, 1.8, BLOCK, TOP), box(-9.5, -3.5, 1, 1, 1.0, CRATE, TOP),
  // 地上から2階への階段。z = 11 から北へ上る
  ...stairs([-10, -8, 5, 11], 'z-', 0, LEVEL2, true),
  // 2階の西の踊り場から屋上への階段
  deck(-16.5, -15, 2.6, 4.8, LEVEL2),
  ...stairs([-16.5, -15, -3.4, 2.6], 'z-', LEVEL2, TOP),
  deck(-16.5, -15, -5, -3.4, TOP),

  // ---- 離れ(x -14〜-7、z -14.5〜-9)。1階建てで、上は広場 ----
  ...wall('z', -7.2, -14.5, -9, [[-13.1, -11.5, DOOR]]),
  ...wall('z', -13.8, -14.5, -9, [[-11.5, -9.9, DOOR]]),
  ...wall('x', -9.2, -13.6, -7.4, [[-12.4, -10.7, DOOR]]),
  ...wall('x', -14.3, -13.6, -7.4, []),
  span(-14, -7, -14.5, -9, LEVEL2 - SLAB, LEVEL2, ROOF),
  box(-8.2, -10.2, 1.2, 1.2, 1.0, CRATE),
  rail(-14, -13.7, -14.5, -11, LEVEL2, 0.9), rail(-13.7, -13.4, -14.5, -14.2, LEVEL2, 0.9), rail(-12, -7, -14.5, -14.2, LEVEL2, 0.9),
  rail(-7.3, -7, -14.2, -11.4, LEVEL2, 0.9), rail(-7.3, -7, -10, -9, LEVEL2, 0.9), rail(-9.4, -7.3, -9.3, -9, LEVEL2, 0.9),
  box(-9.3, -12.7, 1.4, 1.4, 1.0, CRATE, LEVEL2),
  // 地上から離れの上への階段(北側を西へ上る)と、離れの上から建物の屋上への階段、2階どうしの橋
  ...stairs([-12, -6, -15.9, -14.5], 'x-', 0, LEVEL2, true),
  span(-13.4, -12, -15.9, -14.5, 0, LEVEL2, STAIR),
  ...stairs([-14, -12.6, -11, -5], 'z+', LEVEL2, TOP),
  deck(-11.1, -9.4, -9, -5, LEVEL2),

  // ---- 見張り台(x -14.5〜-11、z 8〜11.7)。建物の2階から渡る ----
  deck(-13.6, -11.9, 5, 8, LEVEL2), deck(-14.5, -11, 8, 11.7, LEVEL2),
  span(-14.5, -14.1, 11.3, 11.7, 0, LEVEL2 - DECK_THICK, BLOCK), span(-11.4, -11, 11.3, 11.7, 0, LEVEL2 - DECK_THICK, BLOCK), span(-11.4, -11, 8, 8.4, 0, LEVEL2 - DECK_THICK, BLOCK),
  rail(-14.5, -14.2, 8, 11.7, LEVEL2, 0.9), rail(-14.2, -11, 11.4, 11.7, LEVEL2, 0.9), rail(-11.3, -11, 8, 10, LEVEL2, 0.9),

  // ---- 低い通路。中はしゃがまないと通れず、上には木箱から上がれる ----
  span(-4, 4, -11.4, -11, 0, 1.4, BLOCK), span(-4, 4, -9, -8.6, 0, 1.4, BLOCK),
  span(-4, 4, -11.4, -8.6, 1.4, TUNNEL_TOP, BLOCK),
  box(0, -7.8, 1.6, 1.6, 0.9, CRATE),
  // 通路の上から、西の離れと東の見張り台へ上る階段と橋
  ...stairs([-4, -1, -11.4, -10], 'x-', TUNNEL_TOP, LEVEL2),
  deck(-7, -4, -11.4, -10, LEVEL2),
  ...stairs([1, 4, -11.4, -10], 'x+', TUNNEL_TOP, LEVEL2),
  // 地上からの階段の上を横切る。上る人の頭がつかえないよう、階段の下の端に寄せる
  deck(4, 11, -11.7, -10.3, LEVEL2), rail(4, 11, -11.7, -11.55, LEVEL2, 0.6, DECK),

  // ---- 中央。地上から橋への階段と、屋上どうしをつなぐ折れた上の橋 ----
  ...stairs([-5.5, -4, 1.25, 7.25], 'z-', 0, LEVEL2),
  rail(-8, -5.5, 1.1, 1.25, LEVEL2, 0.6, DECK), rail(-4, 8, 1.1, 1.25, LEVEL2, 0.6, DECK),
  deck(-8, -1.6, 2.6, 4.2, TOP), rail(-8, -1.6, 4.05, 4.2, TOP, HIGH_RAIL, DECK),
  span(-1.45, -0.95, 3.35, 3.85, 0, TOP - DECK_THICK, TOWER), span(0.95, 1.45, 3.35, 3.85, 0, TOP - DECK_THICK, TOWER),
  span(-1.6, -0.2, 1.1, 1.4, TOP, TOP + 1.8, BLOCK), // 上の橋の真ん中の目隠し。もう片方は回した方が受け持つ

  // ---- 木箱と、外側の通り道の見通しを切る箱 ----
  box(-3, 0, 2, 2, 1.0, CRATE), box(-2.3, 6, 1.5, 1.5, 1.0, CRATE),
  box(-15, 8, 2, 2, 1.0, CRATE), box(-13, 14.5, 3, 3, 1.8, CRATE),
  box(-20.9, 9, 2.2, 2, 1.8, BLOCK), box(-20.9, -8, 2.2, 2, 1.8, BLOCK),
  box(-9, -20.9, 2, 2.2, 1.8, BLOCK), box(-6, 20.9, 2, 2.2, 1.8, BLOCK),
  box(3.2, -15.9, 2, 1.6, 1.8, BLOCK), box(-15.9, -8.6, 1.6, 1.6, 1.8, BLOCK),
];

export const BOXES = [
  // 外周
  box(0, -HALF - 0.5, HALF * 2 + 2, 1, 8, WALL), box(0, HALF + 0.5, HALF * 2 + 2, 1, 8, WALL),
  box(-HALF - 0.5, 0, 1, HALF * 2, 8, WALL), box(HALF + 0.5, 0, 1, HALF * 2, 8, WALL),
  // 2階どうしをつなぐ橋と、その支え。真上に、上の橋の真ん中の床
  deck(-8, 8, -1.25, 1.25, LEVEL2),
  box(0, 0, 2.5, 2.5, LEVEL2 - DECK_THICK, TOWER),
  deck(-1.6, 1.6, -4.2, 4.2, TOP),
  ...west, ...west.map(turned),
];

export const SPAWNS = [
  [-18, -18], [18, 18], [18, -18], [-18, 18], [0, -18], [0, 18], [-18, 0], [18, 0],
];

// ボットが通る地点 [x, z, 高さ]。間の道は nav.js が見つける
const westPoints = [
  [-18, -18, 0], [-18, 18, 0], [0, -18, 0], [-18, 0, 0], [-18, -9, 0], [-18, 9, 0], [-9, -18, 0], [-9, 18, 0],
  [-6, -6, 0], [0, -5, 0], [-6, 2, 0], [-6, -13, 0], [-6, 8, 0],
  [-6, 0, 0], [-10, 0, 0], [-12.75, 3, 0], [-12.75, 6.5, 0], [-10.25, -3, 0], [-10.25, -6.5, 0], // 建物の中と出入り口
  [-9, 12.2, 0], [-9, 3.5, LEVEL2], [-13, -3, LEVEL2], [-9.5, 0, LEVEL2], [-4, 0, LEVEL2], // 階段・2階・橋
  [-10.5, -11.5, 0], [-11, -11.5, LEVEL2], [-12.5, 9.5, LEVEL2], [-6, 10.7, LEVEL2], // 離れの中と上・見張り台・見張り台からの橋
  [-9.5, 2.5, TOP], [-13.5, -2, TOP], [-1, 3, TOP], // 屋上・上の橋
];
export const WAYPOINTS = [...westPoints, ...westPoints.map(([x, z, y]) => [-x, -z, y])];

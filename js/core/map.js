// マップは直方体の集まり。x, z は中心、y は下面の高さ。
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

const CEILING = 3, ROOF_TOP = 3.3, THICK = 0.4;
const DOOR = [0, 2.3], WINDOW = [1, 2];

/** 開口部つきの壁。openings = [始点, 終点, [下端, 上端]] を位置の順に並べる。 */
function wall(axis, at, from, to, openings) {
  const piece = (a, b, y0, y1) => (axis === 'x' // 壁が x 方向に伸びるか、z 方向に伸びるか
    ? span(a, b, at - THICK / 2, at + THICK / 2, y0, y1, HOUSE)
    : span(at - THICK / 2, at + THICK / 2, a, b, y0, y1, HOUSE));
  const pieces = [];
  let cursor = from;
  for (const [a, b, [bottom, top]] of openings) {
    pieces.push(piece(cursor, a, 0, CEILING), piece(a, b, top, CEILING));
    if (bottom > 0) pieces.push(piece(a, b, 0, bottom));
    cursor = b;
  }
  pieces.push(piece(cursor, to, 0, CEILING));
  return pieces;
}

const STEPS = 10;
const west = [
  // 屋根付きの建物(x -15〜-8、z -5〜5)。出入り口が3つ、窓が3つ
  ...wall('z', -8.2, -5, 5, [[-4, -2.5, WINDOW], [-1, 1, DOOR], [2.5, 4, WINDOW]]),
  ...wall('z', -14.8, -5, 5, [[-1.5, 1.5, WINDOW]]),
  ...wall('x', 4.8, -14.6, -8.4, [[-13.6, -11.9, DOOR]]),
  ...wall('x', -4.8, -14.6, -8.4, [[-11.1, -9.4, DOOR]]),
  span(-15, -8, -5, 5, CEILING, ROOF_TOP, ROOF),
  box(-13.4, -3, 1.6, 1.6, 1.0, CRATE),
  // 屋上の低い壁。階段(z = 5 の東寄り)と橋(x = -8 の中央)の所は空けてある
  span(-15, -14.7, -5, 5, ROOF_TOP, ROOF_TOP + 0.9, HOUSE),
  span(-14.7, -8, -5, -4.7, ROOF_TOP, ROOF_TOP + 0.9, HOUSE),
  span(-14.7, -10.2, 4.7, 5, ROOF_TOP, ROOF_TOP + 0.9, HOUSE),
  span(-8.3, -8, -4.7, -2, ROOF_TOP, ROOF_TOP + 0.9, HOUSE),
  box(-12, 1, 1.5, 1.5, 1.0, CRATE, ROOF_TOP),
  // 屋上への階段。z = 11 から北へ上る
  ...Array.from({ length: STEPS }, (_, i) => span(-10, -8, 11 - (i + 1) * 0.6, 11 - i * 0.6, 0, ((i + 1) * ROOF_TOP) / STEPS, STAIR)),
  // 低い通路。中はしゃがまないと通れず、上には木箱から上がれる
  span(-4, 4, -11.4, -11, 0, 1.4, BLOCK), span(-4, 4, -9, -8.6, 0, 1.4, BLOCK),
  span(-4, 4, -11.4, -8.6, 1.4, 1.7, BLOCK),
  box(0, -7.8, 1.6, 1.6, 0.9, CRATE),
  // 木箱
  box(-3, 0, 2, 2, 1.0, CRATE), box(-6, 5, 1.5, 1.5, 1.0, CRATE),
  box(-8, -15, 2, 2, 1.0, CRATE), box(-15, 8, 2, 2, 1.0, CRATE),
  box(-13, -13, 3, 3, 1.8, CRATE), box(-13, 13, 3, 3, 1.8, CRATE),
  // 橋の手すり(片側ずつ。もう片側は回した方が受け持つ)
  span(-8, 8, -1.25, -1.1, ROOF_TOP, ROOF_TOP + 0.6, DECK),
];

export const BOXES = [
  // 外周
  box(0, -HALF - 0.5, HALF * 2 + 2, 1, 4, WALL), box(0, HALF + 0.5, HALF * 2 + 2, 1, 4, WALL),
  box(-HALF - 0.5, 0, 1, HALF * 2, 4, WALL), box(HALF + 0.5, 0, 1, HALF * 2, 4, WALL),
  // 屋上どうしをつなぐ橋と、その支え
  span(-8, 8, -1.25, 1.25, CEILING, ROOF_TOP, DECK),
  box(0, 0, 2.5, 2.5, CEILING, TOWER),
  ...west, ...west.map(turned),
];

export const SPAWNS = [
  [-18, -18], [18, 18], [18, -18], [-18, 18], [0, -18], [0, 18], [-18, 0], [18, 0],
];

// ボットが通る地点 [x, z, 高さ]。まっすぐ歩いて行ける地点どうしのつながりは paths.js が調べる
const westPoints = [
  [-18, -18, 0], [-18, 18, 0], [0, -18, 0], [-18, 0, 0], [-18, -9, 0], [-18, 9, 0], [-9, -18, 0], [-9, 18, 0],
  [-6, -6, 0], [0, -5, 0], [-6, 2, 0], [-6, -13, 0], [-6, 8, 0],
  [-6, 0, 0], [-10, 0, 0], [-12.75, 3, 0], [-12.75, 6.5, 0], [-10.25, -3, 0], [-10.25, -6.5, 0], // 建物の中と出入り口
  [-9, 12.2, 0], [-9, 3.5, ROOF_TOP], [-13, -3, ROOF_TOP], [-9.5, 0, ROOF_TOP], [-4, 0, ROOF_TOP], // 階段・屋上・橋
];
export const WAYPOINTS = [...westPoints, ...westPoints.map(([x, z, y]) => [-x, -z, y])];

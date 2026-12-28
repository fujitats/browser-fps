// マップは直方体と坂の集まり。x, z は中心、y は下面の高さ。
export const HALF = 22;

const box = (x, z, w, d, h, color, y = 0) => ({
  min: [x - w / 2, y, z - d / 2],
  max: [x + w / 2, y + h, z + d / 2],
  color,
});

// 坂。直方体の上の面を、toward の向き(+x -x +z -z)へ下面から上面まで上る斜面にしたもの
const ramp = (x, z, w, d, h, color, toward) => ({
  ...box(x, z, w, d, h, color),
  ramp: { axis: toward[1] === 'x' ? 0 : 2, dir: toward[0] === '+' ? 1 : -1 },
});

const WALL = 0x46536e, CRATE = 0xb9824a, BLOCK = 0x6f8f9f, TOWER = 0x8a6fa8, FLOOR2 = 0xa08bbd, SLOPE = 0x7fa58a;

export const BOXES = [
  // 外周
  box(0, -HALF - 0.5, HALF * 2 + 2, 1, 4, WALL), box(0, HALF + 0.5, HALF * 2 + 2, 1, 4, WALL),
  box(-HALF - 0.5, 0, 1, HALF * 2, 4, WALL), box(HALF + 0.5, 0, 1, HALF * 2, 4, WALL),
  // 中央の2階建て。床の高さは2.4で、下を通り抜けられる
  box(0, 0, 4, 4, 2.1, TOWER), box(0, 0, 8, 8, 0.3, FLOOR2, 2.1),
  box(3.75, -3.75, 0.5, 0.5, 2.1, TOWER), box(-3.75, 3.75, 0.5, 0.5, 2.1, TOWER),
  box(0, 0, 2, 2, 1.0, CRATE, 2.4),
  // 2階へ上る坂と、跳び継いで上る木箱
  ramp(7, 2.5, 6, 3, 2.4, SLOPE, '-x'), ramp(-7, -2.5, 6, 3, 2.4, SLOPE, '+x'),
  box(-1, 5, 2, 2, 0.9, CRATE), box(-3, 5, 2, 2, 1.7, CRATE),
  box(1, -5, 2, 2, 0.9, CRATE), box(3, -5, 2, 2, 1.7, CRATE),
  // 壁の遮蔽物
  box(0, -10, 10, 1, 2.2, BLOCK), box(0, 10, 10, 1, 2.2, BLOCK),
  box(-12, 0, 1, 8, 2.2, BLOCK), box(12, 0, 1, 8, 2.2, BLOCK),
  // 木箱
  box(-8, -15, 2, 2, 1.0, CRATE), box(8, 15, 2, 2, 1.0, CRATE),
  box(15, -8, 2, 2, 1.0, CRATE), box(-15, 8, 2, 2, 1.0, CRATE),
  box(-6.5, 5.5, 1.5, 1.5, 1.0, CRATE), box(6.5, -5.5, 1.5, 1.5, 1.0, CRATE),
  // 角の高台。坂で上る
  box(13, 13, 4, 4, 1.5, BLOCK), ramp(13, 9, 3, 4, 1.5, SLOPE, '+z'),
  box(-13, -13, 4, 4, 1.5, BLOCK), ramp(-13, -9, 3, 4, 1.5, SLOPE, '-z'),
  // 角の段。低い段は歩いて上り、上の木箱へは跳ぶ
  box(13, -13, 5, 5, 0.35, BLOCK), box(13, -13, 2.5, 2.5, 1.0, CRATE, 0.35),
  box(-13, 13, 5, 5, 0.35, BLOCK), box(-13, 13, 2.5, 2.5, 1.0, CRATE, 0.35),
];

export const SPAWNS = [
  [-18, -18], [18, 18], [18, -18], [-18, 18], [0, -18], [0, 18], [-18, 0], [18, 0],
];

// ボットが巡回する地点。3つ目は高さ(省くと地面)
export const WAYPOINTS = [
  ...SPAWNS,
  [-6, -6], [6, 6], [6, -7.5], [-6, 7.5], [-1.5, -7], [1.5, 7], [-15, -5], [15, 5],
  [-7, -18], [7, 18], [17, -3], [-17, 3],
  [3, 3, 2.4], [-3, -3, 2.4], [3, -3, 2.4], [-3, 3, 2.4],
  [13, 13, 1.5], [-13, -13, 1.5], [13, -13, 1.35], [-13, 13, 1.35],
];

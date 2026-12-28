// マップは直方体の集まり。x, z は中心、y は下面の高さ。
export const HALF = 22;

const box = (x, z, w, d, h, color, y = 0) => ({
  min: [x - w / 2, y, z - d / 2],
  max: [x + w / 2, y + h, z + d / 2],
  color,
});

const WALL = 0x46536e, CRATE = 0xb9824a, BLOCK = 0x6f8f9f, TOWER = 0x8a6fa8;

export const BOXES = [
  // 外周
  box(0, -HALF - 0.5, HALF * 2 + 2, 1, 4, WALL), box(0, HALF + 0.5, HALF * 2 + 2, 1, 4, WALL),
  box(-HALF - 0.5, 0, 1, HALF * 2, 4, WALL), box(HALF + 0.5, 0, 1, HALF * 2, 4, WALL),
  // 中央
  box(0, 0, 4, 4, 2.6, TOWER),
  box(3, 0, 2, 2, 1.0, CRATE), box(-3, 0, 2, 2, 1.0, CRATE),
  // 壁の遮蔽物
  box(0, -10, 10, 1, 2.2, BLOCK), box(0, 10, 10, 1, 2.2, BLOCK),
  box(-10, 0, 1, 8, 2.2, BLOCK), box(10, 0, 1, 8, 2.2, BLOCK),
  // 木箱
  box(-8, -15, 2, 2, 1.0, CRATE), box(8, 15, 2, 2, 1.0, CRATE),
  box(15, -8, 2, 2, 1.0, CRATE), box(-15, 8, 2, 2, 1.0, CRATE),
  box(-13, -13, 3, 3, 1.8, CRATE), box(13, 13, 3, 3, 1.8, CRATE),
  box(13, -13, 3, 3, 1.8, CRATE), box(-13, 13, 3, 3, 1.8, CRATE),
  box(-6, 5, 1.5, 1.5, 1.0, CRATE), box(6, -5, 1.5, 1.5, 1.0, CRATE),
];

export const SPAWNS = [
  [-18, -18], [18, 18], [18, -18], [-18, 18], [0, -18], [0, 18], [-18, 0], [18, 0],
];

// ボットが巡回する地点
export const WAYPOINTS = [
  ...SPAWNS,
  [-6, -6], [6, 6], [6, -7.5], [-6, 7.5], [0, -5], [0, 5], [-15, -5], [15, 5],
  [-7, -18], [7, 18], [17, -3], [-17, 3],
];

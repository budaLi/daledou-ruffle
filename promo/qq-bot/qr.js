// 装饰性二维码绘制（演示图用，非真实可扫）：定位点 + 时序 + 伪随机填充
function drawQR(canvasId, seed) {
  const c = document.getElementById(canvasId);
  if (!c) return;
  const n = 25, s = 6, pad = 2;
  c.width = c.height = (n + pad * 2) * s;
  const x = c.getContext("2d");
  x.fillStyle = "#ffffff";
  x.fillRect(0, 0, c.width, c.height);

  let st = seed >>> 0;
  const rnd = () => ((st = (st * 1664525 + 1013904223) >>> 0) / 4294967296);

  const g = [];
  for (let r = 0; r < n; r++) {
    g[r] = [];
    for (let col = 0; col < n; col++) g[r][col] = rnd() < 0.44 ? 1 : 0;
  }
  // 清空定位点周边隔离带
  const clear = (r0, c0) => {
    for (let r = r0 - 1; r <= r0 + 7; r++)
      for (let col = c0 - 1; col <= c0 + 7; col++)
        if (r >= 0 && r < n && col >= 0 && col < n) g[r][col] = 0;
  };
  clear(0, 0); clear(0, n - 7); clear(n - 7, 0);
  // 画三个定位点（回字形）
  const finder = (r0, c0) => {
    for (let r = 0; r < 7; r++)
      for (let col = 0; col < 7; col++) {
        const border = r === 0 || r === 6 || col === 0 || col === 6;
        const core = r >= 2 && r <= 4 && col >= 2 && col <= 4;
        g[r0 + r][c0 + col] = border || core ? 1 : 0;
      }
  };
  finder(0, 0); finder(0, n - 7); finder(n - 7, 0);
  // 时序线
  for (let i = 8; i < n - 8; i++) { g[6][i] = i % 2 ? 0 : 1; g[i][6] = i % 2 ? 0 : 1; }
  // 一个对齐点
  const align = (r0, c0) => {
    for (let r = -2; r <= 2; r++)
      for (let col = -2; col <= 2; col++) {
        const border = Math.abs(r) === 2 || Math.abs(col) === 2;
        g[r0 + r][c0 + col] = border || (r === 0 && col === 0) ? 1 : 0;
      }
  };
  align(n - 9, n - 9);

  x.fillStyle = "#111418";
  for (let r = 0; r < n; r++)
    for (let col = 0; col < n; col++)
      if (g[r][col]) x.fillRect((col + pad) * s, (r + pad) * s, s, s);
}
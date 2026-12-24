/**
 * Q宠大乐斗 · QQ 扫码登录服务
 *
 * 职责：
 *  1. 为请求登录的用户创建会话（不可猜测 token + 有效期）
 *  2. 提供登录网页：无头 Chrome 打开乐斗登录页，截图二维码供用户扫码
 *  3. 扫码确认后抓取 openId/accessToken/newuin 三件套，调用 dld API 登记
 *     cookie（联网校验），并把 openid→QQ 绑定写入本地 bindings.json
 *  4. cookie 只进不出：本服务不记录、不回显、不落盘任何 cookie 值
 *
 * 部署形态：只监听 127.0.0.1，公网访问由本地隧道（cloudflared 等）转发回来，
 * cookie 与登录态永远不离开本机。
 *
 * 启动：node --env-file-if-exists=.env server.js   （配置见 .env.example）
 */
import { createServer } from "node:http";
import { randomBytes } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync, renameSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { homedir } from "node:os";
import { chromium } from "playwright-core";

const HERE = dirname(fileURLToPath(import.meta.url));

// ─── 配置 ─────────────────────────────────────────────────────────────
const PORT = Number(process.env.QQLOGIN_PORT || 8787);
const HOST = process.env.QQLOGIN_HOST || "127.0.0.1"; // 只监听本机，公网靠隧道
const PUBLIC_URL = (process.env.QQLOGIN_PUBLIC_URL || `http://127.0.0.1:${PORT}`).replace(/\/+$/, "");
const DLD_API_BASE = (process.env.DLD_API_BASE || "http://127.0.0.1:8765").replace(/\/+$/, "");
const API_KEY = process.env.QQLOGIN_API_KEY || "";
const BINDINGS_FILE = process.env.QQ_BINDINGS_FILE || join(HERE, "data", "bindings.json");
const SESSION_TTL_MS = Number(process.env.QQLOGIN_SESSION_TTL_MS || 10 * 60 * 1000);
const MAX_SESSIONS = Number(process.env.QQLOGIN_MAX_SESSIONS || 3);
const SESSION_GRACE_MS = 5 * 60 * 1000; // 终态会话保留 5 分钟供页面查询后清除

if (!API_KEY) {
  console.warn("⚠️  未设置 QQLOGIN_API_KEY：POST /api/session 无密钥校验。走公网隧道时务必设置！");
}

// Chrome/Edge 候选路径（与验证脚本一致）
const CHROME_CANDIDATES = [
  "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe",
  "C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe",
  join(process.env.LOCALAPPDATA || "", "Google", "Chrome", "Application", "chrome.exe"),
  "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
  "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe",
];
// Linux（服务器部署）：CHROME_PATH 环境变量优先，其次常见发行版路径
if (process.env.CHROME_PATH) CHROME_CANDIDATES.unshift(process.env.CHROME_PATH);
CHROME_CANDIDATES.push(
  "/usr/bin/google-chrome",
  "/usr/bin/google-chrome-stable",
  "/opt/google/chrome/chrome",
  "/usr/bin/chromium-browser",
  "/usr/bin/chromium",
  "/snap/bin/chromium",
);
const CHROME = CHROME_CANDIDATES.find((p) => p && existsSync(p));

// 乐斗登录入口（会重定向到 QQ Connect OAuth 扫码页）——与 Android 桥接一致
const LOGIN_URL = "https://dld.qzapp.z.qq.com/qpet/cgi-bin/phonepk?cmd=index&channel=0";
// 桌面 UA：降低无头浏览器被风控的概率（Android 桥接同样用桌面 UA）
const UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

// dld API token（密码类信息，绝不打印/落盘）
function loadDldToken() {
  if (process.env.DLD_API_TOKEN) return process.env.DLD_API_TOKEN.trim();
  const p = join(
    process.env.LOCALAPPDATA || join(homedir(), "AppData", "Local"),
    "gaoyuanqi", "dld", "data", "api_token.txt"
  );
  try {
    return readFileSync(p, "utf8").trim();
  } catch {
    return "";
  }
}
const dldToken = loadDldToken();
if (!dldToken) {
  console.error("❌ 缺少 dld API token（设置 DLD_API_TOKEN 或数据目录 api_token.txt）");
  process.exit(1);
}

// ─── 绑定存储（openid → QQ，机器人直接读这个文件） ─────────────────────
function readBindings() {
  try {
    const obj = JSON.parse(readFileSync(BINDINGS_FILE, "utf8"));
    return obj && typeof obj === "object" ? obj : {};
  } catch {
    return {};
  }
}

function writeBindings(bindings) {
  mkdirSync(dirname(BINDINGS_FILE), { recursive: true });
  const tmp = BINDINGS_FILE + ".tmp";
  writeFileSync(tmp, JSON.stringify(bindings, null, 2), { mode: 0o600 });
  renameSync(tmp, BINDINGS_FILE);
}

// ─── dld API：仅用于登记 cookie（响应不含 cookie，日志也不记） ─────────
async function dldRegister(cookie) {
  const res = await fetch(`${DLD_API_BASE}/api/v1/accounts`, {
    method: "POST",
    headers: { Authorization: `Bearer ${dldToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ cookie }),
  });
  let parsed = null;
  try {
    parsed = await res.json();
  } catch {
    /* 非 JSON 响应 */
  }
  return {
    ok: res.ok && parsed?.ok !== false,
    code: parsed?.error?.code || null,
    // 游戏服/校验的具体原因（API 保证错误信息不含 cookie），只进 journal 便于排障
    message: parsed?.error?.message || null,
  };
}

// ─── cookie 三件套提取（与验证脚本/Android 桥接同逻辑） ────────────────
const GAME_DOMAINS = ["dld.qzapp.z.qq.com", "dld.3g.qq.com", "fight.pet.qq.com", "qq.com"];

function extractTriple(cookies) {
  // 按域分组（去掉前导点），大小写不敏感匹配 openId/accessToken/newuin
  const byDomain = new Map();
  for (const c of cookies) {
    const domain = String(c.domain || "").replace(/^\./, "").toLowerCase();
    const name = String(c.name || "");
    const m = byDomain.get(domain) || {};
    if (/^openid$/i.test(name)) m.openId = c.value;
    else if (/^accesstoken$/i.test(name)) m.accessToken = c.value;
    else if (/^newuin$/i.test(name)) m.newuin = c.value;
    byDomain.set(domain, m);
  }
  const pick = (m) => m && m.openId && m.accessToken && m.newuin;

  // 1) 同域完整三件套（游戏域优先）
  for (const domain of GAME_DOMAINS) {
    const m = byDomain.get(domain);
    if (pick(m)) return build(domain, m, false);
  }
  for (const [domain, m] of byDomain) {
    if (pick(m)) return build(domain, m, false);
  }
  // 2) 跨域合并兜底（与 Android 桥接一致）
  const merged = {};
  for (const m of byDomain.values()) {
    if (!merged.openId && m.openId) merged.openId = m.openId;
    if (!merged.accessToken && m.accessToken) merged.accessToken = m.accessToken;
    if (!merged.newuin && m.newuin) merged.newuin = m.newuin;
  }
  if (pick(merged)) return build("merged", merged, true);
  return null;
}

function build(domain, m, merged) {
  const cookie = `openId=${m.openId}; accessToken=${m.accessToken}; newuin=${m.newuin}`;
  return {
    cookie, // 只在内存中传给 dldRegister，绝不打印/落盘
    meta: {
      qq: String(m.newuin).replace(/\D/g, ""), // 纯数字即 QQ 号
      domain,
      merged,
      hasOpenId: !!m.openId,
      hasAccessToken: !!m.accessToken,
      hasNewuin: !!m.newuin,
    },
  };
}

// ─── 会话管理 ─────────────────────────────────────────────────────────
// status: pending(已创建未启动) → loading(启动中) → waiting(二维码就绪待扫码)
//         → registering(已抓到 cookie 登记中) → done | failed | expired
const TERMINAL = new Set(["done", "failed", "expired", "registering"]);
const sessions = new Map(); // token → session
const lastCreateAt = new Map(); // openid → 时间戳（限频）

function isActive(s) {
  return s.status === "pending" || s.status === "loading" || s.status === "waiting";
}

function httpError(status, code, message) {
  const e = new Error(message);
  e.status = status;
  e.code = code;
  return e;
}

function createSession(openid) {
  const now = Date.now();
  let perOpenid = 0;
  let globalActive = 0;
  for (const s of sessions.values()) {
    if (isActive(s)) globalActive++;
    if (s.openid === openid && isActive(s)) perOpenid++;
  }
  if (perOpenid >= 2) return { error: "你已有进行中的登录请求，请先完成之前的扫码" };
  if (globalActive >= MAX_SESSIONS) return { error: "登录服务繁忙（会话已满），请稍后再试" };
  if (now - (lastCreateAt.get(openid) || 0) < 15000) return { error: "操作太频繁，请稍后再试" };
  lastCreateAt.set(openid, now);

  const token = randomBytes(24).toString("base64url");
  const session = {
    token,
    openid,
    createdAt: now,
    expiresAt: now + SESSION_TTL_MS,
    status: "pending",
    qq: null,
    error: null,
    browser: null,
    context: null,
    page: null,
    qrBuffer: null,
    qrMime: "image/png",
    lastQrSrc: null,
    lastShotAt: 0,
    lastNavAt: 0,
    pollTimer: null,
    launching: null,
  };
  sessions.set(token, session);
  console.log(`[session] 创建 ${token.slice(0, 8)}…（openid ${openid.slice(0, 10)}…）`);
  return { token };
}

// 二维码原图字节：在 xlogin iframe 内按 src 特征（ptqrshow）直接 fetch 原图（同源、带 cookie）。
// 不再用截图：元素截图的裁剪框会把头像、底部链接等叠进图里，产出无法扫描的坏图。
async function fetchQrBytes(page) {
  try {
    for (const frame of page.frames()) {
      const src = await frame
        .evaluate(() => {
          const img = [...document.images].find(
            (i) =>
              /ptqrshow|qrshow|qrcode/i.test(i.currentSrc || i.src || "") ||
              /qr/i.test(`${i.id} ${i.className}`)
          );
          return img && img.naturalWidth ? img.currentSrc || img.src : null;
        })
        .catch(() => null);
      if (!src) continue;
      const b64 = await frame
        .evaluate(async (url) => {
          const r = await fetch(url, { cache: "no-store" });
          if (!r.ok) return null;
          const buf = new Uint8Array(await r.arrayBuffer());
          let s = "";
          for (let i = 0; i < buf.length; i += 0x8000)
            s += String.fromCharCode.apply(null, buf.subarray(i, i + 0x8000));
          return btoa(s);
        }, src)
        .catch(() => null);
      if (!b64) continue;
      const buf = Buffer.from(b64, "base64");
      const isPng = buf.length > 8 && buf[0] === 0x89 && buf[1] === 0x50;
      const isJpg = buf.length > 4 && buf[0] === 0xff && buf[1] === 0xd8;
      if (!isPng && !isJpg) continue;
      return { buf, mime: isPng ? "image/png" : "image/jpeg", src };
    }
  } catch (e) {
    console.error(`[session] 拉取二维码原图失败: ${e.message}`);
  }
  return null;
}

// 兜底：对二维码 img 做元素截图（不改尺寸，避免裁剪框漂移把别的元素叠进来）
async function shotQr(page) {
  try {
    const frame = page
      .frames()
      .find((f) => /ptlogin2\.qq\.com|xuiptqr|ptqrshow/.test(f.url()));
    if (frame) {
      const marked = await frame
        .evaluate(() => {
          document
            .querySelectorAll("[data-qr-shot]")
            .forEach((el) => el.removeAttribute("data-qr-shot"));
          const img = [...document.images].find(
            (i) =>
              /ptqrshow|qrshow|qrcode/i.test(i.currentSrc || i.src || "") ||
              /qr/i.test(`${i.id} ${i.className}`)
          );
          if (!img || !img.naturalWidth) return false; // 未加载完的图截出来是空白/坏图，不如不截
          img.setAttribute("data-qr-shot", "1");
          return true;
        })
        .catch(() => false);
      if (marked) {
        const buf = await frame
          .locator('[data-qr-shot="1"]')
          .first()
          .screenshot({ timeout: 15000 });
        if (buf && buf.length > 500) return { buf, mime: "image/png" };
      }
    }
  } catch (e) {
    console.error(`[session] 二维码元素截图失败: ${e.message}`);
  }
  return null;
}

// 原图字节 → 元素截图 → 整页截图，逐级兜底；via 标记结果出自哪一级
async function grabQr(page) {
  const fetched = await fetchQrBytes(page);
  if (fetched) return { ...fetched, via: "fetch" };
  const shot = await shotQr(page);
  if (shot) return { ...shot, via: "shot" };
  return { buf: await page.screenshot(), mime: "image/png", via: "page" };
}

async function ensureLaunched(session) {
  if (session.browser || session.status === "failed") return;
  if (session.launching) return session.launching;
  session.launching = (async () => {
    if (!CHROME) throw new Error("no-browser");
    session.status = "loading";
    const browser = await chromium.launch({
      executablePath: CHROME,
      headless: true,
      args: [
        "--disable-blink-features=AutomationControlled",
        "--no-sandbox",
        "--disable-dev-shm-usage",
        "--lang=zh-CN",
      ],
      ignoreDefaultArgs: ["--enable-automation"],
    });
    session.browser = browser;
    try {
      const context = await browser.newContext({
        userAgent: UA,
        viewport: { width: 1280, height: 900 },
        locale: "zh-CN",
        timezoneId: "Asia/Shanghai",
      });
      // 隐藏 webdriver 标记，降低风控
      await context.addInitScript(() => {
        Object.defineProperty(navigator, "webdriver", { get: () => undefined });
      });
      session.context = context;
      const page = await context.newPage();
      session.page = page;
      await page.goto(LOGIN_URL, { waitUntil: "domcontentloaded", timeout: 60000 });
      try {
        await page.waitForLoadState("networkidle", { timeout: 15000 });
      } catch {
        /* 页面长连接多，networkidle 超时可接受 */
      }
      await page.waitForTimeout(4000); // 等二维码渲染
      session.lastNavAt = Date.now();
      let qr = await grabQr(page);
      // 整页截图不是二维码：qr img 可能还没加载完，多等几轮重试再接受兜底
      for (let i = 0; qr.via === "page" && i < 4; i++) {
        await page.waitForTimeout(3000);
        qr = await grabQr(page);
      }
      session.qrBuffer = qr.buf;
      session.qrMime = qr.mime;
      session.lastQrSrc = qr.src || null;
      session.lastShotAt = Date.now();
      session.status = "waiting";
      startPolling(session);
      console.log(
        `[session] ${session.token.slice(0, 8)}… 登录页已加载，二维码就绪（via=${qr.via}${
          qr.via === "page" ? "，⚠️ 重试后仍只有整页截图，可能无法扫描" : ""
        }）`
      );
    } catch (e) {
      console.error(`[session] ${session.token.slice(0, 8)}… 登录页加载失败: ${e.message}`);
      session.status = "failed";
      session.error = "登录页加载失败，请稍后重试";
      await cleanupSession(session);
      throw e;
    } finally {
      session.launching = null;
    }
  })();
  return session.launching;
}

async function cleanupSession(session) {
  if (session.pollTimer) {
    clearInterval(session.pollTimer);
    session.pollTimer = null;
  }
  const b = session.browser;
  session.browser = null;
  session.context = null;
  session.page = null;
  session.qrBuffer = null;
  if (b) {
    try {
      await b.close();
    } catch {
      /* 忽略关闭错误 */
    }
  }
}

async function expireSession(session) {
  if (!isActive(session)) return;
  session.status = "expired";
  await cleanupSession(session);
  console.log(`[session] ${session.token.slice(0, 8)}… 已过期`);
}

async function onCaptured(session, captured) {
  session.status = "registering";
  if (session.pollTimer) {
    clearInterval(session.pollTimer);
    session.pollTimer = null;
  }
  const qq = captured.meta?.qq;
  try {
    const reg = await dldRegister(captured.cookie); // cookie 只在这里出现一次
    if (!reg.ok)
      throw new Error(
        `dld 登记失败 code=${reg.code || "unknown"}` + (reg.message ? `：${reg.message}` : "")
      );
    if (!qq) throw new Error("newuin 解析不到 QQ 号");
    const bindings = readBindings();
    bindings[session.openid] = { qq, boundAt: new Date().toISOString() };
    writeBindings(bindings);
    session.status = "done";
    session.qq = qq;
    console.log(
      `[session] ${session.token.slice(0, 8)}… 登录成功：QQ ${qq} 已绑定` +
        `（domain=${captured.meta.domain}, merged=${captured.meta.merged}）`
    );
  } catch (e) {
    session.status = "failed";
    session.error = "登录校验失败，请回到 QQ 重新获取链接再试";
    console.error(`[session] ${session.token.slice(0, 8)}… 登记/绑定失败: ${e.message}`);
  } finally {
    await cleanupSession(session);
  }
}

function startPolling(session) {
  session.pollTimer = setInterval(async () => {
    try {
      if (TERMINAL.has(session.status) || !session.context) {
        clearInterval(session.pollTimer);
        session.pollTimer = null;
        return;
      }
      if (Date.now() > session.expiresAt) {
        await expireSession(session);
        return;
      }
      const cookies = await session.context.cookies().catch(() => []);
      const captured = extractTriple(cookies);
      if (captured) await onCaptured(session, captured);
    } catch (e) {
      console.error(`[session] 轮询出错: ${e.message}`);
    }
  }, 2000);
}

async function getQr(session) {
  if (TERMINAL.has(session.status)) {
    throw httpError(410, "gone", session.status === "done" ? "已完成登录" : "会话已结束，请重新发起");
  }
  if (Date.now() > session.expiresAt) throw httpError(410, "gone", "链接已过期");
  if (!session.browser) {
    if (session.status !== "pending" && session.status !== "loading") {
      throw httpError(503, "unavailable", "登录页暂不可用");
    }
    await ensureLaunched(session); // 失败会 throw（状态已置 failed）
  }
  if (session.status === "failed") throw httpError(503, "unavailable", "登录页加载失败");
  if (!session.qrBuffer || !session.page) throw httpError(503, "unavailable", "二维码尚未就绪");

  const now = Date.now();
  // 每 20s 重新拉取二维码原图（iframe 会自动换票）；超过 150s 重新加载页面兜底
  if (now - session.lastShotAt > 20000) {
    try {
      if (now - session.lastNavAt > 150000) {
        await session.page.reload({ waitUntil: "domcontentloaded", timeout: 30000 });
        try {
          await session.page.waitForLoadState("networkidle", { timeout: 10000 });
        } catch {
          /* 同上 */
        }
        await session.page.waitForTimeout(3000);
        session.lastNavAt = Date.now();
      }
      const qr = await grabQr(session.page);
      // 整页截图兜底不覆盖已拿到的真二维码；src 未变（仅编码差异）也不换图，避免无谓刷新
      const keepOld =
        session.qrBuffer &&
        (qr.via === "page" || (qr.src && qr.src === session.lastQrSrc));
      if (!keepOld) {
        session.qrBuffer = qr.buf;
        session.qrMime = qr.mime;
        session.lastQrSrc = qr.src || session.lastQrSrc;
      }
      session.lastShotAt = Date.now();
    } catch (e) {
      console.error(`[session] 二维码刷新失败（沿用旧图）: ${e.message}`);
    }
  }
  return session.qrBuffer;
}

// 定期清理过期/终态会话
setInterval(async () => {
  const now = Date.now();
  for (const [token, s] of sessions) {
    if (isActive(s) && now > s.expiresAt) await expireSession(s);
    if (!isActive(s) && now > s.expiresAt + SESSION_GRACE_MS) {
      await cleanupSession(s);
      sessions.delete(token);
    }
  }
}, 60000);

// ─── HTTP 层 ──────────────────────────────────────────────────────────
function sendJson(res, status, obj) {
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
  });
  res.end(JSON.stringify(obj));
}
const ok = (res, data) => sendJson(res, 200, { ok: true, data });
const fail = (res, status, code, message) => sendJson(res, status, { ok: false, error: { code, message } });

function readBody(req, limit = 16 * 1024) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on("data", (c) => {
      size += c.length;
      if (size > limit) {
        reject(new Error("body too large"));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    req.on("error", reject);
  });
}

const INDEX_HTML = `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Q宠大乐斗 · 扫码登录服务</title></head>
<body style="font-family:system-ui,'Microsoft YaHei',sans-serif;text-align:center;padding:48px 16px;color:#555">
<h2 style="color:#333">Q宠大乐斗 · 扫码登录服务</h2>
<p>请在 QQ 中 @机器人 发送 <b>#登录</b> 获取你的专属登录链接。</p>
</body></html>`;

function loginPageHtml(token, forceExpired) {
  // token 为 base64url（[A-Za-z0-9_-]），可安全内插
  return `<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Q宠大乐斗 · QQ 扫码登录</title>
<style>
  body { font-family: system-ui, "Microsoft YaHei", sans-serif; background:#f5f6f8; margin:0; display:flex; justify-content:center; padding:24px 12px; }
  .card { background:#fff; border-radius:12px; box-shadow:0 2px 12px rgba(0,0,0,.08); padding:24px; max-width:560px; width:100%; text-align:center; }
  h1 { font-size:18px; margin:0 0 4px; color:#222; }
  p.sub { color:#888; font-size:13px; margin:0 0 16px; }
  #qrwrap { min-height:320px; display:flex; align-items:center; justify-content:center; }
  #qr { max-width:100%; border:1px solid #eee; border-radius:8px; }
  #msg { margin-top:16px; font-size:15px; min-height:24px; line-height:1.7; }
  .ok { color:#1a9c46; } .err { color:#d33; } .wait { color:#666; }
  .spin { display:inline-block; width:14px; height:14px; border:2px solid #ccc; border-top-color:#666; border-radius:50%; animation:r 1s linear infinite; vertical-align:-2px; margin-right:6px; }
  @keyframes r { to { transform:rotate(360deg); } }
</style>
</head>
<body>
<div class="card">
  <h1>Q宠大乐斗 · QQ 扫码登录</h1>
  <p class="sub">用手机 QQ 扫一扫二维码并在手机上确认，登录信息将自动绑定到当前操作者</p>
  <div id="qrwrap">${
    forceExpired
      ? '<span style="color:#d33">链接已过期，请在 QQ 里重新发送命令获取新的登录链接</span>'
      : '<img id="qr" alt="二维码加载中" src="qr?token=' + token + '">'
  }</div>
  <div id="msg" class="wait">${
    forceExpired ? "" : '<span class="spin"></span>正在加载二维码…'
  }</div>
</div>
<script>
(function () {
  var TOKEN = "${token}";
  var msg = document.getElementById("msg");
  var qr = document.getElementById("qr");
  var finished = ${forceExpired ? "true" : "false"};
  if (!finished) {
    // 原图只有 111px：平滑放大到 ~300px 方便手机扫；整页兜底图（宽>200）则铺满卡片
    qr.addEventListener("load", function () {
      var w = qr.naturalWidth;
      qr.style.width = w && w < 200 ? Math.min(320, w * 3) + "px" : "100%";
    });
    // 每 20s 重新拉一次二维码图片（服务端同时会自动刷新原图）
    setInterval(function () {
      if (!finished) qr.src = "qr?token=" + TOKEN + "&t=" + Date.now();
    }, 20000);
    qr.onerror = function () {
      if (!finished) msg.innerHTML = '<span class="err">二维码加载失败，请刷新页面重试</span>';
    };
    setInterval(function () {
      if (finished) return;
      fetch("status?token=" + TOKEN).then(function (r) { return r.json(); }).then(function (j) {
        var d = j.data || {};
        if (d.status === "done") {
          finished = true;
          msg.innerHTML = '<span class="ok">✅ 登录成功！已绑定 QQ ' + (d.qq || "") +
            '<br>回到 QQ 发送命令即可开始游戏</span>';
        } else if (d.status === "failed") {
          finished = true;
          msg.innerHTML = '<span class="err">❌ ' + (d.error || "登录失败，请重新发起") + "</span>";
        } else if (d.status === "expired") {
          finished = true;
          msg.innerHTML = '<span class="err">链接已过期，请在 QQ 里重新发送命令获取新的登录链接</span>';
        } else if (d.status === "registering") {
          msg.innerHTML = '<span class="spin"></span>扫码成功，正在登记账号…';
        }
      }).catch(function () {});
    }, 2000);
  }
})();
</script>
</body>
</html>`;
}

const server = createServer(async (req, res) => {
  try {
    const u = new URL(req.url, `http://${req.headers.host || "localhost"}`);
    const path = u.pathname;
    const token = u.searchParams.get("token") || "";

    if (req.method === "GET" && (path === "/" || path === "")) {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
      res.end(INDEX_HTML);
      return;
    }

    if (req.method === "GET" && path === "/api/v1/health") {
      let active = 0;
      for (const s of sessions.values()) if (isActive(s)) active++;
      return ok(res, { status: "ok", service: "qq-login", activeSessions: active, maxSessions: MAX_SESSIONS });
    }

    // 机器人调用：创建登录会话（走隧道时校验 X-Login-Key）
    if (req.method === "POST" && path === "/api/session") {
      if (API_KEY && req.headers["x-login-key"] !== API_KEY) {
        return fail(res, 401, "unauthorized", "密钥错误");
      }
      let body = {};
      try {
        body = JSON.parse(await readBody(req));
      } catch {
        return fail(res, 400, "invalid_param", "请求体无效");
      }
      const openid = typeof body.openid === "string" ? body.openid.trim() : "";
      if (!openid || openid.length > 200 || /[\r\n"']/.test(openid)) {
        return fail(res, 400, "invalid_param", "openid 无效");
      }
      const r = createSession(openid);
      if (r.error) return fail(res, 429, "too_many", r.error);
      return ok(res, {
        token: r.token,
        loginUrl: `${PUBLIC_URL}/login?token=${r.token}`,
        expiresIn: Math.round(SESSION_TTL_MS / 1000),
      });
    }

    if (req.method === "GET" && path === "/login") {
      const s = sessions.get(token);
      if (!s) return fail(res, 404, "not_found", "链接无效");
      const expired = Date.now() > s.expiresAt && s.status !== "done" && s.status !== "failed";
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
      res.end(loginPageHtml(token, expired));
      return;
    }

    if (req.method === "GET" && path === "/qr") {
      const s = sessions.get(token);
      if (!s) return fail(res, 404, "not_found", "链接无效");
      try {
        const buf = await getQr(s);
        res.writeHead(200, { "Content-Type": s.qrMime || "image/png", "Cache-Control": "no-store" });
        res.end(buf);
      } catch (e) {
        fail(res, e.status || 503, e.code || "unavailable", e.message);
      }
      return;
    }

    if (req.method === "GET" && path === "/status") {
      const s = sessions.get(token);
      if (!s) return fail(res, 404, "not_found", "链接无效");
      const expired = Date.now() > s.expiresAt && s.status !== "done" && s.status !== "failed";
      const status = expired ? "expired" : s.status;
      const data = { status };
      if (s.status === "done" && s.qq) data.qq = s.qq;
      if (s.status === "failed" && s.error) data.error = s.error;
      return ok(res, data);
    }

    fail(res, 404, "not_found", "未知路径");
  } catch (e) {
    console.error("[http] 处理出错:", e.message);
    try {
      fail(res, 500, "internal", "服务器内部错误");
    } catch {
      /* 响应已损坏 */
    }
  }
});

// ─── 启动 / 关闭 ──────────────────────────────────────────────────────
server.listen(PORT, HOST, () => {
  console.log("🚀 Q宠大乐斗登录服务已启动");
  console.log(`   监听地址: http://${HOST}:${PORT}（仅本机，公网请通过隧道转发）`);
  console.log(`   公开地址: ${PUBLIC_URL}`);
  console.log(`   dld API:  ${DLD_API_BASE}`);
  console.log(`   绑定文件: ${BINDINGS_FILE}`);
  console.log(`   浏览器:   ${CHROME || "⚠️ 未找到 Chrome/Edge，扫码登录将不可用"}`);
  if (PUBLIC_URL.startsWith("http://127.0.0.1")) {
    console.log("   ℹ️  未设置 QQLOGIN_PUBLIC_URL：发给用户的登录链接将是本机地址，公网用户无法访问。用隧道时请设置。");
  }
});

let shuttingDown = false;
async function shutdown() {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log("\n👋 正在关闭…");
  for (const s of sessions.values()) await cleanupSession(s);
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3000).unref?.();
}
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
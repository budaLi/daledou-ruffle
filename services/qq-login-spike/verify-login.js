// 可行性验证：无头浏览器打开乐斗登录页，用户扫码后抓取 cookie 三件套。
// 安全铁律：绝不打印 openId / accessToken / cookie 的值，只输出 QQ 号与布尔信息。
import { chromium } from 'playwright-core';
import { existsSync, writeFileSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const HERE = dirname(fileURLToPath(import.meta.url));
const CHROME_CANDIDATES = [
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
  process.env.LOCALAPPDATA + '\\Google\\Chrome\\Application\\chrome.exe',
  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
  'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
];
const CHROME = CHROME_CANDIDATES.find((p) => p && existsSync(p));

// 与安卓端 DldNativeBridge 一致的登录入口
const LOGIN_URL = 'https://dld.qzapp.z.qq.com/qpet/cgi-bin/phonepk?cmd=index&channel=0';
// 干净桌面 Chrome UA（去掉 HeadlessChrome 标记）
const UA =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

const SHOT = join(HERE, 'qr.png');
const SHOT_TIMEOUT = join(HERE, 'qr-timeout.png');
const COOKIE_FILE = join(HERE, 'captured-cookie.txt');
const SCAN_TIMEOUT_MS = 4 * 60 * 1000; // 给用户 4 分钟扫码

const log = (...a) => console.log(...a);

function findChrome() {
  if (!CHROME) {
    log('ERROR 找不到 Chrome/Edge 可执行文件');
    process.exit(2);
  }
  return CHROME;
}

// 从全部 cookie 中提取 openId/accessToken/newuin 三件套。
// 优先同一域名下的完整三件套；否则跨域名合并（与安卓 captureCookie 语义一致）。
function extractTriple(cookies) {
  const byDomain = new Map();
  for (const c of cookies) {
    const d = (c.domain || '').replace(/^\./, '');
    if (!byDomain.has(d)) byDomain.set(d, {});
    // 名称大小写不敏感匹配
    const name = c.name.toLowerCase();
    let key = null;
    if (name === 'openid') key = 'openId';
    else if (name === 'accesstoken') key = 'accessToken';
    else if (name === 'newuin') key = 'newuin';
    if (key) byDomain.get(d)[key] = c.value;
  }

  const GAME_DOMAINS = [
    'dld.qzapp.z.qq.com',
    'dld.3g.qq.com',
    'fight.pet.qq.com',
    'qq.com',
  ];

  // 1) 同域完整三件套，优先游戏域名
  for (const d of GAME_DOMAINS) {
    const m = byDomain.get(d);
    if (m && m.openId && m.accessToken && m.newuin) {
      return build(d, m, false);
    }
  }
  for (const [d, m] of byDomain) {
    if (m.openId && m.accessToken && m.newuin) {
      return build(d, m, false);
    }
  }

  // 2) 跨域名合并
  let openId, accessToken, newuin;
  for (const [d, m] of byDomain) {
    if (!openId && m.openId) openId = m.openId;
    if (!accessToken && m.accessToken) accessToken = m.accessToken;
    if (!newuin && m.newuin) newuin = m.newuin;
  }
  if (openId && accessToken && newuin) {
    return build('merged', { openId, accessToken, newuin }, true);
  }
  return null;
}

function build(domain, m, merged) {
  const cookie = `openId=${m.openId}; accessToken=${m.accessToken}; newuin=${m.newuin}`;
  const qqDigits = String(m.newuin).replace(/\D/g, '');
  return {
    cookie,
    // 只输出安全信息：QQ 号、来源域名、是否合并、各字段是否就位
    meta: {
      qq: qqDigits || null,
      domain,
      merged,
      hasOpenId: Boolean(m.openId),
      hasAccessToken: Boolean(m.accessToken),
      hasNewuin: Boolean(m.newuin),
    },
  };
}

async function main() {
  const browser = await chromium.launch({
    executablePath: findChrome(),
    headless: true,
    args: [
      '--disable-blink-features=AutomationControlled',
      '--no-sandbox',
      '--disable-dev-shm-usage',
      '--lang=zh-CN',
    ],
    ignoreDefaultArgs: ['--enable-automation'],
  });

  const context = await browser.newContext({
    userAgent: UA,
    viewport: { width: 1280, height: 900 },
    locale: 'zh-CN',
    timezoneId: 'Asia/Shanghai',
  });
  // 隐藏 webdriver 标记
  await context.addInitScript(() => {
    Object.defineProperty(navigator, 'webdriver', { get: () => undefined });
  });

  const page = await context.newPage();

  log('LOADING', LOGIN_URL);
  try {
    await page.goto(LOGIN_URL, { waitUntil: 'domcontentloaded', timeout: 60000 });
  } catch (e) {
    log('ERROR 打开登录页失败:', e && e.message);
    await page.screenshot({ path: SHOT_TIMEOUT }).catch(() => {});
    await browser.close();
    process.exit(3);
  }
  try {
    await page.waitForLoadState('networkidle', { timeout: 15000 });
  } catch {}
  await page.waitForTimeout(4000);

  log('FINAL_URL', page.url());
  const title = await page.title().catch(() => '');
  log('TITLE', title || '(空)');

  await page.screenshot({ path: SHOT });
  log('QR_READY', SHOT);
  log('请立刻用手机 QQ 扫码；脚本将继续轮询 cookie，最长 4 分钟。');

  const start = Date.now();
  let captured = null;
  let lastStatusLog = 0;
  while (Date.now() - start < SCAN_TIMEOUT_MS) {
    const cookies = await context.cookies().catch(() => []);
    captured = extractTriple(cookies);
    if (captured) break;
    const elapsed = Math.round((Date.now() - start) / 1000);
    if (elapsed - lastStatusLog >= 20) {
      lastStatusLog = elapsed;
      log(`POLLING... ${elapsed}s 已等待，尚未抓到三件套`);
    }
    await page.waitForTimeout(2000);
  }

  if (captured) {
    log('CAPTURED 成功抓到 cookie 三件套');
    log('META', JSON.stringify(captured.meta));
    // cookie 值只写入本地文件（0600），绝不打印
    writeFileSync(COOKIE_FILE, captured.cookie, { mode: 0o600 });
    log('COOKIE_SAVED', COOKIE_FILE, '（值不打印，仅落盘供后续登记）');
  } else {
    log('TIMEOUT', Math.round(SCAN_TIMEOUT_MS / 1000) + 's 内未抓到三件套');
    await page.screenshot({ path: SHOT_TIMEOUT }).catch(() => {});
    log('已保存超时截图:', SHOT_TIMEOUT);
  }

  await browser.close();
  log('DONE');
}

main().catch((e) => {
  log('ERROR', e && e.stack ? e.stack : e);
  process.exit(1);
});
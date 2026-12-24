/**
 * dld 独立 QQ 机器人
 *
 * 直接监听 QQ 消息（群聊 @消息 / 私聊消息），解析命令（# 前缀可选），
 * 调用 dld 原生 API，回复结果。
 * 不依赖 dsh、不需要 DeepSeek、零成本。
 *
 * 启动前设置环境变量：
 *   QQBOT_APP_ID     - QQ 开放平台 AppID
 *   QQBOT_APP_SECRET - QQ 开放平台 AppSecret
 *   DLD_API_TOKEN    - dld API token（或自动从数据目录读取）
 *
 * 可选：
 *   DLD_API_BASE     - dld API 地址（默认 http://127.0.0.1:8765）
 */

import { QQBot } from "@tencent-connect/qqbot-nodejs";
import { readFileSync, existsSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { homedir } from "node:os";

const __dirname = dirname(fileURLToPath(import.meta.url));

// ─── 配置加载 ───────────────────────────────────────────────────────────────

const appId = process.env.QQBOT_APP_ID;
const appSecret = process.env.QQBOT_APP_SECRET;

if (!appId || !appSecret) {
  console.error("❌ 请设置环境变量 QQBOT_APP_ID 和 QQBOT_APP_SECRET");
  process.exit(1);
}

const dldBase = (process.env.DLD_API_BASE || "http://127.0.0.1:8765").replace(/\/+$/, "");

function loadDldToken() {
  if (process.env.DLD_API_TOKEN) return process.env.DLD_API_TOKEN;
  // 默认路径：%LOCALAPPDATA%\gaoyuanqi\dld\data\api_token.txt
  const localAppData = process.env.LOCALAPPDATA || join(homedir(), "AppData", "Local");
  const tokenPath = join(localAppData, "gaoyuanqi", "dld", "data", "api_token.txt");
  if (existsSync(tokenPath)) {
    try {
      return readFileSync(tokenPath, "utf8").trim();
    } catch {
      return null;
    }
  }
  return null;
}

const dldToken = loadDldToken();
if (!dldToken) {
  console.error("❌ 请设置 DLD_API_TOKEN 环境变量，或确保 api_token.txt 存在");
  process.exit(1);
}

// ─── dld API 客户端 ─────────────────────────────────────────────────────────

async function dldRequest(method, path, body) {
  const url = `${dldBase}${path}`;
  const headers = {
    "Authorization": `Bearer ${dldToken}`,
    "Content-Type": "application/json",
  };

  const options = { method, headers };
  if (body) options.body = JSON.stringify(body);

  const res = await fetch(url, options);
  const parsed = await res.json().catch(() => null);

  if (!res.ok) {
    const errObj = parsed?.error;
    const msg = errObj?.message || errObj || `HTTP ${res.status}`;
    const e = new Error(typeof msg === "string" ? msg : JSON.stringify(msg));
    // 保留错误码（如 busy）供调用方做友好提示
    if (errObj && typeof errObj === "object") e.code = errObj.code;
    throw e;
  }
  // 成功响应统一包在 {ok, data, meta} 信封里，解包取 data
  if (parsed && typeof parsed === "object" && "ok" in parsed && "data" in parsed) {
    return parsed.data;
  }
  return parsed;
}

// ─── 登录门禁（与 qq-login 服务共用绑定文件） ──────────────────────────────

const loginBase = (process.env.QQLOGIN_BASE || "http://127.0.0.1:8787").replace(/\/+$/, "");
const loginApiKey = process.env.QQLOGIN_API_KEY || "";
const bindingsFile =
  process.env.QQ_BINDINGS_FILE || join(__dirname, "..", "qq-login", "data", "bindings.json");

/** 读取某 openid 的绑定；未绑定返回 null */
function readBinding(openid) {
  try {
    const all = JSON.parse(readFileSync(bindingsFile, "utf8"));
    const b = all && typeof all === "object" ? all[openid] : null;
    return b && b.qq ? b : null;
  } catch {
    return null;
  }
}

/** 向登录服务申请一个新的扫码登录会话；返回 {token, loginUrl} */
async function createLoginSession(openid) {
  const headers = { "Content-Type": "application/json" };
  if (loginApiKey) headers["X-Login-Key"] = loginApiKey;
  let res;
  try {
    res = await fetch(`${loginBase}/api/session`, {
      method: "POST",
      headers,
      body: JSON.stringify({ openid }),
    });
  } catch {
    throw new Error("登录服务未启动，请联系管理员");
  }
  const parsed = await res.json().catch(() => null);
  if (!res.ok || !parsed || parsed.ok !== true) {
    throw new Error(parsed?.error?.message || `登录服务返回异常（HTTP ${res.status}）`);
  }
  return { token: parsed.data.token, loginUrl: parsed.data.loginUrl };
}

// ─── 扫码登录：二维码图片直发聊天（手机打不开链接时也能扫码） ───────────────

const QR_FETCH_TIMEOUT_MS = 90_000;      // 首次请求会触发无头浏览器启动（约 10-30 秒），留足余量
const QR_RETRY_DELAY_MS = 8_000;         // 二维码未就绪（503）时的等待重试间隔
const WATCH_INTERVAL_MS = 5_000;         // 登录状态轮询间隔
const WATCH_DEADLINE_MS = 11 * 60_000;   // 监听截止时间（会话有效期 10 分钟，稍留余量）
const QR_REFRESH_INTERVAL_MS = 60_000;   // 定期重拉二维码、变化则重发的间隔
const MAX_QR_RESENDS = 3;                // 二维码重发次数上限（防刷屏）

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** 拉取二维码原图字节。/qr 无需鉴权；404/410=会话已结束，503=尚未就绪 */
async function fetchQrBytes(token, timeoutMs = QR_FETCH_TIMEOUT_MS) {
  let res;
  try {
    res = await fetch(`${loginBase}/qr?token=${encodeURIComponent(token)}`, {
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (err) {
    const e = new Error("登录服务连接失败或二维码生成超时");
    e.cause = err;
    throw e;
  }
  if (res.status === 404 || res.status === 410) {
    const e = new Error("登录会话已结束或已过期");
    e.code = "gone";
    throw e;
  }
  if (res.status === 503) {
    const e = new Error("二维码尚未就绪");
    e.code = "not_ready";
    throw e;
  }
  if (!res.ok) throw new Error(`获取二维码失败（HTTP ${res.status}）`);
  const buffer = Buffer.from(await res.arrayBuffer());
  // 真二维码 PNG 仅 ~430-450 字节（111×111），旧的 ≥500 字节门槛会误杀；
  // 改用魔数 + PNG 尺寸校验：整页截图（1280×900）和坏图直接拒收。
  const bad = (msg) => {
    const e = new Error(msg);
    e.code = "bad_image"; // 非 not_ready：不重试，直接走链接兜底
    return e;
  };
  const isPng = buffer.length > 24 && buffer.readUInt32BE(0) === 0x89504e47;
  const isJpg = buffer.length > 4 && buffer[0] === 0xff && buffer[1] === 0xd8;
  if (!isPng && !isJpg) throw bad("二维码图像格式异常");
  if (buffer.length < 200) throw bad("二维码图像过小");
  if (isPng) {
    const w = buffer.readUInt32BE(16);
    const h = buffer.readUInt32BE(20);
    if (w < 40 || h < 40 || w > 600 || h > 600)
      throw bad(`二维码尺寸异常（${w}×${h}），疑似非二维码图`);
  }
  return buffer;
}

/** 获取二维码图片；503（尚未就绪，无头浏览器还在启动）时等待后重试一次 */
async function fetchQrImage(token) {
  try {
    return await fetchQrBytes(token);
  } catch (err) {
    if (err.code !== "not_ready") throw err;
    await sleep(QR_RETRY_DELAY_MS);
    return await fetchQrBytes(token, 60_000);
  }
}

/** 查询登录会话状态；返回 {status, qq?, error?}；会话不存在时抛错（err.status=404） */
async function fetchLoginStatus(token) {
  const res = await fetch(`${loginBase}/status?token=${encodeURIComponent(token)}`, {
    signal: AbortSignal.timeout(10_000),
  });
  if (!res.ok) {
    const e = new Error(`登录状态查询失败（HTTP ${res.status}）`);
    e.status = res.status;
    throw e;
  }
  const parsed = await res.json().catch(() => null);
  return parsed?.data || null;
}

/** 发送二维码图片（带说明文字）；失败返回 false，由调用方决定降级 */
async function sendQrImage(replyTarget, buffer, caption) {
  try {
    await bot.sendImage(replyTarget, { buffer }, { content: caption });
    return true;
  } catch (err) {
    console.error(`❌ 二维码图片发送失败: ${err.message}`);
    return false;
  }
}

/** 发送登录结果通知：先随原消息被动回复，失败改主动推送，再失败只记日志 */
async function sendNotice(replyTarget, text) {
  try {
    await bot.sendText(replyTarget, text);
    return;
  } catch (err) {
    console.error(`⚠️ 登录通知被动回复失败，改用主动推送: ${err.message}`);
  }
  try {
    await bot.sendText({ scope: replyTarget.scope, targetId: replyTarget.targetId }, text);
  } catch (err) {
    console.error(`❌ 登录通知发送失败（用户可重发命令查看结果）: ${err.message}`);
  }
}

/** openid → 监听状态：同一用户同时只保留一个登录监听（重新发「登录」会取消旧的） */
const loginWatchers = new Map();

/**
 * 后台监听登录结果：
 * - 每 5 秒查一次状态，成功/失败/过期都主动通知用户；
 * - 每 60 秒重拉一次二维码（登录页会自动换票），字节变了就重发一张，最多 MAX_QR_RESENDS 次。
 */
function watchLoginSession(openid, token, replyTarget, firstQr) {
  const prev = loginWatchers.get(openid);
  if (prev) prev.cancelled = true;
  const state = { cancelled: false };
  loginWatchers.set(openid, state);

  const deadline = Date.now() + WATCH_DEADLINE_MS;
  let lastQr = firstQr || null;
  let nextRefreshAt = Date.now() + QR_REFRESH_INTERVAL_MS;
  let resendAttempts = 0;

  (async () => {
    try {
      while (!state.cancelled && Date.now() < deadline) {
        await sleep(WATCH_INTERVAL_MS);
        if (state.cancelled) break;

        // 定期重拉二维码：登录页可能已自动换票，字节不同则重发最新一张
        if (Date.now() >= nextRefreshAt) {
          nextRefreshAt = Date.now() + QR_REFRESH_INTERVAL_MS;
          try {
            const buf = await fetchQrBytes(token, 30_000);
            if (!lastQr) lastQr = buf; // 首次只记录基线，不发
            else if (resendAttempts < MAX_QR_RESENDS && !buf.equals(lastQr)) {
              resendAttempts++;
              if (await sendQrImage(replyTarget, buf, "🔄 二维码已刷新，请扫这张最新的")) {
                lastQr = buf;
              }
            }
          } catch {
            /* 410/503/超时：交给状态轮询判断会话是否结束 */
          }
        }

        let st;
        try {
          st = await fetchLoginStatus(token);
        } catch (err) {
          if (err.status === 404) break; // 会话已被清理（如服务重启），静默结束
          continue;
        }
        if (!st) continue;
        if (st.status === "done") {
          await sendNotice(
            replyTarget,
            `✅ 登录成功！已绑定乐斗账号 QQ ${st.qq || ""}`.trimEnd()
          );
          break;
        }
        if (st.status === "failed") {
          await sendNotice(
            replyTarget,
            `❌ 登录失败：${st.error || "未知原因"}\n请重新发送「登录」再试。`
          );
          break;
        }
        if (st.status === "expired") {
          await sendNotice(replyTarget, "⏰ 登录二维码已过期，请重新发送「登录」获取新的。");
          break;
        }
      }
    } catch (err) {
      console.error(`❌ 登录监听异常: ${err.message}`);
    } finally {
      if (loginWatchers.get(openid) === state) loginWatchers.delete(openid);
    }
  })();
}

/**
 * 完整登录引导：创建会话 → 拉二维码图 → 发图（失败降级发链接）→ 启动结果监听。
 * gateNote 非空时用于门禁场景（用户执行其他命令触发登录），出现在降级链接文案里。
 */
async function sendLoginQr(replyTarget, openid, { caption, gateNote }) {
  const session = await createLoginSession(openid);
  await bot.sendText(replyTarget, "⏳ 正在生成登录二维码，请稍候（约 10-30 秒）…");

  let qr;
  try {
    qr = await fetchQrImage(session.token);
  } catch (err) {
    console.error(`❌ 二维码获取失败: ${err.message}`);
    await bot.sendText(
      replyTarget,
      `${gateNote || "二维码暂时生成失败 😥"}\n请改用链接登录：\n${session.loginUrl}\n\n链接 10 分钟内有效。`
    );
    return;
  }

  const sent = await sendQrImage(replyTarget, qr, caption);
  if (!sent) {
    await bot.sendText(
      replyTarget,
      `${gateNote || "二维码图片发送失败 😥"}\n请改用链接登录：\n${session.loginUrl}\n\n链接 10 分钟内有效。`
    );
    return;
  }
  watchLoginSession(openid, session.token, replyTarget, qr);
}

// ─── 任务索引缓存（中文名 / 拼音 id → 规范中文任务名） ─────────────────────

const taskIndex = new Map();
let taskIndexAt = 0;
const TASK_INDEX_TTL_MS = 10 * 60 * 1000;

/** 从 dld API 拉取全部任务，重建索引（失败只记日志，不抛异常） */
async function refreshTaskIndex() {
  try {
    const data = await dldRequest("GET", "/api/v1/tasks");
    const list = Array.isArray(data) ? data : data?.list || [];
    taskIndex.clear();
    for (const t of list) {
      const name = t.name || t.id;
      if (!name) continue;
      taskIndex.set(name, name);
      if (t.id) taskIndex.set(String(t.id).toLowerCase(), name);
    }
    taskIndexAt = Date.now();
    console.log(`📚 任务索引已更新（${list.length} 个任务）`);
  } catch (err) {
    console.error(`❌ 任务索引更新失败: ${err.message}`);
  }
}

/** 按命令名查规范任务名（中文名或拼音 id，忽略大小写）；找不到返回 null */
function findTask(name) {
  const key = String(name);
  return taskIndex.get(key) ?? taskIndex.get(key.toLowerCase()) ?? null;
}

// ─── 命令处理 ───────────────────────────────────────────────────────────────

const HELP_TEXT = `【大乐斗机器人】使用方法：

◆ 私聊机器人（推荐）：直接发命令，不用 @、不用 #
   状态 · 任务 · 账号 · 查人 · 帮助 · 登录 · 乐斗 · 代玩

◆ 群聊：需要 @机器人（QQ 平台限制：群消息只有被 @ 时才推送给机器人），# 可省略
   @机器人 状态

命令列表：
  帮助 - 显示此帮助
  登录 - 获取登录二维码图片（绑定你的乐斗账号）
  乐斗 - 执行乐斗任务
  代玩 - 提交代玩任务（异步）
  任务 - 查看所有可用任务
  账号 - 查看你绑定的账号
  状态 - 查看最近任务进度/结果（无任务时显示今日活跃度）；状态 <job_id> 查指定任务
  查人 - 查看大乐斗玩家资料：查人 <QQ号>

全部任务都可直接用任务名触发（中文名或拼音 id 均可，如「武林」「分享」），
执行任务同样需要先绑定账号（与乐斗/代玩一致）。

说明：执行乐斗/代玩等命令前需先扫码登录绑定账号；
未登录时会收到登录二维码图片，用手机 QQ「扫一扫」扫码，成功后即可正常操作。`;

async function cmdHelp() {
  return HELP_TEXT;
}

async function cmdLedou(args, qq) {
  const body = { task: "乐斗", wait: true };
  if (qq) body.qq = qq;

  const result = await dldRequest("POST", "/api/v1/tasks/run", body);

  if (result.job_id) {
    return `乐斗任务已提交\n发送「状态」查看结果`;
  }
  return formatResult(result, "乐斗");
}

async function cmdDaiwan(args, qq) {
  const body = { task: "代玩" };
  if (qq) body.qq = qq;

  const result = await dldRequest("POST", "/api/v1/tasks/run", body);

  if (result.job_id) {
    return `代玩任务已提交\n发送「状态」查看进度`;
  }
  return formatResult(result, "代玩");
}

async function cmdTasks() {
  const data = await dldRequest("GET", "/api/v1/tasks");
  const list = Array.isArray(data) ? data : data?.list || [];
  if (list.length === 0) {
    return "暂无可用任务";
  }
  const names = list.map(t => t.name || t.id).join("、");
  return `共 ${list.length} 个任务：\n${names}`;
}

async function cmdAccounts(args, qq) {
  if (!qq) return "你还未绑定账号，发送「登录」获取登录二维码";
  return `你已绑定账号：QQ ${qq}\n如需更换账号，发送「登录」重新扫码。`;
}

async function cmdStatus(args, qq) {
  const jobId = args[0];
  if (!jobId) {
    // 不带参数：显示最近一个任务的状态；没有任何任务时回落到今日活跃度
    const latest = await latestJob();
    if (!latest) return cmdActivity(qq);
    // 列表摘要里没有报告/错误，done/failed 需要再拉一次详情
    if (latest.status === "done" || latest.status === "failed") {
      const detail = await dldRequest("GET", `/api/v1/jobs/${latest.job_id}`);
      return formatJob(detail);
    }
    return formatJob(latest);
  }

  const job = await dldRequest("GET", `/api/v1/jobs/${jobId}`);
  return formatJob(job);
}

/** 最近一个 job 的摘要（列表最新在前）；查询失败或为空时返回 null */
async function latestJob() {
  try {
    const data = await dldRequest("GET", "/api/v1/jobs");
    const list = Array.isArray(data) ? data : data?.list || [];
    return list[0] || null;
  } catch {
    return null;
  }
}

/** 把 job（摘要或详情）格式化为 QQ 回复 */
function formatJob(job) {
  const task = job.task || "任务";
  switch (job.status) {
    case "done": {
      const report = job.report || job;
      if (report && typeof report === "object" && typeof report.total === "number") {
        return formatResult({ task: job.task, report }, job.task);
      }
      return `✅ ${task} 已完成`;
    }
    case "failed":
      return `❌ ${task} 失败：${job.error || "未知错误"}`;
    case "running":
      return `⏳ ${task} 执行中（已 ${fmtElapsed(job.elapsed_seconds)}），完成后发送「状态」查看结果`;
    case "queued":
      return `⏳ ${task} 排队中，请稍后再查`;
    default:
      return `未知状态：${job.status}`;
  }
}

/** 秒数 → 中文耗时 */
function fmtElapsed(sec) {
  if (sec == null || !Number.isFinite(sec)) return "片刻";
  if (sec < 60) return `${Math.round(sec)} 秒`;
  const m = Math.floor(sec / 60);
  const s = Math.round(sec % 60);
  return s > 0 ? `${m} 分 ${s} 秒` : `${m} 分钟`;
}

async function cmdActivity(qq) {
  const qs = qq ? `?account=${encodeURIComponent(qq)}` : "";
  const data = await dldRequest("GET", `/api/v1/activity${qs}`);
  if (!data) return "暂无活跃度数据";
  // 精简显示：QQ + 活跃度 + 乐斗次数（不带原始值等细节）
  const lines = [];
  if (data.account) lines.push(`【今日活跃度】QQ ${data.account}`);
  if (data.score != null) lines.push(`活跃度：${data.score}`);
  const fights = data.counters && data.counters.fights;
  if (fights != null) lines.push(`乐斗次数：${fights}`);
  if (lines.length > 0) return lines.join("\n");
  if (typeof data.text === "string" && data.text) return data.text;
  return "暂无活跃度数据";
}

/** 查人：查询某 QQ 号的大乐斗玩家资料 */
async function cmdCharen(args, qq) {
  const uin = String(args[0] || "").trim();
  if (!/^\d{5,12}$/.test(uin)) {
    return "用法：查人 <QQ号>\n例如：查人 123456789\n（QQ 号需为 5-12 位数字）";
  }
  let data;
  try {
    const qs = `uin=${encodeURIComponent(uin)}${qq ? `&account=${encodeURIComponent(qq)}` : ""}`;
    data = await dldRequest("GET", `/api/v1/profile?${qs}`);
  } catch (err) {
    if (err.code === "player_not_found") {
      return `未在大乐斗中找到 QQ ${uin} 的角色资料，请确认对方玩过大乐斗。`;
    }
    if (err.code === "account_required") {
      return "已登记多个账号，无法确定查谁的资料，请重新发送「登录」绑定账号。";
    }
    throw err;
  }
  if (data && typeof data.text === "string" && data.text) return data.text;
  // 兜底：从 summary 拼简要资料
  const s = data?.summary;
  if (s && typeof s === "object" && s.name) {
    const attrs = [];
    if (s.title) attrs.push(`称号：${s.title}`);
    if (s.sect) attrs.push(`门派：${s.sect}`);
    if (s.hp) attrs.push(`生命：${s.hp}`);
    if (s.lilian) attrs.push(`历练：${s.lilian}`);
    const lines = [`【大乐斗资料】${s.name}（QQ ${s.uin || uin}）`];
    if (attrs.length > 0) lines.push(attrs.join(" ｜ "));
    return lines.join("\n");
  }
  return `未获取到 QQ ${uin} 的大乐斗资料`;
}

// ─── 结果渲染 ───────────────────────────────────────────────────────────────

/** QQ 回复日志行/字符上限（防止消息过长被平台截断） */
const MAX_REPLY_LINES = 15;
const MAX_REPLY_CHARS = 1500;
const LOG_HEADER = "—— 日志 ——";
const LOG_OMITTED_RE = /^…前 (\d+) 条已省略$/;
const LOG_LINE_RE = /^(\d{2}:\d{2}:\d{2}) \| [^|]+ \| [^：]*：([\s\S]*)$/;

/**
 * 从报告提取日志行。
 * 优先用结构化 report.lines（新版 API），否则退回解析 summary 文本。
 * 返回 { lines: [{time, text}], omitted }。
 */
function extractLogLines(report) {
  if (Array.isArray(report.lines) && report.lines.length > 0) {
    return {
      lines: report.lines.map((l) => ({ time: l.time || "", text: l.result || "" })),
      omitted: typeof report.omitted_lines === "number" ? report.omitted_lines : 0,
    };
  }
  // 兜底：解析 summary 里的「—— 日志 ——」段
  const summary = typeof report.summary === "string" ? report.summary : "";
  const idx = summary.indexOf(LOG_HEADER);
  if (idx === -1) return { lines: [], omitted: 0 };
  let omitted = 0;
  const lines = [];
  for (const raw of summary.slice(idx + LOG_HEADER.length).split("\n")) {
    const line = raw.trim();
    if (!line) continue;
    const m = LOG_LINE_RE.exec(line);
    if (m) lines.push({ time: m[1], text: m[2] });
    else {
      const om = LOG_OMITTED_RE.exec(line);
      if (om) omitted = Number(om[1]);
    }
  }
  return { lines, omitted };
}

/** 把任务执行结果格式化为 QQ 回复（任务名 + 真实执行日志，不重复播报统计） */
function formatResult(result, taskLabel) {
  if (typeof result === "string") return result;
  if (!result || typeof result !== "object") return String(result ?? "");

  // 同步执行响应：{mode, task, qq, report:{...}}
  const report = result.report ?? result;
  const taskName = taskLabel || result.task || "任务";

  if (typeof report === "object" && report !== null) {
    const hasStats =
      typeof report.total === "number" && typeof report.succeeded === "number";
    const failed = report.failed ?? 0;
    const elapsed =
      typeof report.elapsed_seconds === "number" ? ` · 耗时 ${report.elapsed_seconds}s` : "";

    const parts = [];
    if (hasStats) {
      parts.push(
        failed > 0
          ? `⚠️ 「${taskName}」部分失败（${report.succeeded}/${report.total} 个账号成功，失败 ${failed}${elapsed}）`
          : `✅ 「${taskName}」执行完成（${report.succeeded}/${report.total} 个账号${elapsed}）`
      );
    }

    const { lines, omitted } = extractLogLines(report);
    if (lines.length > 0) {
      const shown = lines.slice(-MAX_REPLY_LINES);
      const skipped = lines.length - shown.length + omitted;
      const rendered = shown.map((l) => `${l.time} ${l.text}`.trim()).join("\n");
      parts.push(
        `执行日志：\n${rendered}` + (skipped > 0 ? `\n（前 ${skipped} 条省略）` : "")
      );
    } else if (failed === 0) {
      parts.push("执行日志：无操作日志（今日可能已完成或无可领取内容）");
    }

    if (Array.isArray(report.failures) && report.failures.length > 0) {
      const failLines = report.failures.map(([qq, msg]) => `  ${qq}: ${msg}`).join("\n");
      parts.push(`失败明细：\n${failLines}`);
    }

    if (parts.length === 0 && typeof report.summary === "string" && report.summary) {
      parts.push(report.summary); // 极端兜底：没有任何可用结构时退回摘要原文
    }
    if (parts.length > 0) {
      const text = parts.join("\n\n");
      return text.length > MAX_REPLY_CHARS ? text.slice(0, MAX_REPLY_CHARS) + "…" : text;
    }
  }
  return JSON.stringify(result, null, 2);
}

/** 执行任意任务（任务名兜底路由）：同步执行；代玩等长任务由 API 自动转 job */
async function runTaskCommand(taskName, qq) {
  const body = { task: taskName, wait: true };
  if (qq) body.qq = qq;
  let result;
  try {
    result = await dldRequest("POST", "/api/v1/tasks/run", body);
  } catch (err) {
    if (err.code === "busy") {
      return "⏳ 当前有其他任务正在执行，请稍后再试（发送「状态」查看进度）";
    }
    throw err;
  }
  if (result.job_id) {
    return `「${taskName}」已提交\n发送「状态」查看进度`;
  }
  return formatResult(result, taskName);
}

/** 任务名未识别时给子串匹配建议（如「电脑武林」→「武林」） */
function suggestTask(name) {
  const key = String(name).toLowerCase();
  if (!key) return [];
  const out = [];
  for (const canonical of taskIndex.values()) {
    const lower = canonical.toLowerCase();
    if (lower === key || out.includes(canonical)) continue;
    if (lower.includes(key) || key.includes(lower)) {
      out.push(canonical);
      if (out.length >= 3) break;
    }
  }
  return out;
}

// ─── 消息路由 ───────────────────────────────────────────────────────────────

const COMMANDS = {
  "帮助": cmdHelp,
  "乐斗": cmdLedou,
  "代玩": cmdDaiwan,
  "任务": cmdTasks,
  "账号": cmdAccounts,
  "状态": cmdStatus,
  "查人": cmdCharen,
};

/** 所有可识别的命令名（含特殊的「登录」） */
const KNOWN_COMMANDS = new Set([...Object.keys(COMMANDS), "登录"]);

function parseCommand(text, { requireKnown = false } = {}) {
  // 去掉可能的 @机器人 前缀（群聊场景）
  let cleaned = text.replace(/^@[^\s]+\s*/, "").trim();

  // # 前缀可选："#状态" 与 "状态" 都识别
  if (cleaned.startsWith("#")) cleaned = cleaned.slice(1).trim();
  if (!cleaned) return null;

  const spaceIdx = cleaned.search(/\s/);
  const name = spaceIdx === -1 ? cleaned : cleaned.slice(0, spaceIdx);
  const args =
    spaceIdx === -1
      ? []
      : cleaned.slice(spaceIdx + 1).trim().split(/\s+/).filter(Boolean);

  // requireKnown：防误触场景（群里不 @ 的消息）只认已知命令，其余一律忽略
  if (requireKnown && !KNOWN_COMMANDS.has(name)) return null;

  return { name, args };
}

// ─── 启动 Bot ───────────────────────────────────────────────────────────────

const bot = new QQBot({
  appId,
  appSecret,
  logger: console,
});

bot.on("ready", () => {
  console.log("✅ QQ 机器人已连接");
  console.log(`📡 dld API: ${dldBase}`);
});

bot.on("error", (err) => {
  console.error("❌ Bot 错误:", err.message || err);
});

// 需要先扫码登录绑定账号才能使用的命令
const GATED = new Set(["乐斗", "代玩", "账号", "状态", "查人"]);

bot.on("message", async (ctx, msg) => {
  const text = msg.content?.trim() || "";
  // kind: "c2c"=私聊 | "group"=群聊；群聊分 GROUP_AT_MESSAGE_CREATE（被@，平台必推）
  // 与 GROUP_MESSAGE_CREATE（不被@，官方平台目前不推送，此处兜底处理）
  const kind = msg.kind || "?";
  const isGroupNoAt = kind === "group" && msg.rawEventType !== "GROUP_AT_MESSAGE_CREATE";
  console.log(`📩 收到消息 [${isGroupNoAt ? "群聊/无@" : kind}]: ${text}`);

  // 群里不 @ 的消息：只认已知命令词，防止机器人插话所有闲聊
  const parsed = parseCommand(text, { requireKnown: isGroupNoAt });
  if (!parsed) return; // 非命令消息，忽略

  const openid = msg.author?.id || "";

  // 群里不 @ 的消息：仅响应已绑定用户（未绑定者静默忽略；绑定需 @机器人 + 登录）
  if (isGroupNoAt && !readBinding(openid)) return;

  // 登录：发送二维码图片，用户用手机 QQ 扫码（已绑定用户重新扫码 = 换绑账号）
  if (parsed.name === "登录") {
    if (!openid) {
      await bot.sendText(msg.replyTarget, "无法识别你的身份，请重新发送一次命令");
      return;
    }
    try {
      await sendLoginQr(msg.replyTarget, openid, {
        caption:
          "📱 用手机 QQ「扫一扫」扫这张二维码登录\n" +
          "二维码 10 分钟内有效，过期或扫不上请重发「登录」\n" +
          "扫码成功后会自动通知你；已绑定用户重新扫码即更换账号",
      });
    } catch (err) {
      console.error(`❌ 登录二维码发送失败: ${err.message}`);
      await bot.sendText(msg.replyTarget, `登录服务暂不可用：${err.message}`);
    }
    return;
  }

  let handler = COMMANDS[parsed.name];
  let taskName = null;
  if (!handler) {
    // 不是内置命令 → 按任务名匹配（中文名或拼音 id，覆盖全部任务）
    taskName = findTask(parsed.name);
    if (!taskName && Date.now() - taskIndexAt > TASK_INDEX_TTL_MS) {
      await refreshTaskIndex(); // 索引为空或过期时补拉一次再试
      taskName = findTask(parsed.name);
    }
  }
  if (!handler && !taskName) {
    const suggestions = suggestTask(parsed.name);
    if (suggestions.length > 0) {
      await bot.sendText(
        msg.replyTarget,
        `未识别的命令「${parsed.name}」\n你是否想执行：${suggestions.map((s) => `「${s}」`).join("、")}？`
      );
    } else {
      await bot.sendText(msg.replyTarget, `未识别的命令「${parsed.name}」\n\n${HELP_TEXT}`);
    }
    return;
  }

  // 登录门禁：未绑定用户提示登录并发送二维码图片
  // 内置命令按 GATED 表判断；任务命令（兜底路由）一律需要门禁
  let qq = undefined;
  const needsGate = handler ? GATED.has(parsed.name) : true;
  if (needsGate) {
    if (!openid) {
      await bot.sendText(msg.replyTarget, "无法识别你的身份，请重新发送一次命令");
      return;
    }
    const binding = readBinding(openid);
    if (!binding) {
      try {
        await sendLoginQr(msg.replyTarget, openid, {
          caption:
            "你还未登录乐斗账号 📱\n" +
            "用手机 QQ「扫一扫」扫这张二维码登录\n" +
            "扫码成功后会自动通知你，然后再发送刚才的命令即可",
          gateNote: "你还未登录乐斗账号 📱",
        });
      } catch (err) {
        console.error(`❌ 登录二维码发送失败: ${err.message}`);
        await bot.sendText(
          msg.replyTarget,
          `登录服务暂不可用：${err.message}\n（请联系管理员检查 qq-login 服务）`
        );
      }
      return;
    }
    qq = binding.qq; // 强制使用绑定账号，命令里手打的 QQ 一律忽略
  }

  try {
    const reply = taskName
      ? await runTaskCommand(taskName, qq)
      : await handler(parsed.args, qq);
    if (reply) {
      await bot.sendText(msg.replyTarget, reply);
      console.log(`📤 已回复`);
    }
  } catch (err) {
    console.error(`❌ 命令执行失败: ${err.message}`);
    await bot.sendText(msg.replyTarget, `命令执行出错：${err.message}`);
  }
});

// 优雅退出
process.on("SIGINT", () => {
  console.log("\n👋 正在断开连接...");
  bot.stop();
  process.exit(0);
});

process.on("SIGTERM", () => {
  bot.stop();
  process.exit(0);
});

console.log("🚀 启动 dld QQ 机器人...");
void refreshTaskIndex(); // 启动即拉一次任务索引（失败不阻塞，查找时会重试）
// 启动重试：SDK 取 token 有 10 秒硬超时且启动失败不重试，网络抖动会直接崩进程；
// 这里加退避重试（5s 起步、封顶 30s），与 SDK 后台刷新循环的容错策略一致
for (let attempt = 1; ; attempt++) {
  try {
    await bot.start();
    break;
  } catch (err) {
    const delaySec = Math.min(5 * attempt, 30);
    console.error(`❌ 启动失败（第 ${attempt} 次）: ${err.message}，${delaySec} 秒后重试...`);
    await new Promise((r) => setTimeout(r, delaySec * 1000));
  }
}
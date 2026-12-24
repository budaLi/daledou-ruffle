// dld-bridge — dsh cordis 插件
//
// 把 dld 原生 HTTP API（`dld 接口`，默认 http://127.0.0.1:8765）桥接为
// dsh 机器人工具：
//   - dld_list_tasks  列出全部任务（~150 个）
//   - dld_run_task    执行单个任务（同步返回结果）或提交后台 job（代玩 / wait=false）
//   - dld_job         查询后台 job 状态与结果
//   - dld_accounts    列出已登记账号
// 并注入一段系统提示词，教 agent 把 QQ 群命令（#乐斗/#代玩/#任务/#账号/#帮助）
// 与自然语言请求映射到这些工具。
//
// 零外部依赖：只使用 Node 内置模块（fs/path/os）。
// 配置项与 token 解析规则见同目录 README.md。

import { readFileSync } from 'node:fs';
import { isAbsolute, join } from 'node:path';
import { homedir } from 'node:os';

export const name = 'dld-bridge';
export const inject = ['tools', 'systemPrompt'];

// ---------------------------------------------------------------------------
// 常量与默认值
// ---------------------------------------------------------------------------

const DEFAULT_API_BASE = 'http://127.0.0.1:8765';
const DEFAULT_TIMEOUT_SEC = 50; // 查询类请求超时（服务端查询路由上游超时 45s）
const DEFAULT_EXEC_TIMEOUT_SEC = 190; // 执行类请求超时（服务端执行路由超时 180s）
const TOKEN_FILE_NAME = 'api_token.txt';

// ---------------------------------------------------------------------------
// 错误类型：桥接层统一抛出的、面向用户的中文错误
// ---------------------------------------------------------------------------

class DldError extends Error {}

// ---------------------------------------------------------------------------
// token 解析
//
// 顺序：config.token → 环境变量 DLD_API_TOKEN → config.token_file（显式指定
// 时只用它）→ 平台默认数据目录自动探测。每次请求重新读取（token 文件可能在
// dld 首次启动时才生成）。全部失败时返回空串，由服务端回 401 及友好提示。
//
// 默认路径与 dld 自身（directories crate，ProjectDirs::from(
// "io.github", "gaoyuanqi", "dld") → data_local_dir）保持一致：
//   - Windows: %LOCALAPPDATA%\gaoyuanqi\dld\data\api_token.txt
//   - macOS:   ~/Library/Application Support/io.github.gaoyuanqi.dld/api_token.txt
//   - Linux:   $XDG_DATA_HOME/dld/api_token.txt（XDG_DATA_HOME 非绝对路径时
//              退回 ~/.local/share/dld/api_token.txt）
// ---------------------------------------------------------------------------

function defaultTokenFiles() {
  const files = [];
  if (process.platform === 'win32') {
    const localAppData = process.env.LOCALAPPDATA;
    if (localAppData) files.push(join(localAppData, 'gaoyuanqi', 'dld', 'data', TOKEN_FILE_NAME));
  } else if (process.platform === 'darwin') {
    files.push(join(homedir(), 'Library', 'Application Support', 'io.github.gaoyuanqi.dld', TOKEN_FILE_NAME));
  } else {
    const xdg = process.env.XDG_DATA_HOME;
    const base = xdg && isAbsolute(xdg) ? xdg : join(homedir(), '.local', 'share');
    files.push(join(base, 'dld', TOKEN_FILE_NAME));
  }
  return files;
}

function resolveToken(cfg) {
  if (cfg.token) return cfg.token;
  const fromEnv = process.env.DLD_API_TOKEN;
  if (fromEnv) return fromEnv;
  if (cfg.token_file) {
    try {
      return readFileSync(cfg.token_file, 'utf8').trim();
    } catch {
      return '';
    }
  }
  for (const file of defaultTokenFiles()) {
    try {
      return readFileSync(file, 'utf8').trim();
    } catch {
      // 该候选不存在/不可读，继续下一个
    }
  }
  return '';
}

// ---------------------------------------------------------------------------
// HTTP 调用
// ---------------------------------------------------------------------------

async function apiFetch(cfg, method, path, { body, execSignal, timeoutSec } = {}) {
  const url = cfg.api_base + path;
  const headers = {};
  const token = resolveToken(cfg);
  if (token) headers.Authorization = `Bearer ${token}`;
  if (body !== undefined) headers['Content-Type'] = 'application/json';

  const timeout = AbortSignal.timeout(timeoutSec * 1000);
  const signal = execSignal ? AbortSignal.any([execSignal, timeout]) : timeout;

  let response;
  let text;
  try {
    response = await fetch(url, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
      signal,
    });
    text = await response.text();
  } catch (e) {
    if (execSignal?.aborted) throw e; // agent 侧取消，原样抛出
    if (timeout.aborted) {
      throw new DldError(
        `请求超时（${timeoutSec}s）：dld 接口未在时限内响应，可能是任务执行较慢，可稍后重试或查询任务状态。`,
      );
    }
    throw new DldError(`无法连接 dld 接口（${url}）：请确认已运行「dld 接口」。`);
  }

  let envelope;
  try {
    envelope = JSON.parse(text);
  } catch {
    throw new DldError(`dld 接口返回了非 JSON 响应（HTTP ${response.status}）：${text.slice(0, 200)}`);
  }

  if (!response.ok || envelope?.ok === false) {
    const err = envelope?.error ?? {};
    throw mapApiError(response.status, err.code, err.message);
  }
  return envelope.data;
}

// 服务端错误码 → 面向用户的中文消息。
// exec_failed/register_failed/upstream_timeout/rate_limited/account_required/
// no_account 的服务端消息已是友好中文，直接透传；其余按码映射。
function mapApiError(status, code, message) {
  const msg = typeof message === 'string' ? message : '';
  switch (code) {
    case 'no_account':
    case 'exec_failed':
    case 'register_failed':
    case 'upstream_timeout':
    case 'rate_limited':
    case 'account_required':
      return new DldError(msg || `dld 接口返回错误（${code}）`);
    case 'busy':
      return new DldError('dld 正有其他任务在执行，请稍后再试。');
    case 'invalid_param':
      return new DldError(msg ? `参数错误：${msg}` : '参数错误');
    case 'not_found':
      return new DldError(msg ? `未找到：${msg}` : '未找到');
    case 'unauthorized':
      return new DldError(
        '鉴权失败（401）：token 不正确或已过期，请检查 DLD_API_TOKEN 环境变量或数据目录下的 api_token.txt。',
      );
    default:
      return new DldError(`dld 接口请求失败（HTTP ${status}${code ? `，${code}` : ''}）：${msg || '未知错误'}`);
  }
}

// ---------------------------------------------------------------------------
// JSON Schema（dsh 工具输出子集：type/oneOf/properties/required/
// additionalProperties/items/enum/const + 注解关键字；同一节点不得同时
// 出现 type 与 oneOf）
// ---------------------------------------------------------------------------

const NULLABLE_QQ = {
  oneOf: [
    { type: 'string' },
    { type: 'null', description: '未指定账号（全部已登记账号）' },
  ],
};

const REPORT_SCHEMA = {
  type: 'object',
  properties: {
    total: { type: 'integer' },
    succeeded: { type: 'integer' },
    failed: { type: 'integer' },
    elapsed_seconds: { type: 'number' },
    summary: { type: 'string' },
    failures: {
      type: 'array',
      items: { type: 'array', items: { type: 'string' } },
    },
  },
  required: ['total', 'succeeded', 'failed', 'elapsed_seconds', 'summary', 'failures'],
};

const LIST_TASKS_OUTPUT = {
  type: 'object',
  properties: {
    count: { type: 'integer' },
    list: {
      type: 'array',
      items: {
        type: 'object',
        properties: { id: { type: 'string' }, name: { type: 'string' } },
        required: ['id', 'name'],
      },
    },
  },
  required: ['count', 'list'],
};

const LIST_ACCOUNTS_OUTPUT = {
  type: 'object',
  properties: {
    count: { type: 'integer' },
    list: {
      type: 'array',
      items: {
        type: 'object',
        properties: { qq: { type: 'string' } },
        required: ['qq'],
      },
    },
  },
  required: ['count', 'list'],
};

// 同步分支（mode=sync，含 report）与 job 分支（status=queued，含 job_id）。
// 顶层只有 oneOf、没有 type（dsh 校验器禁止同一节点 type 与 oneOf 并存）。
const RUN_TASK_OUTPUT = {
  oneOf: [
    {
      type: 'object',
      properties: {
        mode: { type: 'string', const: 'sync' },
        task: { type: 'string' },
        qq: NULLABLE_QQ,
        report: REPORT_SCHEMA,
      },
      required: ['mode', 'task', 'report'],
    },
    {
      type: 'object',
      properties: {
        job_id: { type: 'string' },
        status: { type: 'string', const: 'queued' },
        task: { type: 'string' },
        qq: NULLABLE_QQ,
      },
      required: ['job_id', 'status', 'task'],
    },
  ],
};

const JOB_OUTPUT = {
  type: 'object',
  properties: {
    job_id: { type: 'string' },
    task: { type: 'string' },
    qq: NULLABLE_QQ,
    status: { type: 'string', enum: ['queued', 'running', 'done', 'failed'] },
    elapsed_seconds: { type: 'number' },
    report: {
      oneOf: [REPORT_SCHEMA, { type: 'null', description: '任务尚未结束或失败' }],
    },
    error: {
      oneOf: [{ type: 'string', description: '失败原因' }, { type: 'null' }],
    },
  },
  required: ['job_id', 'task', 'status', 'elapsed_seconds'],
};

const NO_PARAMS = { type: 'object', additionalProperties: false, properties: {} };

const RUN_TASK_PARAMS = {
  type: 'object',
  additionalProperties: false,
  properties: {
    task: {
      type: 'string',
      description: '任务名（中文）或拼音 id，如「乐斗」「竞技场」「代玩」。不确定时先用 dld_list_tasks 查询。',
    },
    qq: { type: 'string', description: '目标 QQ 号；缺省 = 全部已登记账号' },
    wait: {
      type: 'boolean',
      description: 'true（默认）= 同步等待并返回结果；false = 提交后台 job 立即返回 job_id。代玩任务总是走 job。',
    },
  },
  required: ['task'],
};

const JOB_PARAMS = {
  type: 'object',
  additionalProperties: false,
  properties: {
    job_id: { type: 'string', description: 'dld_run_task 返回的 job_id' },
  },
  required: ['job_id'],
};

// 工具输出渲染：把接口返回值原样序列化为文本交给模型转述。
const render = (_args, value) => [{ type: 'text', text: JSON.stringify(value) ?? 'null' }];

// ---------------------------------------------------------------------------
// 配置归一化
// ---------------------------------------------------------------------------

function normalizeBase(value) {
  const base = typeof value === 'string' && value.trim() !== '' ? value.trim() : DEFAULT_API_BASE;
  return base.replace(/\/+$/, '');
}

function normalizeSeconds(value, fallback) {
  if (value === undefined || value === null || value === '') return fallback;
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) return fallback;
  return n;
}

// ---------------------------------------------------------------------------
// 系统提示词片段
// ---------------------------------------------------------------------------

const COMMANDS_PROMPT = `## dld 游戏助手

你可以通过 dld 工具操作「大乐斗」游戏（本机 dld 接口）。

### 命令映射
- 「#乐斗」或具体任务请求（如「跑一下竞技场」「做个武林」）→ dld_run_task（task=任务名）
- 「#代玩」或「把所有任务都跑一遍」→ dld_run_task（task=代玩），返回 job_id 后用 dld_job 轮询
- 「#任务」或「有哪些任务」→ dld_list_tasks
- 「#账号」→ dld_accounts
- 「#帮助」→ 直接介绍能力，无需调用工具：可执行的游戏任务、查看任务列表、查询账号、代玩全部任务

### 执行规则
1. 不确定任务名时先调用 dld_list_tasks，不要凭空猜。
2. dld_run_task 同步返回 report 时，用简体中文简明转述 report.summary 的要点。
3. 拿到 job_id 后，用 dld_job 每隔 2-5 秒轮询，直到 status 为 done 或 failed；期间不要重复提交任务。
4. 收到「dld 正有其他任务在执行」时，告诉用户稍后再试，不要连续重试刷屏。
5. 任务失败时，向用户转述失败原因（report.failures 或 job 的 error）。
6. 回复一律使用简体中文，简明扼要。
7. 绝不在回复中展示 cookie、token、密钥等敏感信息。`;

// ---------------------------------------------------------------------------
// 插件入口
// ---------------------------------------------------------------------------

export function apply(ctx, config) {
  const cfg = {
    api_base: normalizeBase(config?.api_base),
    token: typeof config?.token === 'string' ? config.token.trim() : '',
    token_file: typeof config?.token_file === 'string' ? config.token_file.trim() : '',
    timeout_sec: normalizeSeconds(config?.timeout_sec, DEFAULT_TIMEOUT_SEC),
    exec_timeout_sec: normalizeSeconds(config?.exec_timeout_sec, DEFAULT_EXEC_TIMEOUT_SEC),
  };

  ctx.tools.register({
    name: 'dld_list_tasks',
    description:
      '列出 dld 支持的全部任务（约 150 个，含拼音 id 与中文名）。执行任务前若不确定任务名，先调用本工具。',
    parameters: NO_PARAMS,
    output: { schema: LIST_TASKS_OUTPUT, render },
    execute: (_args, exec) =>
      apiFetch(cfg, 'GET', '/api/v1/tasks', { execSignal: exec?.signal, timeoutSec: cfg.timeout_sec }),
    isConcurrencySafe: () => true,
    timeoutMs: 60_000,
  });

  ctx.tools.register({
    name: 'dld_run_task',
    description:
      '执行一个 dld 游戏任务。task 用中文任务名（如「乐斗」「竞技场」）或拼音 id；qq 缺省表示全部已登记账号。默认同步等待并返回结果 report；wait=false 或任务为「代玩」时返回 job_id，需用 dld_job 轮询。',
    parameters: RUN_TASK_PARAMS,
    output: { schema: RUN_TASK_OUTPUT, render },
    // 手写工具没有框架级参数校验，这里对入参做防御性检查。
    execute: async (args, exec) => {
      const task = typeof args?.task === 'string' ? args.task.trim() : '';
      if (!task) {
        throw new DldError('缺少任务名：请提供 task（中文任务名或拼音 id，可先用 dld_list_tasks 查询）。');
      }
      const body = { task };
      const qq = args?.qq;
      if ((typeof qq === 'string' || typeof qq === 'number') && String(qq).trim() !== '') {
        body.qq = String(qq).trim();
      }
      if (args?.wait !== undefined && args?.wait !== null) {
        body.wait = args.wait === true || args.wait === 'true' || args.wait === 1;
      }
      return apiFetch(cfg, 'POST', '/api/v1/tasks/run', {
        body,
        execSignal: exec?.signal,
        timeoutSec: cfg.exec_timeout_sec,
      });
    },
    timeoutMs: 200_000,
  });

  ctx.tools.register({
    name: 'dld_job',
    description:
      '查询后台 job 的状态与结果。dld_run_task 返回 job_id 后，每隔几秒调用一次直到 status 为 done 或 failed；done 时 report.summary 是执行摘要，failed 时 error 是原因。',
    parameters: JOB_PARAMS,
    output: { schema: JOB_OUTPUT, render },
    execute: async (args, exec) => {
      const id = typeof args?.job_id === 'string' ? args.job_id.trim() : '';
      if (!id) {
        throw new DldError('缺少 job_id：请提供 dld_run_task 返回的 job_id。');
      }
      return apiFetch(cfg, 'GET', `/api/v1/jobs/${encodeURIComponent(id)}`, {
        execSignal: exec?.signal,
        timeoutSec: cfg.timeout_sec,
      });
    },
    isConcurrencySafe: () => true,
    timeoutMs: 60_000,
  });

  ctx.tools.register({
    name: 'dld_accounts',
    description: '列出已登记的 dld 账号（QQ 号）。',
    parameters: NO_PARAMS,
    output: { schema: LIST_ACCOUNTS_OUTPUT, render },
    execute: (_args, exec) =>
      apiFetch(cfg, 'GET', '/api/v1/accounts', { execSignal: exec?.signal, timeoutSec: cfg.timeout_sec }),
    isConcurrencySafe: () => true,
    timeoutMs: 60_000,
  });

  ctx.systemPrompt.section({
    name: 'dld-bridge:commands',
    order: 2550,
    text: COMMANDS_PROMPT,
    interpolate: false,
  });
}
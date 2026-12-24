# dld 本地 API 服务（QQ 机器人代玩）

> **注意：本服务已由原生 API 取代，保留仅作参考。**
> `dld 接口` 子命令（[native/dld-core/src/api/](../../native/dld-core/src/api/)）现已原生提供查询 + 全部任务执行（含代玩 job）+ 账号/配置管理，QQ 接入请改用 dsh 桥接插件 `services/dld-bridge/`（见 [docs/API.md](../../docs/API.md)）。
> 本 Python 服务的价值仅剩：OneBot 11 事件解析与无 dsh 环境下的纯 Python 参考实现。

用纯 Python 标准库（3.7+）把 [dld](../../native/dld-core) CLI 包装成本地 HTTP API，
并内置 OneBot 11 群消息接入：QQ 群里发 `#代玩`、`#竞技场` 等命令即可驱动 dld 执行任务，
结果自动回帖到群。任何能发 HTTP 请求的程序（包括 QQ 机器人框架侧脚本）也可以通过
`dldapi/client.py` 提供的 SDK 调用本服务。

```
QQ群消息 ──> 机器人框架(NapCat/go-cqhttp) ──POST /onebot/event──> 本服务
                                                                    │
                                                              解析 #命令
                                                                    │
                                                          dld CLI (subprocess)
                                                                    │
QQ群回帖 <── send_group_msg <── OneBot HTTP <──────────────── 任务执行完成

其他程序 ──> dldapi/client.py SDK ──HTTP──> GET/POST /api/*（任务、账号、清单）
```

## 目录结构

```
services/qqbot/
├── run.py                  # 服务入口
├── config.example.json     # 配置模板（复制为 config.json 后修改）
├── config.json             # 本地实际配置（已 gitignore，含 token）
├── dldapi/
│   ├── config.py           # 配置加载
│   ├── dld.py              # dld CLI 包装（串行锁、账号、任务清单解析）
│   ├── onebot.py           # OneBot 11 出站客户端 + 事件解析
│   ├── commands.py         # 群命令解析（#帮助/#任务/#账号/#<任务名>）
│   ├── server.py           # HTTP 服务（/api/* 与 /onebot/event）
│   └── client.py           # API 客户端 SDK（供机器人/脚本调用）
└── tools/
    ├── api_demo.py         # HTTP API 连通性演示脚本
    ├── onebot_mock.py      # 模拟 OneBot 框架（本地测试用，接收回帖）
    └── onebot_sim.py       # 模拟 OneBot 群消息事件（本地测试用，发命令）
```

## 快速开始

1. 准备 dld 二进制（默认指向干净 worktree 构建产物，也可指向任何 dld v0.4.0+ 可执行文件）：

   ```
   build/dld-head/native/dld-core/target/release/dld.exe
   ```

2. 复制并修改配置：

   ```
   copy config.example.json config.json
   ```

   关键项：
   - `token`：API 访问令牌，**生产必配**；为空表示不鉴权（仅限本机调试）。
   - `dld_binary`：dld 可执行文件路径（相对路径按仓库根解析）。
   - `task_whitelist`：任务白名单；空数组表示放行 dld 全部任务。
   - `onebot.enabled`：是否启用 QQ 群接入。

3. 启动：

   ```
   python run.py            # 或 python run.py --config 路径
   python run.py --check    # 只体检不启动（检查 dld 就绪、任务数量）
   ```

4. 验证（另开终端）：

   ```
   python tools/api_demo.py
   ```

## HTTP API

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/health` | 健康检查（无需鉴权） |
| GET | `/api/tasks` | 任务清单（运行时解析 `dld --help`）+ 白名单 |
| GET | `/api/accounts` | 已登记账号（**只返回 QQ 号，永不返回 cookie**） |
| POST | `/api/accounts/register` | `{"raw_cookie": "openId=...; accessToken=...; newuin=..."}` |
| POST | `/api/accounts/unregister` | `{"qq": "123456"}` |
| POST | `/api/task` | `{"name": "代玩", "qq": "可选", "wait": true/false}` |
| GET | `/api/task/<id>` | 查询异步任务记录 |
| POST | `/onebot/event` | OneBot 11 事件入口（框架推入） |

鉴权：配置 `token` 后，`/api/*` 与 `/onebot/event` 需要请求头 `X-Token: <token>`
（或 `Authorization: Bearer <token>`，或 URL 参数 `?token=<token>`——部分机器人框架
的反向 HTTP 不支持自定义头，可用查询参数方式）。

`POST /api/task` 两种模式：
- `wait: true`（默认）：阻塞至任务完成，直接返回 `{status, ok, output, ...}`；
- `wait: false`：立即返回 `{id, status: "running"}`，之后用 `GET /api/task/<id>` 轮询。

Python SDK 示例：

```python
from dldapi.client import DldApiClient

api = DldApiClient("http://127.0.0.1:8765", token="你的token")
api.health()
api.run_task("竞技场", qq="1364826576")            # 同步
rec = api.run_task("代玩", wait=False)             # 异步
final = api.wait_task(rec["id"])                   # 轮询到结束
```

## QQ 群命令（OneBot 11）

| 命令 | 作用 |
|---|---|
| `#帮助` | 命令说明 |
| `#任务` | 可用任务清单（有白名单时只列白名单内命令） |
| `#账号` | 已登记账号 |
| `#代玩 [qq]` | 执行全部任务 |
| `#<任务名> [qq]` | 执行指定任务，如 `#竞技场`、`#乐斗 1364826576` |

注意：`登记`/`注销` 属于账号管理命令，**不支持在群内执行**（避免 cookie 出现在群聊里），
请走 HTTP API 的 `/api/accounts/register`、`/api/accounts/unregister`。

机器人框架侧需要做的配置（以 NapCat / go-cqhttp 为例）：

1. 开启 **正向 HTTP**（本服务调它发消息）：监听 `127.0.0.1:3000`（与 `onebot.http_base` 一致），
   配置对应的 accessToken 到 `onebot.token`。
2. 开启 **反向 HTTP POST**，地址填 `http://127.0.0.1:8765/onebot/event`
   （即本服务的 `listen:port` + `/onebot/event`）。
3. `onebot.enabled` 设为 `true`；用 `allowed_groups` 限制只响应自己的群。

### Lagrange.OneBot 接入要点

配置模板：`lagrange.appsettings.example.json` → 复制到 Lagrange exe 同目录改名 `appsettings.json`。
`Implementations` 配两项即可对上本服务：

- `Type: "Http"`：正向 HTTP，监听 `127.0.0.1:3000`，`AccessToken` 填与 `onebot.token` 相同的随机令牌
  （本服务出站用 `Authorization: Bearer`，Lagrange 校验 Bearer）；
- `Type: "HttpPost"`：反向推送，`Suffix` 填 `/onebot/event?token=<服务token>`
  （Lagrange 的 Secret 只做 HMAC 签名、本服务不校验，故 token 走 URL 参数）。

首次启动（`Account.Uin: 0`）在控制台出二维码，用机器人账号手机 QQ 扫码登录。

注意事项：

- Lagrange.OneBot 独立仓库已删除（404），源码并入 Lagrange.Core 仓库历史，
  Windows 二进制只在 Lagrange.Core 的 **nightly** release 发布（最后更新 2025-08-02，net9.0 单文件）；
- 该单文件 exe 在 Windows 11 21H2（build 22000）及以下会触发 CLR 断言崩溃
  （`!AreShadowStacksEnabled() || UseSpecialUserModeApc()`，threads.cpp），
  **.NET 8/9/10 均如此，属系统问题，需 Windows 更新到 22H2+** 才能运行。

## 本地测试（不接真 QQ 机器人）

不装 NapCat、不登录真实 QQ 账号，用 tools 下两个脚本即可在本地验证
「群命令 → 回帖」全链路：

```
# 终端 1：启动服务
python run.py

# 终端 2：启动模拟 OneBot 框架（顶替 NapCat 接收回帖）
#         默认监听 127.0.0.1:9999，与 config.json 的 onebot.http_base 一致
python tools/onebot_mock.py

# 终端 3：发模拟群消息（服务地址、token、群白名单自动从 config.json 读取）
python tools/onebot_sim.py "#帮助"
python tools/onebot_sim.py "#任务"
python tools/onebot_sim.py --text "<任意命令文本>"
```

回帖内容会打印在 `onebot_mock.py` 的终端里。注意测试群号必须在
`onebot.allowed_groups` 中（sim 默认取白名单第一个），否则服务端会静默忽略。
接上真实框架（NapCat 等）后 `onebot_sim.py` 仍可用来注入测试事件，
便于区分问题出在框架侧还是服务侧。

安全建议：
- 本服务默认只监听 `127.0.0.1`，不要暴露到公网；
- `allowed_groups` 务必填写，防止陌生群触发任务；
- `task_whitelist` 按需收敛（例如去掉会消耗材料的每日任务）；
- cookie 只进不出：API 与日志均不输出 cookie 原文。

## 实现说明

- dld 调用全程经全局锁串行化（dld 会写共享的 `cookies.json`/`config/`，并发会写坏）；
- 同一 QQ 群同一时刻只跑一个任务，后来的命令回复「请等待完成」；
- 任务清单运行时从 `dld --help` 解析（缓存 2 分钟），dld 升级无需改本服务；
- 群回帖默认截断到 1200 字符（`onebot.reply_truncate`），防止刷屏。
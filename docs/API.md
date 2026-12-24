# 本地 API（查询 + 任务执行）

`dld` 命令行提供 `接口` 子命令：在本机启动一个 HTTP API，把 **查人、今日活跃度、材料库存、乐斗/活动记录、武林大会、战斗回放、任务日志** 等查询能力，以及 **全部游戏任务的执行（含代玩）、账号登记/注销、配置查看/同步** 等管理能力以 JSON 暴露出来，方便 QQ 群机器人、群喇叭、无人值守脚本等工具接入。

设计定位：

- **全功能**：126 个任务（乐斗、竞技场、副本、答题……）和代玩（一次跑完全部任务）都可以通过接口执行——任务清单接口共返回 127 项（126 个任务 + 合成的「代玩」）；账号登记、注销、配置同步也有对应端点。
- **仅本机**：默认只监听 `127.0.0.1:8765`，除健康检查与网页文档外所有接口都需要访问令牌。
- **只面向桌面/命令行**：API 模块不会编译进 Android 的 `libdld.so`（`#[cfg(not(target_os = "android"))]`），请在有任务引擎的电脑（或服务器）上运行 `dld`。
- **面向号主本人**：执行类接口会**真实操作游戏账号**（领奖、刷任务、代玩）。它供号主本人通过自己的机器人使用，触发权限、频率与发送由你的机器人负责。
- **不含自动群发**：API 只负责「执行并返回整理好的结果」，群消息的触发、权限、频率与发送由你自己的机器人负责。
- **Cookie 只进不出**：所有接口（含错误信息与日志）都不会回显 Cookie 内容。

接口使用方式与边界请同时阅读 [API_POLICY.md](API_POLICY.md)。

---

## 1. 快速开始

### 1.1 登记账号

API 只使用本机已经登记好的账号 Cookie，先确认命令行可用：

```text
dld 登记 "openId=xxx; accessToken=yyy; newuin=123456789"
dld 列表
```

账号 Cookie 存放位置见 `dld 标准目录`（Windows 默认 `%LOCALAPPDATA%\gaoyuanqi\dld\data\`，Linux 为 `~/.local/share/gaoyuanqi/dld/data/`）。**接口永远不会返回 Cookie 本身**。

### 1.2 启动服务

```text
dld 接口
```

| 选项 | 默认值 | 说明 |
| --- | --- | --- |
| `--listen <地址>` | `127.0.0.1:8765` | 监听地址。非回环地址（如 `0.0.0.0:8765`）会打印安全警告，请确认已设置强令牌并做好防火墙限制 |
| `--token <令牌>` | 见下方「令牌解析顺序」 | 访问令牌 |
| `--rate-limit <次数>` | `60` | 每分钟每令牌最多请求数（固定 60 秒窗口），`0` 表示不限流 |
| `--cache-ttl <秒>` | `15` | 成功响应缓存秒数，`0` 表示不缓存（缓存最多 256 条） |

令牌解析顺序（先命中先用）：

1. 命令行参数 `--token`
2. 环境变量 `DLD_API_TOKEN`
3. 数据目录下的 `api_token.txt`（位于 `dld 标准目录` 所列的数据目录）
4. 以上都没有时自动生成 32 位十六进制令牌并写入 `api_token.txt`（Unix 下权限收紧为 `0600`）

启动后会打印监听地址、令牌及其来源，例如：

```text
本地 API 已启动：http://127.0.0.1:8765
访问令牌：0123456789abcdef0123456789abcdef（来源：已自动生成并保存到 ...\api_token.txt）
查询：GET /api/v1/health、/tasks、/accounts、/profile、/activity、/materials、/records、/wulin、/replay、/logs、/config、/dirs、/jobs、/jobs/{id}
执行：POST /api/v1/tasks/run、/jobs、/accounts、/config/sync ｜ DELETE /api/v1/accounts/{qq}
网页文档：http://127.0.0.1:8765/  （浏览器打开，含接口说明与在线调试）
限流：60 次/分钟 ｜ 缓存：15 秒
按 Ctrl+C 停止
```

> 注意：启动日志会原样打印令牌，请勿把启动日志、`api_token.txt` 或包含令牌的截图提交到 Issue / 群聊。

### 1.3 第一个请求

```bash
# Linux / macOS / Git Bash
curl -s http://127.0.0.1:8765/api/v1/health

curl -s -H "Authorization: Bearer $DLD_API_TOKEN" \
  "http://127.0.0.1:8765/api/v1/activity"

# 同步执行一个任务（等待完成，最长 180 秒）
curl -s -X POST -H "Authorization: Bearer $DLD_API_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"task": "乐斗", "wait": true}' \
  http://127.0.0.1:8765/api/v1/tasks/run
```

> **Git Bash 注意**：Windows 上 Git Bash 自带的 MinGW curl 会把命令行参数里的中文按 GBK 编码后发出，请求体成为非法 JSON（返回 `400 invalid_param`）。任务名等含中文的参数请先写入 UTF-8 文件，再用 `--data-binary @body.json` 发送；或改用下面的 PowerShell + `curl.exe`（Unicode 参数正常）。

```powershell
# Windows PowerShell（请使用 curl.exe，避免内置别名干扰）
curl.exe -s http://127.0.0.1:8765/api/v1/health

curl.exe -s -H "Authorization: Bearer $env:DLD_API_TOKEN" `
  "http://127.0.0.1:8765/api/v1/activity"
```

### 1.4 网页文档与调试面板

浏览器打开 `http://127.0.0.1:8765/`（或 `/docs`）即是内置的单文件网页文档：包含全部接口的说明、错误码表，以及两个调试面板——「在线调试」（GET 查询）和「任务执行」（选任务、填 QQ、同步执行或提交 job、轮询进度、登记/注销账号、同步配置）。令牌只保存在页面内存里，刷新即清空。

---

## 2. 通用约定

### 2.1 鉴权

- 免鉴权路径只有三个：`/api/v1/health`（探活）、`/`、`/docs`、`/index.html`（网页文档，本身不含账号数据）。其余接口都需要令牌。
- 推荐请求头：`Authorization: Bearer <令牌>`；也支持 `X-API-Token: <令牌>`。
- **禁止把令牌放在 URL 查询参数里**：出现 `token` 或 `api_token` 查询参数会直接返回 `400`（「请勿在 URL 中传递令牌，请使用 Authorization: Bearer 请求头」），即使请求头里已经带了正确令牌。
- 缺失或错误令牌返回 `401`，并带 `WWW-Authenticate: Bearer`。

### 2.2 方法与请求限制

- 支持 `GET`、`POST`、`DELETE` 三种方法；其他方法（如 `PUT`）返回 `405` 并带 `Allow: GET, POST, DELETE`。
- 每个接口只接受自己声明的方法，例如 `GET /api/v1/tasks` 不接受 POST（`405`，`Allow` 视接口而定）。
- 单个请求（含请求头）最大 16 KB，超限返回 `413 request_too_large`；POST 请求体最大 64 KB。
- 查询类接口均为**同步**：响应头带 `Content-Type: application/json; charset=utf-8`、`Cache-Control: no-store`、`X-Content-Type-Options: nosniff`，响应后关闭连接（`Connection: close`）。
- 未知查询参数会返回 `400 invalid_param`（「未知参数：xxx」），便于发现拼写错误。
- 同一请求里出现重复的查询键会被视为 `400 bad_request`。

### 2.3 响应结构

成功（HTTP 200）：

```json
{
  "ok": true,
  "data": { "...": "各接口字段见下文" },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

失败（HTTP 4xx / 5xx）：

```json
{
  "ok": false,
  "error": { "code": "no_account", "message": "尚未登记任何账号，请先执行 dld 登记" },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

- `meta.cached`：本次是否命中服务端短时缓存（仅 `profile`、`activity`、`materials`、`records`、`wulin`、`replay` 六个查询接口会被缓存，键为路径 + 全部参数；其余接口一律不缓存，POST/DELETE 永不缓存）。
- `meta.time`：服务器本地时间，格式 `YYYY-MM-DD HH:MM:SS`。
- 大部分查询接口的 `data.text` 是已经排版好的 **群聊纯文本**，机器人可以直接发送；结构化字段则方便二次处理。
- 判断成败以 HTTP 状态码为准即可；`ok` 字段是为了让某些只看 body 的客户端也能区分。

### 2.4 账号解析

查询接口与执行接口的账号参数语义**不同**，注意区分：

**查询接口**（`activity`、`materials`、`records` 等）用查询参数 `account`：

- 传了 `account=<QQ>`：必须是 5–12 位数字；未登记返回 `409 no_account`；格式非法返回 `400 invalid_param`。
- 未传 `account`：恰好登记了 1 个账号时自动使用该账号；0 个返回 `409 no_account`；多于 1 个返回 `400 account_required`（提示用 `account` 指定）。
- `profile` 查询的是**任意玩家**的公开资料：`uin` 必填，`account` 只决定用哪个本地账号的登录态发起查询。
- `records`、`materials` 等「我的」数据始终以解析出的账号 QQ 为准。

**执行接口**（`tasks/run`、`jobs`）用请求体字段 `qq`，语义与命令行一致——**缺省 = 全部已登记账号**：

- 不传 `qq`（或为 `null`）：对全部已登记账号执行任务。
- 传 `qq`：必须是 5–12 位数字且已登记；格式非法返回 `400`；未登记返回 `409 no_account`（「未登记账号：xxx」）。

### 2.5 限流、超时与执行串行

- 限流按令牌计数，所有需要鉴权的请求共享同一个每分钟配额；`/api/v1/health` 不鉴权也不计数。
- 超限返回 `429 rate_limited`，并带 `Retry-After: <秒>`。
- **查询接口**：单次请求整体超时 45 秒（`504 upstream_timeout`）；同时访问游戏上游的并发数上限为 4，多出来的请求排队等待。
- **执行类接口**（`POST /tasks/run`、`POST /jobs`、`POST /accounts`、`DELETE /accounts/*`、`POST /config/sync`）：整体超时放宽到 180 秒，且不占上游并发配额，避免长任务把查询接口饿死。
- **执行串行**：dld 会写共享的 `cookies.json` 与配置文件，所有执行类操作共用一把全局锁、必须串行。同步执行 / 登记 / 注销 / 配置同步在锁被占用时立即返回 `409 busy`（「另一个任务正在执行，请稍后再试」）；**job 模式不受影响**——job 会排队等锁，依次执行。

### 2.6 任务执行：同步 vs job

| 模式 | 触发方式 | 行为 |
| --- | --- | --- |
| 同步 | `POST /tasks/run` 且 `task` 为具体任务、`wait` 为 `true`（默认） | 阻塞等待执行完成（最长 180 秒），直接返回报告 |
| job | `task` 为 `代玩`（或省略），或 `wait: false`；也可显式 `POST /jobs` | 立即返回 `job_id`，后台排队执行；用 `GET /jobs/{id}` 轮询进度 |

- 任务名可以用中文（如 `乐斗`）或拼音 id（如 `le_dou`），完整清单见 `GET /api/v1/tasks`。
- `代玩` 不是普通任务——它表示「一次跑完全部任务」，因此**永远走 job 模式**（即使 `wait: true` 也会返回 `job_id`）。
- job 存在内存里（最多保留最近 100 条），服务重启后丢失；job 暂不支持取消。
- 轮询建议间隔 2–5 秒；`status` 依次为 `queued → running → done / failed`。

---

## 3. 接口一览

### 3.1 查询类（GET）

| 接口 | 说明 | 主要参数 |
| --- | --- | --- |
| `GET /api/v1/health` | 健康检查（无需令牌） | — |
| `GET /api/v1/accounts` | 已登记账号 QQ 列表（不含 Cookie） | — |
| `GET /api/v1/profile` | 查询任意玩家资料 | `uin`（必填）、`account` |
| `GET /api/v1/activity` | 今日活跃度与计数 | `account` |
| `GET /api/v1/materials` | 背包材料库存 | `account`、`filter` |
| `GET /api/v1/records` | 乐斗记录 / 赛事 / 各活动动态 / 已保存录像 | `type`、`limit`、`offset`、`account` |
| `GET /api/v1/wulin` | 武林大会分组与八强赛况 | `op`（`groups`/`bracket`）、`level`、`id`、`account` |
| `GET /api/v1/replay` | 读取战斗回放数据 | `id`（必填）、`type`、`account` |
| `GET /api/v1/logs` | 读取本地任务日志 | `date`、`limit`、`account` |
| `GET /api/v1/tasks` | 全部任务清单（127 项，含代玩） | — |
| `GET /api/v1/jobs` | 最近 job 列表（最新在前） | — |
| `GET /api/v1/jobs/{id}` | job 详情（状态 + 报告） | — |
| `GET /api/v1/config` | 全局 + 各账号玩法配置（只读） | — |
| `GET /api/v1/dirs` | 标准目录路径 | — |

### 3.2 任务执行（POST）

| 接口 | 说明 |
| --- | --- |
| `POST /api/v1/tasks/run` | 执行单个任务：同步返回或提交 job（`wait` 控制） |
| `POST /api/v1/jobs` | 显式提交 job（`task` 缺省 = 代玩全部任务） |

### 3.3 账号与配置管理

| 接口 | 说明 |
| --- | --- |
| `POST /api/v1/accounts` | 登记账号（联网校验 Cookie；响应不含 Cookie） |
| `DELETE /api/v1/accounts/{qq}` | 注销账号（幂等） |
| `POST /api/v1/config/sync` | 同步全部账号配置（对应 CLI「同步配置」） |

### 3.4 网页

| 路径 | 说明 |
| --- | --- |
| `GET /`、`/docs`、`/index.html` | 内置网页文档 + 在线调试面板（无需令牌） |

---

## 4. 查询接口详解

### 4.1 `GET /api/v1/health`

无需令牌、不占限流配额，用于探活。

```json
{
  "ok": true,
  "data": { "status": "ok", "version": "0.4.0", "uptime_seconds": 42, "time": "2026-12-21 12:00:00" },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

### 4.2 `GET /api/v1/accounts`

列出本机已登记的 QQ 号（升序），**不包含 Cookie 或任何登录凭据**。同一路径还接受 `POST`（登记账号，见 6.1）与 `DELETE /api/v1/accounts/{qq}`（注销，见 6.2）。

```json
{
  "ok": true,
  "data": { "count": 1, "list": [{ "qq": "123456789" }] },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

### 4.3 `GET /api/v1/profile`

查询任意玩家的公开资料。

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `uin` | 是 | 要查询的 QQ 号（5–12 位数字） |
| `account` | 否 | 用哪个本地账号的登录态发起查询 |

`data` 字段：

| 字段 | 说明 |
| --- | --- |
| `uin` | 查询的 QQ 号 |
| `summary` | 整理后的关键字段：`uin`、`name`、`lilian`、`sex`、`sex_text`（男/女）、`sect`、`server`、`hp`、`strong`、`minjie`、`speed`、`energy`、`exp`、`maxexp`、`beginexp`、`title`（称号名）、`title_id`、`partner`、`partner_uin`、`marriage_title`、`shifu_name`、`shifu_uin`、`tudi_count`、`badge_count`。部分字段缺失时不会出现 |
| `profile` | 游戏原始响应（未精简） |
| `text` | 群聊文本 |

> 若玩家不存在，上游可能返回带 `result` 但无资料字段的响应，此时返回 `404 player_not_found`。

`text` 示例：

```text
【大乐斗资料】不搭（QQ 123456789）
称号：斗皇 ｜ 性别：女 ｜ 历练：77
生命：2406 ｜ 力量：173 ｜ 敏捷：161 ｜ 速度：280
经验：1797068/73102 ｜ 体力：6 ｜ 门派：1001
夫妻：馒头。 QQ 100000001（金婚）
徒弟：3 人
徽章：46 枚
```

### 4.4 `GET /api/v1/activity`

今日活跃度（查询的是当前登录账号）。

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `account` | 否 | 指定已登记账号 |

`data` 字段：

| 字段 | 说明 |
| --- | --- |
| `account` | 账号 QQ |
| `date` | 服务器当天日期 `YYYY-MM-DD` |
| `score` | 从上游 `liveness`（形如 `70/65`）解析出的前导数字（整数），无法解析时为 `null` |
| `score_text` | 前导数字字符串 |
| `liveness_raw` | 上游原始 `liveness` 文本 |
| `counters` | 上游返回的其他标量计数（如 `fights`、`fights_20`、`facLiveness` 等），已剔除 `result`、`msg`、`liveness` |
| `raw` | 上游原始响应 |
| `text` | 群聊文本 |

`text` 示例：

```text
【今日活跃度】QQ 123456789
活跃度：70（原始：70/65）
乐斗次数：10
```

### 4.5 `GET /api/v1/materials`

查询当前账号背包里的材料库存（上游 `view&kind=0&sub=2&type=4`）。

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `account` | 否 | 指定已登记账号 |
| `filter` | 否 | 按**材料名称**筛选：不区分大小写的子串匹配，最长 32 个字符，不能含控制字符。不匹配 `desc` 描述 |

`data` 字段：

| 字段 | 说明 |
| --- | --- |
| `account` | 账号 QQ |
| `filter` | 生效的筛选词或 `null` |
| `count` | 匹配到的背包条目数（同一材料可能在背包占多个格子） |
| `items` | 逐格明细数组：`name`、`num`、`id`、`desc`、`storage`（部分字段可能省略；`num` 为 0 或名称为空的格子已剔除） |
| `counts` | 按材料名称合并后的数量对象 `{ "名称": 数量 }` |
| `text` | 群聊文本（最多列出 15 种） |

`text` 示例：

```text
【材料库存】QQ 123456789（筛选：魂）
共 28 种：
- 魂珠 × 12
- 战魂符 × 3
...
```

> `filter` 只匹配名称是刻意设计：背包描述里经常包含其他材料名（例如「用于三魂铭文」），按描述匹配会把不相关材料一起带出来。

### 4.6 `GET /api/v1/records`

查询乐斗记录、赛事/夫妻记录、各活动动态或已保存录像，支持分页。

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `type` | `ledou` | 记录类型，见下表 |
| `limit` | `20` | 每页条数，范围 1–100 |
| `offset` | `0` | 起始偏移，范围 0–100000 |
| `account` | — | 指定已登记账号 |

`type` 取值与中文标题（也是 `text` 首行的标题）：

| `type` | 标题 | 上游来源 |
| --- | --- | --- |
| `ledou` | 乐斗记录 | 动态记录（乐斗） |
| `match` | 赛事记录 | 动态记录（赛事/夫妻等） |
| `wulin` | 武林大会动态 | `showwulinmsg` |
| `ascend` | 飞升动态 | `ascendheaven&op=showfeeds` |
| `dream` | 江湖长梦动态 | `jianghudream&op=view_feeds` |
| `abyss` | 深渊之潮动态 | `abyss_tide&op=showfeeds` |
| `saved` | 已保存录像 | `viewlist` |

`data` 字段：

| 字段 | 说明 |
| --- | --- |
| `account` | 账号 QQ |
| `type` | 请求的类型 |
| `total` | 上游本次返回的总条数 |
| `offset` / `limit` | 实际生效的分页参数（`offset` 超过总数时会被钳制到末尾） |
| `count` | 本页 `items` 条数 |
| `items` | 本页记录数组，见下 |
| `text` | 群聊文本（标题 + 总数 + 最多 10 条摘要，其余提示用 `offset` 分页） |

动态类记录（`ledou` / `match` / `wulin` / `ascend` / `dream` / `abyss`）的 `items[]`：

| 字段 | 说明 |
| --- | --- |
| `id` | 记录 ID（**不是**回放 ID） |
| `replay_id` | **传给 `/api/v1/replay?id=` 的回放 ID**；不可回放时为 `null` |
| `uin` | 对方 QQ |
| `name` | 对方昵称（已解码 HTML 实体，如 `&#46;` → `.`） |
| `faceid` | 头像 ID |
| `desc` | 描述（已解码 HTML 实体） |
| `time` | 时间文本（上游原样，如 `12-20 10:00`） |
| `url` | 上游给出的回放标识，形如 `<uin>_<ta>_<rep>` |
| `ta` | 上游记录类型码（`0`、`6` 等不可回放） |
| `winflag` | `1` 胜、`2` 负、`0` 无胜负 |
| `playable` | 是否可尝试回放（`url` 非空且 `ta` 不是 `0`/`6`） |
| `msg` | 附加消息（已解码，可为 `null`） |

> **重要**：动态类记录的回放 ID 是上游的 `url` 字段（`<uin>_<ta>_<rep>`），而 `id` 只是记录 ID，直接拿去请求回放会失败。本接口已把正确值放进 `replay_id`，机器人请始终使用 `replay_id`。

已保存录像（`saved`）的 `items[]`：

| 字段 | 说明 |
| --- | --- |
| `pos` | 录像槽位（上游原样） |
| `id` | 录像 ID，同时也是 `replay_id` |
| `replay_id` | 同 `id`（空时为 `null`） |
| `time` | 保存时间 |
| `src_uin` / `src_name` | 发起方 QQ 与昵称（实体已解码） |
| `dst_uin` / `dst_name` | 对手 QQ 与昵称（实体已解码） |
| `win` | 胜者 QQ（上游 `win` 字段） |
| `src_win` | `win == src_uin` 时为 `true` |
| `playable` | `id` 非空即可回放 |

`text` 示例：

```text
【乐斗记录】QQ 123456789
共 12 条（显示第 1–3 条）
- 12-20 10:00 Queenie. 胜 你赢了...
- 12-20 09:30 某某 负 ...
```

### 4.7 `GET /api/v1/wulin`

武林大会查询。

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `op` | `groups` | `groups`（分组/赛区状态）或 `bracket`（八强赛况） |
| `level` | `0` | 仅 `groups` 有效：`0` 当前等级、`1`、`5` |
| `id` | — | 仅 `bracket` 必填：赛场/分组 ID（1–32 位字母数字、下划线或连字符） |
| `account` | — | 指定已登记账号 |

#### `op=groups`

`data` 字段：`op`、`period`（期数）、`title`（等级/组别标题）、`score`、`joinground`（已报名赛区）、`apply`、`join`、`groups[]`、`text`。

`groups[]`：`index`、`label`（`赛区 1`…`赛区 5`，最后一项为 `总冠军`）、`id`、`now`、`max`、`champion`（实体已解码，空串表示未产生）。

`text` 示例：

```text
【武林大会】第 5710 期 ｜ 斗皇2级
已报名：已报80级以下华西赛区
赛区 1：0/2048（冠军：未产生）
...
总冠军：0/2048（冠军：未产生）
```

#### `op=bracket`

`data` 字段：

- `op`、`id`、`groundname`（可为空）
- `stages[]`：`stage`（1–4）、`round`（`8强`、`4强`、`半决赛`、`决赛`，超出 4 轮为 `后续轮次`）、`players[]`（`rep` 回放 ID、`name`、`uin`）
- `replays[]`：从各轮选手条目里收集到的可回放对局：`rep`、`name`、`uin`、`round`。把 `rep` 传给 `/api/v1/replay?id=`（配合 `type=toprep` 或 `auto`）即可读取八强回放
- `text`：群聊文本

### 4.8 `GET /api/v1/replay`

读取战斗回放的原始数据。回放本身**只读**：不提供保存、删除等操作。

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `id` | — | 必填，回放 ID。3–160 位，仅允许字母、数字、下划线和连字符 |
| `type` | `auto` | 回放来源，见下表 |
| `account` | — | 指定已登记账号 |

`type` 取值：

| `type` | 说明 |
| --- | --- |
| `auto` | 按回放 ID 的 `ta` 段优先选择来源，再按顺序尝试全部来源兜底（见下） |
| `viewother` | 普通回放（已保存录像、乐斗/动态记录等） |
| `wulinrep` | 武林大会回放 |
| `toprep` | 武林大会八强赛回放 |
| `ascend` | 飞升回放 |
| `dream` | 江湖长梦回放 |
| `abyss` | 深渊之潮回放 |
| `couple` | 夫妻/侠侣相关回放 |
| `knight` | 笑傲群侠回放 |
| `throne` | 问鼎天下回放 |

除 `viewother` 外，指定单一 `type` 失败后还会自动用 `viewother` 兜底一次。

`auto` 的来源顺序：回放 ID 通常形如 `<uin>_<ta>_<rep>`，先按 `ta` 段选主来源：

| `ta` | 优先顺序 |
| --- | --- |
| `4`、`5`（武林大会） | `wulinrep` → `viewother` → 其余 |
| `38`、`39`（飞升） | `ascend` → `viewother` → `wulinrep` → 其余 |
| `40`（深渊） | `abyss` → `viewother` → `wulinrep` → 其余 |
| `34`（江湖长梦） | `dream` → `viewother` → `wulinrep` → 其余 |
| 其他（如已保存录像的 `3`、乐斗记录的 `7`） | `viewother` → `wulinrep` → `toprep` → `ascend` → `dream` → `abyss` → `couple` → `knight` → `throne` |

`data` 字段：

| 字段 | 说明 |
| --- | --- |
| `id` | 请求的回放 ID |
| `source` | 实际命中的来源 |
| `repid` | 上游返回的回放编号（缺失时等于 `id`） |
| `battles` | 战斗场次（按 `string` 中 `\|\|` 分隔符计数 + 1） |
| `string` | 回放原始数据串（交给游戏 SWF 播放；**体积可能较大，群机器人通常不需要发送**） |
| `text` | 群聊摘要文本 |

`text` 示例：

```text
【战斗回放】123456789_3_7714891020404298805
来源：viewother
战斗场次：5
数据长度：7861
```

错误说明：

- 所有来源都失败时返回 `502 replay_unavailable`。错误信息会优先采用「非系统繁忙」的具体原因（例如上游的 `很抱歉，你所观看的录像已被回收!`）；如果全部是 `-2` / 「系统繁忙」之类的通用繁忙回复，则使用该繁忙提示；没有任何回复时为「回放不存在或已过期」。
- 注意：较老或未保存在录像列表中的历史记录可能已经无法回放，上游会提示录像已回收，这属于上游数据限制。
- Cookie 失效 / 维护状态会立即返回 `502 cookie_invalid` / `503 maintenance`，不会再试其他来源。

### 4.9 `GET /api/v1/logs`

读取本地任务日志（`<数据目录>/logs/<QQ>/<日期>.log`），不访问游戏上游。

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `date` | 服务器当天 | `YYYY-MM-DD`，必须是有效日期 |
| `limit` | `50` | 返回最近多少行，范围 1–500 |
| `account` | — | 指定已登记账号 |

`data` 字段：`account`、`date`、`total`（当天总行数，忽略空行）、`count`（返回行数）、`lines`（末尾 `count` 行，按时间顺序）、`text`（群聊文本）。文件不存在时返回空列表而不是报错。

`text` 示例：

```text
【任务日志】QQ 123456789 2026-12-21（共 120 条，显示最近 50 条）
10:00:00 | 开始乐斗：完成
...
```

---

## 5. 任务执行接口

### 5.1 `GET /api/v1/tasks`

返回全部可执行任务的清单：合成条目 `代玩`（id 为 `daiwan`，表示一次跑完全部任务）排在最前，其后是全部具体任务（id 为稳定拼音、name 为中文名，共 127 项）。

```json
{
  "ok": true,
  "data": {
    "count": 127,
    "list": [
      { "id": "daiwan", "name": "代玩" },
      { "id": "le_dou", "name": "乐斗" },
      { "id": "jing_ji_chang", "name": "竞技场" }
    ]
  },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

`task` 参数既接受 `name`（中文）也接受 `id`（拼音）；「代玩」/「daiwan」（不区分大小写）都表示全部任务。

### 5.2 `POST /api/v1/tasks/run`

执行单个任务。请求体：

| 字段 | 必填 | 默认 | 说明 |
| --- | --- | --- | --- |
| `task` | 否 | `代玩` | 任务中文名或拼音 id；`代玩`/`daiwan` = 全部任务 |
| `qq` | 否 | 全部账号 | 5–12 位数字，须已登记；缺省对全部已登记账号执行 |
| `wait` | 否 | `true` | `true` = 同步等待完成；`false` = 提交 job 立即返回 |

**同步模式**（具体任务 + `wait: true`）——阻塞等待执行完成（最长 180 秒），返回报告：

```json
{
  "ok": true,
  "data": {
    "mode": "sync",
    "task": "乐斗",
    "qq": null,
    "report": {
      "total": 2,
      "succeeded": 2,
      "failed": 0,
      "elapsed_seconds": 12.3,
      "summary": "【乐斗】共 2 个账号，成功 2，失败 0 ...",
      "failures": []
    }
  },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

**job 模式**（`代玩`，或任意任务 + `wait: false`）——立即返回，后台排队执行：

```json
{
  "ok": true,
  "data": { "job_id": "job_1734826578123_1", "status": "queued", "task": "代玩", "qq": null },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

curl 示例（同步执行乐斗，只对指定账号）：

```bash
curl -s -X POST -H "Authorization: Bearer $DLD_API_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"task": "乐斗", "qq": "123456789"}' \
  http://127.0.0.1:8765/api/v1/tasks/run
```

错误：

- `400 invalid_param`：`task` 为空 / 未知任务（提示查看 `GET /api/v1/tasks`）、`task` 或 `qq` 类型错误、`qq` 格式非法、`wait` 非布尔、请求体缺失或非法 JSON。
- `409 no_account`：指定的 `qq` 未登记。
- `409 busy`：同步模式下已有执行类操作在进行（job 模式不受影响，会排队）。
- `502 exec_failed`：任务执行本身失败（如所有账号 Cookie 失效），`message` 含原因。

### 5.3 `POST /api/v1/jobs`

显式提交 job，**总是**异步执行。请求体与 5.2 相同（`task` 缺省 = 代玩全部任务；`wait` 字段被忽略）。请求体可为空（视为 `{}`）。

返回结构与 5.2 的 job 模式相同：`{job_id, status: "queued", task, qq}`。

### 5.4 `GET /api/v1/jobs`

最近的 job 列表，**最新在前**，最多保留 100 条（内存存储，服务重启后丢失）。

```json
{
  "ok": true,
  "data": {
    "count": 2,
    "list": [
      { "job_id": "job_1734826578123_2", "task": "代玩", "qq": null, "status": "running", "elapsed_seconds": 3.1 },
      { "job_id": "job_1734826578123_1", "task": "乐斗", "qq": "123456789", "status": "done", "elapsed_seconds": 12.3 }
    ]
  },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

### 5.5 `GET /api/v1/jobs/{id}`

job 详情：摘要字段 + `report`（完成前为 `null`）+ `error`（失败时的原因，成功为 `null`）。

```json
{
  "ok": true,
  "data": {
    "job_id": "job_1734826578123_1",
    "task": "乐斗",
    "qq": "123456789",
    "status": "done",
    "elapsed_seconds": 12.3,
    "report": {
      "total": 1,
      "succeeded": 1,
      "failed": 0,
      "elapsed_seconds": 12.3,
      "summary": "【乐斗】共 1 个账号，成功 1，失败 0 ...",
      "failures": []
    },
    "error": null
  },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

- `status`：`queued`（排队等执行锁）→ `running`（执行中）→ `done` / `failed`（终态）。
- `report.summary` 为截断后的文本报告（最多 200 行 / 8000 字符），`failures` 为 `[[qq, 原因], ...]` 结构化失败列表。
- job 不存在返回 `404 not_found`（「未找到 job：xxx」）。
- 终态 job 的 `elapsed_seconds` 固定；`queued`/`running` 时为已耗时。

轮询示例（提交代玩 → 每 3 秒查一次直到终态）：

```bash
JOB=$(curl -s -X POST -H "Authorization: Bearer $DLD_API_TOKEN" \
  -H "Content-Type: application/json" -d '{}' \
  http://127.0.0.1:8765/api/v1/jobs | sed -E 's/.*"job_id":"([^"]+)".*/\1/')

while true; do
  R=$(curl -s -H "Authorization: Bearer $DLD_API_TOKEN" \
    "http://127.0.0.1:8765/api/v1/jobs/$JOB")
  S=$(echo "$R" | sed -E 's/.*"status":"([^"]+)".*/\1/')
  echo "status=$S"
  [ "$S" = "done" ] || [ "$S" = "failed" ] && break
  sleep 3
done
echo "$R"
```

### 5.6 报告字段说明

`report`（同步响应与 job 详情里结构一致）：

| 字段 | 说明 |
| --- | --- |
| `total` | 本次执行覆盖的账号数 |
| `succeeded` | 成功账号数 |
| `failed` | 失败账号数 |
| `elapsed_seconds` | 耗时（秒，1 位小数） |
| `summary` | 截断后的文本报告（最多 200 行 / 8000 字符），可直接发群 |
| `failures` | 失败明细 `[[qq, 原因], ...]`，全部成功时为空数组 |

---

## 6. 账号与配置管理接口

### 6.1 `POST /api/v1/accounts`

登记新账号。请求体：`{"cookie": "openId=xxx; accessToken=yyy; newuin=123456789"}`。

流程：先本地校验 Cookie 格式（缺 `openId`/`accessToken`/`newuin` 直接拒绝），再联网校验，最后写入 `cookies.json`（与任务执行互斥，busy 时返回 `409`）。

```json
{
  "ok": true,
  "data": { "registered": true, "qq": "123456789" },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

- 成功响应只含 QQ 号，**绝不回显 Cookie**；校验失败时的错误信息也不会包含你提交的 Cookie 内容。
- `400 invalid_param`：缺少请求体 / 缺少 `cookie` 字段 / 格式不正确。
- `502 register_failed`：联网校验失败（Cookie 无效、上游异常等），`message` 含原因。
- 与 CLI 的 `dld 登记` 等价；同一 Cookie 重复登记会覆盖。

### 6.2 `DELETE /api/v1/accounts/{qq}`

注销账号（幂等：账号不存在也返回成功，用 `removed` 区分）。

```json
{ "ok": true, "data": { "removed": true, "qq": "123456789" } }
```

- `qq` 非 5–12 位数字返回 `400 invalid_param`；路径里含 `/` 或为空返回 `404`。
- 写 `cookies.json`，与任务执行互斥（busy → `409`）。
- 与 CLI 的 `dld 删除 <qq>` 等价；只删 Cookie 与配置引用，不影响日志文件。

### 6.3 `GET /api/v1/config`

查看全局配置与每个账号的玩法配置（只读；对应 CLI 的「查看配置」）。配置全部是玩法字段（自动乐斗开关、副本次数、答题策略等），**不含任何 Cookie / 令牌类字段**。

```json
{
  "ok": true,
  "data": {
    "global": { "...": "全局配置字段" },
    "accounts": [
      { "qq": "123456789", "config": { "...": "该账号的玩法配置" } }
    ]
  },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

### 6.4 `POST /api/v1/config/sync`

同步全部账号配置（对应 CLI 的「同步配置」：把全局配置里定义的策略下发到各账号配置文件）。请求体可为空。

```json
{
  "ok": true,
  "data": { "changes": ["账号 123456789：自动乐斗 开→关", "..."], "count": 2 },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

- `changes` 为逐条变更描述，`count` 为其数量；无变更时 `changes` 为空数组。
- 写各账号配置文件，与任务执行互斥（busy → `409`）。
- 本期只读 + 同步：暂不提供单独修改某个配置项的端点。

### 6.5 `GET /api/v1/dirs`

返回标准目录路径（对应 CLI 的「标准目录」），方便排查「Cookie 存哪了」「日志在哪」。全部是显示用字符串：

```json
{
  "ok": true,
  "data": {
    "data_dir": "C:\\Users\\xxx\\AppData\\Local\\gaoyuanqi\\dld\\data",
    "config_dir": "...",
    "logs_dir": "...",
    "cookies_file": "...\\cookies.json",
    "global_config_file": "...",
    "api_token_file": "...\\api_token.txt"
  },
  "meta": { "cached": false, "time": "2026-12-21 12:00:00" }
}
```

> 路径本身不含敏感数据，但会暴露本机用户名等信息，建议不要把这些响应原样发到公开场合。

---

## 7. 错误码

| HTTP | `error.code` | 含义 / 处理建议 |
| --- | --- | --- |
| 400 | `invalid_param` | 参数缺失、格式错误、超出范围、未知参数、非法 JSON 请求体或把令牌放进了 URL。按 `message` 修正请求 |
| 400 | `account_required` | 查询接口在本机登记了多个账号且未传 `account`。提示用户带 QQ 号 |
| 400 | `bad_request` | HTTP 请求本身不合法（请求行/请求头/查询串格式错误或请求不完整） |
| 401 | `unauthorized` | 缺少或错误的访问令牌。检查 `Authorization: Bearer <令牌>` |
| 404 | `not_found` | 接口路径不存在，或 job / 账号不存在 |
| 404 | `player_not_found` | 查人时未找到该玩家 |
| 405 | `method_not_allowed` | 使用了该接口不支持的方法（响应头带 `Allow`） |
| 409 | `no_account` | 尚未登记账号，或指定的 `account` / `qq` 未登记。先执行 `dld 登记` 或 `POST /accounts` |
| 409 | `busy` | 另一个执行类操作（任务 / 登记 / 注销 / 配置同步）正在进行。等待后重试；job 模式不受影响（排队执行） |
| 413 | `request_too_large` | 请求超过 16 KB（或 POST 请求体超过 64 KB） |
| 429 | `rate_limited` | 超过每分钟限额，按响应头 `Retry-After` 秒数重试 |
| 500 | `internal_error` | 服务端内部错误（如读取账号/日志/配置文件失败、注销失败） |
| 502 | `upstream_error` | 游戏上游返回错误或请求失败，可按 `message` 提示用户稍后重试 |
| 502 | `cookie_invalid` | 账号 Cookie 失效，需要重新登记 |
| 502 | `replay_unavailable` | 回放不存在、已过期或已回收 |
| 502 | `exec_failed` | 任务执行失败（如全部账号 Cookie 失效），`message` 含原因 |
| 502 | `register_failed` | 账号登记失败（联网校验未通过等），`message` 含原因 |
| 503 | `maintenance` | 大乐斗维护中 |
| 504 | `upstream_timeout` | 查询类接口访问上游整体超时（45 秒）；执行类接口超时为 180 秒 |

所有错误响应都是第 2.3 节的统一结构，机器人可直接取 `error.message` 作为用户提示。

---

## 8. 机器人 / 喇叭接入示例

### 8.1 推荐架构

```text
QQ 群消息（如「#查人 123456789」「#活跃」「#乐斗」「#代玩」「#任务」「#账号」）
        │
        ▼
QQ 机器人框架（NoneBot / Koishi / dsh 桥接插件 / 自研 OneBot 实现……）
        │  HTTP（GET 查询 + POST 执行）+ Authorization: Bearer <令牌>
        ▼
dld 接口（仅监听 127.0.0.1:8765）
        │
        ├─ 查询 → 整理为 data（JSON）+ data.text（群聊文本）
        ├─ 单任务 → 同步执行，直接返回报告
        └─ 代玩 / 长任务 → job_id → 轮询 GET /jobs/{id} 直到 done/failed
        │
        ▼
机器人把结果（或自行排版的内容）发回群 / 喇叭
```

要点：

- 机器人进程与 `dld 接口` 部署在同一台机器上，走 `127.0.0.1`，不要暴露到公网。
- 查询类指令（查人 / 活跃 / 材料 / 记录 / 回放）可以直接映射到对应 GET 接口；执行类指令（乐斗 / 代玩 / 领奖）映射到 `POST /tasks/run`，注意 409 busy 时提示用户稍后再试。
- 代玩必须走 job：拿到 `job_id` 后每 2–5 秒轮询 `GET /jobs/{id}`，`done` 时把 `report.summary` 发群，`failed` 时发 `error`。
- 群聊回复优先使用 `text` / `report.summary`；需要做成图片、排行榜或合并转发时再用结构化字段。
- 「喇叭」只是机器人的一种发送方式：本 API 不内置任何定时群发或自动喊话逻辑，触发条件、目标群、频率上限由机器人自行控制。

### 8.2 Python 调用示例（仅标准库）

```python
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ.get("DLD_API_BASE", "http://127.0.0.1:8765")
TOKEN = os.environ["DLD_API_TOKEN"]


class DldApiError(Exception):
    def __init__(self, status: int, code: str, message: str):
        super().__init__(f"[{status}] {code}: {message}")
        self.status = status
        self.code = code
        self.message = message


def _request(method: str, path: str, *, params=None, body=None) -> dict:
    query = urllib.parse.urlencode({k: v for k, v in (params or {}).items() if v is not None})
    url = f"{BASE}{path}" + (f"?{query}" if query else "")
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Authorization": f"Bearer {TOKEN}"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=200) as resp:
            return json.load(resp)["data"]
    except urllib.error.HTTPError as e:
        payload = json.load(e)
        err = payload.get("error", {})
        raise DldApiError(e.code, err.get("code", "unknown"), err.get("message", "")) from None


def dld_get(path: str, **params) -> dict:
    return _request("GET", path, params=params)


def dld_post(path: str, body: dict | None = None) -> dict:
    return _request("POST", path, body=body if body is not None else {})


def run_task_sync(task: str, qq: str | None = None) -> dict:
    """单任务同步执行，直接拿到报告"""
    return dld_post("/api/v1/tasks/run", {"task": task, "qq": qq, "wait": True})


def run_daiwan(qq: str | None = None, poll_interval: float = 3.0) -> dict:
    """代玩：提交 job 并轮询到终态"""
    job = dld_post("/api/v1/tasks/run", {"task": "代玩", "qq": qq})
    while True:
        detail = dld_get(f"/api/v1/jobs/{job['job_id']}")
        if detail["status"] in ("done", "failed"):
            return detail
        time.sleep(poll_interval)


# 查询
print(dld_get("/api/v1/profile", uin="123456789")["text"])
print(dld_get("/api/v1/activity")["text"])
print(dld_get("/api/v1/materials", filter="魂")["text"])

# 单任务（同步，最长 180 秒）
report = run_task_sync("乐斗")
print(report["report"]["summary"])

# 代玩（job + 轮询）
detail = run_daiwan()
if detail["status"] == "done":
    print(detail["report"]["summary"])
else:
    print("代玩失败：", detail["error"])
```

### 8.3 NoneBot v11 片段

```python
from nonebot import on_command
from nonebot.adapters.onebot.v11 import MessageEvent, MessageSegment
from nonebot.params import CommandArg

from dld_client import DldApiError, dld_get, run_task_sync, run_daiwan

profile_cmd = on_command("查人", priority=5, block=True)
activity_cmd = on_command("活跃", priority=5, block=True)
ledou_cmd = on_command("乐斗", priority=5, block=True)
daiwan_cmd = on_command("代玩", priority=5, block=True)


@profile_cmd.handle()
async def _(event: MessageEvent, arg=CommandArg()):
    uin = arg.extract_plain_text().strip()
    if not (uin.isdigit() and 5 <= len(uin) <= 12):
        await profile_cmd.finish("用法：#查人 <5-12 位 QQ 号>")
    try:
        data = await run_in_threadpool(dld_get, "/api/v1/profile", uin=uin)
    except DldApiError as e:
        await profile_cmd.finish(f"查询失败：{e.message}")
    await profile_cmd.finish(MessageSegment.reply(event.message_id) + data["text"])


@activity_cmd.handle()
async def _():
    try:
        data = await run_in_threadpool(dld_get, "/api/v1/activity")
    except DldApiError as e:
        await activity_cmd.finish(f"查询失败：{e.message}")
    await activity_cmd.finish(data["text"])


@ledou_cmd.handle()
async def _():
    try:
        data = await run_in_threadpool(run_task_sync, "乐斗")
    except DldApiError as e:
        await ledou_cmd.finish(f"执行失败：{e.message}")
    await ledou_cmd.finish(data["report"]["summary"])


@daiwan_cmd.handle()
async def _(event: MessageEvent):
    try:
        detail = await run_in_threadpool(run_daiwan)
    except DldApiError as e:
        await daiwan_cmd.finish(f"执行失败：{e.message}")
    if detail["status"] == "done":
        await daiwan_cmd.finish(detail["report"]["summary"])
    await daiwan_cmd.finish(f"代玩失败：{detail['error']}")
```

> 片段中的 `run_in_threadpool` 来自 `nonebot.utils`，作用是避免阻塞事件循环；实际项目中请把令牌、默认账号和命令权限（例如只允许号主或群管理触发执行类指令）放到配置里。

### 8.4 接入建议

- **权限**：查人 / 回放可以开放给群成员；执行类指令（乐斗 / 代玩 / 登记 / 注销）会真实操作账号，建议只允许号主或管理员触发，或干脆不通过群消息暴露。
- **隐私**：`profile` 会返回对方的 QQ 号、夫妻/师徒关系等公开资料。是否在群里展示由你决定；不要把 `data.profile`（原始响应）整段发到群里。
- **频率**：遵守 `--rate-limit`（默认 60 次/分钟），机器人侧再对每个群/用户加一层冷却；执行类操作天然串行（409 busy），不必自己排队。
- **缓存**：默认 15 秒短时缓存足够挡住群里连续重复查询；`--cache-ttl 0` 可关闭。执行类接口不受缓存影响。
- **错误提示**：直接把 `error.message` 回给用户即可（例如「账号 Cookie 已失效，请重新执行 dld 登记」「另一个任务正在执行，请稍后再试」）。
- **用户名里的 HTML 实体**：本 API 已解码 `&#46;`、`&amp;` 等常见实体，`text` 与结构化字段都可以直接使用。
- **长消息**：`records` 的 `text` 最多列出 10 条摘要；如需完整列表请用 `items` 自行排版。`replay` 的 `string` 字段很长，不要在群消息里发送。`report.summary` 已截断到 200 行 / 8000 字符，一般可直接发送。

---

## 9. 安全与合规

- **本地优先**：默认绑定 `127.0.0.1`；如确需远程访问，请使用强令牌、防火墙白名单或反向代理（HTTPS），并自行承担暴露风险。
- **令牌**：`api_token.txt` 等同密码，而且现在还能**执行任务**——泄露后果比只读时代更严重。不要提交到 Git，不要把令牌写进群消息、截图或日志。泄露后删除文件并重启服务即可自动生成新令牌。
- **执行风险**：执行类接口会真实操作游戏账号（领奖、刷任务、代玩、注销）。非官方接口自动化可能触发账号风控；请只操作自己的账号，重要账号建议先在 job 模式观察报告再放开。
- **Cookie**：Cookie 只进不出——接口响应、错误信息、日志均不回显 Cookie 内容；但仍请把 `cookies.json`、`api_token.txt` 当作密码保管。
- **边界**：[API_POLICY.md](API_POLICY.md) 的原则仍然适用——本 API 面向号主本人或经授权的操作场景。用它做群机器人时，请自行确认符合游戏服务条款与群规，并只操作你有权操作的账号。
- **风险提示**：请把启动日志、`api_token.txt`、Cookie 或账号资料截图提交到 Issue 前三思——它们等同密码。
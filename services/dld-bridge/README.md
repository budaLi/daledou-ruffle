# dld-bridge — QQ 机器人桥接插件

dsh cordis 插件：把 dld 原生 HTTP API（`dld 接口`）桥接为机器人工具，让 QQ 群里
@机器人 就能执行「大乐斗」游戏任务。

```
QQ 群消息 → dsh + im-qqbot（机器人） → 本插件的工具 → HTTP + Bearer → dld 接口（127.0.0.1:8765）
```

插件零外部依赖（只用 Node 内置模块），免构建、免 `pnpm install`。

## 提供的工具

| 工具 | 参数 | 说明 |
|---|---|---|
| `dld_list_tasks` | 无 | 列出全部任务（约 150 个，含拼音 id 与中文名） |
| `dld_run_task` | `task`（必填）、`qq`（可选，缺省=全部账号）、`wait`（可选，默认 true） | 执行单个任务。同步等待返回 `report`；`wait=false` 或任务为「代玩」时返回 `job_id` |
| `dld_job` | `job_id`（必填） | 查询后台 job 状态与结果（`queued/running/done/failed`） |
| `dld_accounts` | 无 | 列出已登记账号 |

同时向系统提示词注入一段命令映射说明，教 agent 把 `#乐斗`/`#代玩`/`#任务`/`#账号`/`#帮助`
及自然语言请求（「跑一下竞技场」）映射到对应工具；拿到 `job_id` 后每 2-5 秒轮询
`dld_job` 直到 `done` 或 `failed` 再回帖。

## 前提

1. **dld 接口已在运行**。桥接插件不会自动拉起 dld，需要你先在仓库目录启动：

   ```
   dld 接口
   ```

   （或 `cargo run -- 接口`，可用 `--listen`/`--token`/`--rate-limit` 调参数。）
   首次启动会在数据目录生成 `api_token.txt`，并在启动日志里打印一次 token。

2. **dsh 用 Node 24 运行**（本机约定：`D:\software\node24`，Node 22 会静默失败）。

## token 从哪来

桥接按以下顺序解析 token，每次请求时重新读取（token 文件可能在 dld 首次启动时才生成）：

1. 插件配置 `config.token`；
2. 环境变量 `DLD_API_TOKEN`；
3. 插件配置 `config.token_file`（显式指定后**只**用它，不再探测默认路径）；
4. 平台默认数据目录自动探测：

   | 平台 | 路径 |
   |---|---|
   | Windows | `%LOCALAPPDATA%\gaoyuanqi\dld\data\api_token.txt` |
   | macOS | `~/Library/Application Support/io.github.gaoyuanqi.dld/api_token.txt` |
   | Linux | `$XDG_DATA_HOME/dld/api_token.txt`（非绝对路径时退回 `~/.local/share/dld/api_token.txt`） |

全部找不到时不带 Authorization 头发请求，服务端会回 401，桥接会提示检查
token 配置。

> ⚠️ token 等同密码：不要提交进仓库、不要写进聊天回复。dld 启动日志会打印
> token，注意别把带 token 的日志截图发出来。

## 安装

### 方式一：装进已有 profile（如已上线的 qqbot）

1. 把 `index.js` 和 `package.json` **两个文件一起**复制到 profile 下的
   `dld-bridge/` 子目录（`package.json` 里的 `"type": "module"` 是必须的——
   profile 根目录没有这个声明，缺了 index.js 会按 CommonJS 解析而报语法错误）：

   ```
   C:\Users\1\.dsh\profiles\qqbot\dld-bridge\index.js
   C:\Users\1\.dsh\profiles\qqbot\dld-bridge\package.json
   ```

2. 在该 profile 的 `cordis.patch.yml` **末尾追加**（不要改动已有条目）：

   ```yaml
   - insert:
       - id: dld-bridge
         name: './dld-bridge/index.js'
         config:
           api_base: http://127.0.0.1:8765
   ```

3. 重启 dsh（qqbot profile，用 node24）。

### 方式二：独立测试 profile

把本目录整体复制到一个新建 profile 根目录，`cordis.yml` 改名保留即可
（文件内注释已写好示例条目）。该 profile 不需要 im-qqbot。

## 配置项

| 配置 | 默认 | 说明 |
|---|---|---|
| `api_base` | `http://127.0.0.1:8765` | dld 接口地址 |
| `token` | 无 | 显式 token（优先级最高） |
| `token_file` | 无 | 显式 token 文件路径（设置后不再探测默认路径） |
| `timeout_sec` | `50` | 查询类请求超时（服务端查询路由 45s 超时） |
| `exec_timeout_sec` | `190` | 执行类请求超时（服务端执行路由 180s 超时） |

## QQ 群验证

机器人上线后，在群里 @机器人 依次发：

- `#帮助` — 应列出能力（不需要调工具）；
- `#任务` 或「有哪些任务」— 应返回任务列表摘要；
- `#账号` — 应返回已登记账号数；
- `#乐斗`（或「跑一下竞技场」）— 同步执行并回帖结果摘要；
- `#代玩` — 返回 job_id，轮询到 done 后回帖执行摘要。

## 排障

| 现象 | 原因与处理 |
|---|---|
| 「无法连接 dld 接口」 | `dld 接口` 没在跑。先启动它再试 |
| 「鉴权失败（401）」 | token 不对或没找到。检查数据目录的 `api_token.txt` 是否存在、`DLD_API_TOKEN` 是否正确；dld 重启后 token 不变 |
| 「dld 正有其他任务在执行」（409 busy） | dld 内部串行执行（要写共享 cookies/config），等上一个任务结束再试；agent 会照提示词告诉用户稍后再试 |
| 请求超时 | 任务可能比默认超时慢。可加大 `exec_timeout_sec`；同步任务超时不代表失败，任务可能仍在 dld 内执行 |
| 工具没注册上 | 检查 `cordis.patch.yml` 的 insert 条目缩进、`name` 路径是否正确、`package.json` 是否一并复制 |

## 安全说明

- 桥接只做「转发 + 转述」：不缓存、不落盘账号数据，回复里不出现 cookie/token；
- dld 接口默认只监听 `127.0.0.1`，不要暴露公网；
- 账号的 cookie 校验、登记逻辑全在 dld 侧，桥接不接触 cookie 内容。
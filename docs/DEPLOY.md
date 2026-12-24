# 服务器部署与运维手册

大乐斗助手的服务端系统（dld API + QQ 机器人 + 扫码登录）部署在自有服务器上的完整运维文档。

> 本文档只记录**路径与操作命令**，不包含任何密钥、token、cookie 的真实值。密钥文件位置见文末「安全注意」。

## 1. 服务器概览

| 项目 | 值 |
|---|---|
| 云厂商 | 阿里云 ECS |
| 系统 | Ubuntu 22.04（hostname `iZ2zecsltr5oc8g5xzlo6bZ`） |
| 公网 IP | `59.110.16.5` |
| 配置 | 2 核 / 1.7GB RAM（内存紧张，见「常见坑」） |
| SSH 登录 | `ssh -i ~/.ssh/dld_deploy root@59.110.16.5`（私钥在本地 `C:\Users\1\.ssh\dld_deploy`，**绝不进仓库、不进聊天**） |
| 服务运行用户 | `dld`（HOME=`/opt/dld`） |

**为什么部署在服务器**：游戏服（fight.pet.qq.com）对本机（Windows）IP 有限流历史，对服务器 IP 不限流——所有游戏请求统一走服务器发出，服务器本身不需要代理。

## 2. 架构与端口

```
QQ 用户 ──@机器人──> QQ 官方网关(WebSocket) ──> qq-bot (Node)
                                                  │
                                                  ▼
用户手机 ──扫码──> qq-login (Node + 无头 Chrome) ──> dld-api (Rust) ──> fight.pet.qq.com
                                                  ▲
浏览器 ──https://59.110.16.5/dld──> nginx ────────┤
浏览器 ──https://59.110.16.5/api/──> nginx ───────┘
```

三个服务全部由 systemd 托管、开机自启，**只监听 127.0.0.1**，公网入口只有 nginx 反代：

| 服务 | 进程 | 监听 | 说明 |
|---|---|---|---|
| `dld-api` | `/opt/dld/dld-core/target/release/dld 接口` | 127.0.0.1:8765 | 核心 API：任务执行、账号登记、查询接口、webui |
| `qq-login` | `/opt/dld/qq-login` 下 `node server.js` | 127.0.0.1:8790 | 二维码扫码登录（无头 Chrome 代登录，cookie 只进不出） |
| `qq-bot` | `/opt/dld/qq-direct` 下 `node bot.js` | 无监听（出向 WebSocket） | QQ 官方机器人，命令 → dld API |

### 目录结构（服务器侧）

```
/opt/dld/
├── dld-core/                  # Rust 源码树（注意：不是 git 仓库，更新靠 scp）
│   └── target/release/dld     # 构建产物
├── qq-login/                  # 扫码登录服务（Node + playwright）
│   ├── server.js
│   ├── .env                   # 密钥文件（gitignore，不进仓库）
│   └── data/bindings.json     # openid→QQ 绑定（gitignore）
├── qq-direct/                 # QQ 机器人（Node，直连官方网关）
│   ├── bot.js
│   └── .env                   # 密钥文件（gitignore，不进仓库）
└── .local/share/dld/          # dld 数据目录
    ├── cookies.json           # 游戏 cookie（敏感）
    └── api_token.txt          # API token（敏感）
```

## 3. 日常运维命令

以下命令在服务器上执行（先 `ssh -i ~/.ssh/dld_deploy root@59.110.16.5` 登录）。

### 查看状态

```bash
systemctl status dld-api qq-login qq-bot        # 三个服务总览
systemctl is-active dld-api qq-login qq-bot     # 快速判断（输出 active / inactive / failed）
```

### 启动 / 停止 / 重启

```bash
systemctl start dld-api          # 启动单个服务
systemctl stop dld-api           # 停止
systemctl restart dld-api        # 重启（改了代码或 .env 之后用这个）
systemctl restart dld-api qq-bot # 一次重启多个
```

### 看日志

```bash
journalctl -u dld-api -f          # 实时跟踪 dld-api 日志
journalctl -u qq-bot -n 50        # qq-bot 最近 50 行
journalctl -u qq-login -n 50      # qq-login 最近 50 行
journalctl -u dld-api --since today   # 今天的日志
```

> ⚠️ **dld-api 启动横幅会把 API token 打进 journal**。往聊天工具、issue、文档里贴日志前必须打码。

### 健康检查

```bash
# 1. 服务都活着
systemctl is-active dld-api qq-login qq-bot

# 2. API 本机健康（/health 无需令牌）
curl -s http://127.0.0.1:8765/api/v1/health

# 3. 外网入口（在任意机器上执行，应返回 200）
curl -sI https://59.110.16.5/dld/ | head -1

# 4. 机器人活着：在 QQ 群 @机器人 发「#帮助」，应有回复
```

### nginx

配置文件：`/etc/nginx/sites-enabled/abandon-bff`（部署前的原始备份在 `/root/abandon-bff.bak-20261223`）。

| 路径 | 转发到 | 说明 |
|---|---|---|
| `/api/` | `127.0.0.1:8765`（保留前缀） | API 公网入口 |
| `/dld` | `127.0.0.1:8765/`（去前缀） | webui / 在线文档 |
| `/qqlogin/` | `127.0.0.1:8790/`（去前缀） | 扫码登录页 |

同机还有一个历史 abandon 站点（`/opt/abandon`，BFF 端口 8787），与本项目共存、互不影响，**不要动它**。

改完 nginx 配置必须：

```bash
nginx -t && systemctl reload nginx    # 先测语法再热加载，别直接 restart
```

## 4. 代码更新流程

服务器上的 `/opt/dld/dld-core` 是源码树的普通拷贝（无 git），更新 = 把改动的文件 scp 过去重新构建。

### 4.1 更新 Rust 代码（dld-core）

在**本地仓库根目录**执行：

```bash
# 1. 传改动文件（以经脉任务为例；多个文件就写多条）
scp -i ~/.ssh/dld_deploy native/dld-core/src/dw/tasks/jing_mai.rs \
  root@59.110.16.5:/opt/dld/dld-core/src/dw/tasks/

# 2. 归一化换行（Windows 传过去是 CRLF，必须转 LF）+ 备份 + 构建 + 重启
ssh -i ~/.ssh/dld_deploy root@59.110.16.5 '
  cd /opt/dld/dld-core &&
  sed -i "s/\r$//" src/dw/tasks/jing_mai.rs &&
  cp target/release/dld target/release/dld.bak-$(date +%Y%m%d) 2>/dev/null;
  export PATH=/root/.cargo/bin:$PATH &&
  cargo build --release 2>&1 | tail -5 &&
  systemctl restart dld-api
'
```

构建耗时较长（数分钟）。**判断构建是否成功看输出里的 `Finished` 字样或产物时间戳**，不要用 `... | tail && echo $?` 判断——那个 `$?` 是 `tail` 的退出码，永远是 0，是假象。

### 4.2 更新 Node 代码（qq-bot / qq-login）

```bash
# 传文件
scp -i ~/.ssh/dld_deploy services/qq-direct/bot.js \
  root@59.110.16.5:/opt/dld/qq-direct/

# 归一化 + 语法检查 + 重启
ssh -i ~/.ssh/dld_deploy root@59.110.16.5 '
  cd /opt/dld/qq-direct &&
  sed -i "s/\r$//" bot.js &&
  node --check bot.js &&
  systemctl restart qq-bot
'
```

`node --check` 通过再重启，避免把语法错误推上线。

### 4.3 更新 .env / 配置

```bash
# 备份再改
ssh -i ~/.ssh/dld_deploy root@59.110.16.5 '
  cp /opt/dld/qq-direct/.env /opt/dld/qq-direct/.env.bak-$(date +%Y%m%d) &&
  nano /opt/dld/qq-direct/.env
'
# 改完重启对应服务
```

> qq-login 的 `.env` 里必须有 `DLD_API_TOKEN`，否则服务启动即退（journal 里能看到）。

## 5. 常见坑（都踩过）

1. **非交互 SSH 找不到 cargo**：`ssh root@host 'cargo ...'` 不加载 `.bashrc`，报 `cargo: command not found`。解决：远端命令里显式 `export PATH=/root/.cargo/bin:$PATH`。
2. **构建期间 SSH 连不上**：release 构建会把 1.7GB 内存吃光开始换页，此时新建 SSH 会 `banner exchange timeout`（Exit 255）。属预期现象，**等构建结束再连，期间不要反复新建连接、不要起第二份构建**。
3. **CRLF**：Windows 上 scp 过去的文本文件带 `\r`，Rust/Node 源码和 .env 都要先 `sed -i 's/\r$//' 文件` 归一化，否则编译报错或 .env 解析失败。
4. **cargo 镜像**：服务器 `/root/.cargo/config.toml` 配置的是 TUNA 镜像（rsproxy 的 sparse index 已 404，别换回去）。
5. **别在 Windows 上同时跑一份**：2026-12-23 起 Windows 本地的 dld API / qq-bot / qq-login / 隧道四个后台任务已全部停用。两边同时跑会抢执行锁、对游戏服重复发请求。本地要调试时先停服务器上的对应服务。
6. **构建产物被占用**：如果 `cargo build` 报无法写入 `target/release/dld`，先 `systemctl stop dld-api` 再构建。

## 6. 安全注意

- **密钥文件只列位置，值绝不外传**：
  - `/opt/dld/.local/share/dld/api_token.txt` — dld API token
  - `/opt/dld/.local/share/dld/cookies.json` — 游戏 cookie（结构 `{qq: {cookie: ...}}`）
  - `/opt/dld/qq-login/.env`、`/opt/dld/qq-direct/.env` — 各服务密钥
  - 本地 SSH 私钥 `C:\Users\1\.ssh\dld_deploy` — 曾经过聊天日志，**建议尽快轮换**；无论如何不进仓库。
- 三个服务全部只监听 127.0.0.1，公网只能经 nginx 进来；dld API 自身有 token 鉴权 + 限流 + 执行串行锁（见 `docs/API.md`）。
- **cookie 只进不出**：qq-login 拿到的登录三件套只在内存中存在一瞬，直接 POST 给 dld API 登记，不打印、不落盘、不回显；qq-login 的绑定文件 `data/bindings.json` 只存 openid→QQ 映射。
- 仓库里只有 `.env.example` / `*.example.json` 模板，真实 `.env`、`config.json`、`bindings.json`、`node_modules/` 均已被 `.gitignore` 排除，提交前用 `git status` 再核一遍。
- API 使用政策见 `docs/API_POLICY.md`，接口文档见 `docs/API.md`。

## 7. 相关文档

- `docs/API.md` — dld API 全部端点、鉴权、job 模式
- `docs/API_POLICY.md` — API 使用政策与安全底线
- `services/qq-direct/README.md` — QQ 机器人命令列表与配置
- `services/qq-login/README.md` — 扫码登录服务工作原理
- `services/dld-bridge/README.md` — dsh 桥接插件（可选接入方式）
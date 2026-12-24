# qq-login — Q宠大乐斗 QQ 扫码登录服务

让任意 QQ 用户通过扫码登录绑定自己的乐斗账号，之后 @机器人 即可正常操作；
未登录用户会被提示并收到专属登录链接。

## 工作原理

```
QQ 用户                本机                                腾讯
  │  #登录               │                                  │
  ├────────────────────▶ qq-direct 机器人                   │
  │                     ├──▶ 本服务 POST /api/session       │
  │  ◀── 登录链接 ───────┤◀── {loginUrl} ───────────────────┤
  │                                              （链接含不可猜测 token）
  ├─ 打开 /login?token=… ──▶ 本服务起无头 Chrome           │
  │   页面显示二维码  ◀──── 打开乐斗登录页(重定向到 QQ 扫码) │
  │                        │  截图二维码 → /qr 返回给用户    │
  ├─ 手机 QQ 扫码确认 ─────────────────────────────────────▶│
  │                        │◀── QQ 下发 openId/accessToken/newuin
  │                        ├──▶ dld API POST /api/v1/accounts（联网校验并登记）
  │                        ├──▶ 写 data/bindings.json（openid→QQ）
  │  ◀── 页面显示成功 ─────┤
  │  #乐斗 等命令          │
  ├────────────────────▶ 机器人读 bindings.json → 用绑定的 QQ 执行
```

- **cookie 只进不出**：三件套只在内存中存在一瞬，直接 POST 给 dld API 登记，
  本服务不打印、不落盘、不回显任何 cookie 值。
- **绑定文件** `data/bindings.json`（gitignore）：`{ "<openid>": { "qq": "<QQ号>", "boundAt": "…" } }`，
  机器人 `qq-direct` 直接读它做登录门禁。
- **会话隔离**：每个登录请求独立无头浏览器实例，token 随机 192 位、10 分钟过期，
  有每用户/全局限频与并发上限。

## 依赖与启动

需要本机已安装 Chrome 或 Edge（服务用 playwright-core 驱动系统浏览器，不下载内核）。

```bash
cd services/qq-login
npm install                      # 只装 playwright-core（很小）
copy .env.example .env           # 按需修改
npm start                        # = node --env-file-if-exists=.env server.js
```

前置条件：dld 原生 API 已在 `127.0.0.1:8765` 运行，且机器人/服务能读到 dld token
（环境变量 `DLD_API_TOKEN` 或 `%LOCALAPPDATA%\gaoyuanqi\dld\data\api_token.txt`）。

## 公网暴露（本地隧道）

服务只监听 `127.0.0.1:8787`，用隧道把公网流量转回来，例如 cloudflared 快速隧道
（无需注册，地址每次重启会变）：

```bash
cloudflared tunnel --url http://127.0.0.1:8787
# 输出中找 https://xxxx.trycloudflare.com
```

然后：

1. 把该地址填进本服务 `.env` 的 `QQLOGIN_PUBLIC_URL`，重启本服务；
2. 在机器人 `services/qq-direct/.env` 里设置同样的 `QQLOGIN_API_KEY`（如果设了的话）；
3. 重启机器人。

## 机器人侧配合（qq-direct）

- `#登录`：随时签发新登录链接（已绑定用户重新扫码即换绑账号）。
- 门禁命令 `#乐斗 #代玩 #账号 #状态`：未绑定用户收到登录链接；
  已绑定用户强制使用其绑定的 QQ（忽略命令里手打的 QQ 号）。
- 开放命令 `#帮助 #任务`：无需登录。

## 已知限制

- 群里发登录链接所有人可见：别人扫了你的链接会把**他的** QQ 绑到**你的** openid 上
  （重新 `#登录` 扫码可纠正）。私聊场景无此问题；后续可改为私聊发链接。
- cloudflared 快速隧道地址不固定，重启后需更新 `QQLOGIN_PUBLIC_URL`。
- 同一时刻最多 `QQLOGIN_MAX_SESSIONS` 个并发扫码会话。
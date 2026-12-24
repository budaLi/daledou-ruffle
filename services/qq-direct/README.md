# dld QQ 独立机器人

直接监听 QQ 消息并调用 dld 原生 API，不依赖 dsh 或 DeepSeek。

## 功能

- `#帮助` - 显示帮助
- `#乐斗 [qq]` - 执行乐斗任务（同步）
- `#代玩 [qq]` - 提交代玩任务（异步，返回 job_id）
- `#任务` - 查看所有可用任务
- `#账号` - 查看已登记账号
- `#状态 <job_id>` - 查看任务执行进度
- **任意任务名** - 直接发送任务中文名或拼音 id（如 `武林`、`fen_xiang`、`副本`）即可执行对应任务；
  任务列表来自 `GET /api/v1/tasks`（启动时拉取，10 分钟缓存，未命中且过期时自动刷新）；
  与乐斗/代玩一样需要先扫码登录绑定账号，执行同样受 dld API 的全局执行锁保护
  （已有任务在跑时回复「稍后再试」）

## 前置条件

1. **dld API 服务**正在运行（`dld 接口` 命令）
2. **QQ 开放平台机器人**已创建（AppID + AppSecret）
3. **Node.js 20+**

## 安装

```bash
cd services/qq-direct
npm install
```

## 配置

复制 `.env.example` 为 `.env` 并填写配置，或直接设置环境变量：

```bash
export QQBOT_APP_ID="你的AppID"
export QQBOT_APP_SECRET="你的AppSecret"
export DLD_API_TOKEN="你的API token"  # 可选，默认从数据目录读取
export DLD_API_BASE="http://127.0.0.1:8765"  # 可选
```

## 启动

```bash
npm start
```

## 测试

在 QQ 群或私聊中发送：

```
#帮助
#乐斗
#代玩
#任务
#账号
#武林      ← 任意任务名（中文或拼音 id）均可直接触发
```

## 与 dsh-qqbot 的区别

| 特性 | dsh-qqbot | qq-direct |
|------|-----------|-----------|
| 依赖 | dsh + DeepSeek | 仅 Node.js |
| 成本 | 需要 LLM API key | 零成本 |
| 功能 | 自然语言理解 | 仅固定命令 |
| 复杂度 | 高（完整 agent） | 低（直接解析） |

适合只需要固定命令、不需要自然语言交互的场景。
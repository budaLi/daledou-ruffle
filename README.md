# 大乐斗助手 · Android

[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
![Platform](https://img.shields.io/badge/platform-Android%20arm64-brightgreen.svg)
![Engine](https://img.shields.io/badge/engine-Godot%204.5%20%2B%20Rust-orange.svg)
![Tasks](https://img.shields.io/badge/tasks-124-blue.svg)

**124 个任务一键日常 · QQ 一键登录 · QQ 机器人代玩 · 原生 Rust 引擎 · 应用内实时战斗回放**

一个直接在 Android 手机上运行的非官方 Q宠大乐斗助手。Godot 4.5 界面 + 原生 arm64 Rust 任务引擎 + 内置 Ruffle 播放器：不挂电脑、不装 Flash、不手抄 Cookie——装上 APK、QQ 登录，日常交给它。

[宣传动画](https://budali.github.io/daledou-ruffle/) · [Releases](https://github.com/budaLi/daledou-ruffle/releases) · 本地 API（查询 + 任务执行）[docs/API.md](docs/API.md) · 服务器部署运维 [docs/DEPLOY.md](docs/DEPLOY.md) · 接口与任务流程参考 [gaoyuanqi/dld](https://github.com/gaoyuanqi/dld)

![宣传图](promo/poster-v2.png)

## 界面预览

| 主界面 | 任务中心 | 每日收益 | 玩家资料 |
| --- | --- | --- | --- |
| <img src="promo/screens/home.png" alt="主界面" width="200"> | <img src="promo/screens/task-center.png" alt="任务中心" width="200"> | <img src="promo/screens/daily-report.png" alt="每日收益" width="200"> | <img src="promo/screens/player-profile.png" alt="玩家资料" width="200"> |

| 游戏内功能面板 |
| --- |
| <img src="promo/screens/game-panel.png" alt="游戏内功能面板" width="900"> |

- **主界面**：登录状态、一键日常、材料汇总（17 类 · 149 项）、账号管理一屏直达。
- **任务中心**：124 项任务按名称 / ID 检索，默认任务、全选、清空、逐任务进度。
- **每日收益**：任务结果按天统计，材料每日净增一目了然。
- **玩家资料**：查询角色公开资料。
- **游戏内面板**：实时游戏视图加载网页主界面，只启动主战斗 SWF，新战斗记录即时播放；经脉页内置「自动传功」。

## 核心亮点

**124 个任务，一键日常**
「智能日常」按收益阶段调度全部玩法，依据首页开放状态和账号条件自动跳过，异常立即终止；也可在任务中心勾选后单独执行。

**纯堆材料模式**
元武阁、龙凰之境、世界树、时空遗迹、侠客岛五个活动只做物品兑换与盒子开启；全部任务不强化、不执行消耗材料的养成日常——只堆库存。由编译期开关 `MATERIALS_ONLY` 强制保证。唯一例外是**经脉传功**：它是活跃度任务「传功12次」的刚需，每日最多传功 12 次、做满即停，不受此开关停用。

**游戏内自动传功**
悬浮面板经脉页内置「自动传功」：用当前登录账号直连游戏服执行传功 → 拾取 → 合成丹田内力，每日 12 次做满即停、内力全 5 级提前收工；全程日志可视、可随时停止，不依赖服务器、零配置。

**QQ 一键登录，不用手抄 Cookie**
内置 WebView 完成 QQ 网页登录，自动提取 `openId` / `accessToken` / `newuin` 存入应用私有目录；支持多账号切换，也支持手动导入 Cookie 并校验格式。

**QQ 机器人代玩 + 扫码登录（服务器侧）**
配套服务在服务器上运行：QQ 群里发「#乐斗」「#代玩」或任意任务名（中文/拼音 ID）即可远程执行任务；发「登录」由服务端无头浏览器代开登录页、二维码截图发回 QQ，手机扫码即完成登录绑定，Cookie 只进不出。部署与运维见 [docs/DEPLOY.md](docs/DEPLOY.md)。

机器人直连 **QQ 官方网关**，不经过任何第三方框架——官方机器人，安全可靠。群聊实际效果：

| 一键代玩 | 扫码登录 |
| :-: | :-: |
| ![代玩演示](promo/qq-bot/chat-daiwan.png) | ![登录演示](promo/qq-bot/chat-login.png) |

| 查活跃度 | 命令帮助 |
| :-: | :-: |
| ![活跃度演示](promo/qq-bot/chat-activity.png) | ![帮助演示](promo/qq-bot/chat-help.png) |

**原生 Rust 任务引擎**
全部任务编译为 arm64 `.so`，Android 端经 JNI 桥接调用同一份实现，避免 GDScript 手工移植造成的玩法逻辑偏差。内置 WebPKI 根证书，后台 Java 线程也能安全发起 HTTPS 请求。

**材料汇总 + 每日报告**
系统商店可兑换材料按 17 个玩法分类整理共 149 项，读取背包实际数量；记录今日库存，次日起显示每日净增。

**实时战斗回放**
接口返回战斗数据与回放 ID，常驻主 SWF 经 Ruffle 直接播放整段战斗，不重开回放页；Ruffle JS/WASM 打包在 APK 内，播放不依赖 CDN。

**接口盘点与实时日志**
「文字版接口」盘点当前开放入口与未实现接口；日志 2000 条滚动上限，可清空、可复制。

## 近期更新（2026-12）

这一轮把「手机上的单机助手」扩展为 **App + 本地 API + QQ 机器人** 的完整日常方案，并修复了一批任务判定问题。

### 服务端生态（新增 `services/` 目录）

- **本地 API 全功能扩展**：`dld 接口` 从只读查询扩展为完整执行入口——任务清单（127 项 = 126 个任务 + 代玩）、单任务同步执行、代玩 job 提交与轮询、账号登记/注销、配置同步；内置网页文档与在线调试面板。详见 [docs/API.md](docs/API.md)。
- **QQ 机器人（qq-direct）**：直连 QQ 官方网关，不依赖第三方框架。支持 `#帮助` / `#乐斗` / `#代玩` / `#任务` / `#账号` / `#状态`，任意任务名（中文或拼音 ID）直接触发执行；任务列表启动拉取、10 分钟缓存；执行受全局锁保护；提交后不再回复冗长 job_id，「状态」不带参数即查最近一次任务。
- **扫码登录服务（qq-login）**：QQ 发「登录」→ 服务端无头浏览器代开乐斗登录页 → 二维码截图发回 → 手机扫码即完成登录绑定。Cookie 只在内存中短暂存在即登记进 dld API，不打印、不落盘、不回显。
- **服务器部署**：三个服务以 systemd 托管 + nginx 反向代理部署在自有服务器，开机自启、仅监听本机回环；游戏请求统一从服务器发出（服务器 IP 不被游戏服限流）。运维手册见 [docs/DEPLOY.md](docs/DEPLOY.md)。
- 另附 dsh 工具桥接插件 `dld-bridge` 与旧 OneBot 路线 `qqbot`（已被原生 API + qq-direct 取代，保留参考），详见各目录 README。

### App 端

- **游戏内自动传功**：悬浮面板经脉页新增「自动传功」按钮，用当前登录账号直连游戏服完成传功 → 拾取 → 合成全流程，每日 12 次做满即停，日志可视、可随时停止。
- **战斗回放修复**：乐斗记录观看改走 `viewfight`、武林大会录像统一走 `showwulinrep`、赛事/夫妻对战走 `couplefight`，修复部分记录无法播放的问题。

### 任务修复与优化

- **乐斗**：优先邀请等级差 ≤20 的好友乐斗——同时满足活跃度「乐斗20次」与日常任务「好友切磋」；服务端「系统繁忙」拒绝不再误计为乐斗次数，回复如实区分请求数与确认数。
- **抢地盘**：攻占目标不再只盯无限制区（领主 124+ 级、基本打不过），改为按领主等级从弱到强排序、依次尝试最弱的至多 3 个目标，被拒自动顺延。
- **问鼎天下**：1 级目标暂缺不再中断整个任务；3 级改攻占第一个无人占领的资源点（原来只看最后一个）。
- **结拜 / 侠侣 / 每日奖励**：补全各状态分支日志（「已报名等待开赛」「今日无可领取奖励」等），任务不再静默。
- **经脉传功恢复**：解除「纯堆材料」开关对经脉任务的停用（活跃度刚需例外），单次运行最多传功 12 次、做满即停。
- **任务报告**：执行结果汇总为结构化报告（成功/失败统计 + 逐任务明细 + 失败原因），替代原先只有计数的回复。

## 快速开始

1. 安装 Android arm64 APK（见 [Releases](https://github.com/budaLi/daledou-ruffle/releases)）。
2. 打开应用，主界面点击「QQ 一键登录」。
3. 网页中完成登录，Cookie 自动提取保存。
4. 点「一键日常」，或到任务中心勾选任务执行。
5. 「日报」查看任务结果与材料净增。

## 构建

环境要求：Godot 4.5.1 stable（含 Android Export Templates）、JDK 17、Android SDK Platform 35、NDK 29。

```bat
tools\build_android_debug.cmd
```

输出 `build\dale-dou-assistant.apk`。脚本优先使用用户目录下已下载完整的 Gradle 缓存，也可把缓存目录作为第一个参数传入。完整说明见 [docs/BUILD_ANDROID.md](docs/BUILD_ANDROID.md)。

原生库（改动 Rust 任务时才需要）：

```bat
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked
set ANDROID_NDK_HOME=<你的 NDK 路径>
cd native\dld-core
cargo ndk -t arm64-v8a -o ..\android-libs build --release --lib
```

命令行测试：

```text
Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tests/test_runner.gd
```

## 架构

```mermaid
flowchart LR
    A[Godot 4.5 界面<br/>GDScript] -->|JNI| B[DldNativeBridge.java]
    B --> C[native/dld-core<br/>Rust arm64]
    C --> D[QQ phone 接口<br/>cmd=*.php]
    A --> E[WebView QQ 登录<br/>Cookie 提取]
    A --> F[Ruffle 播放器<br/>独立 :ruffle 进程]
    C --> G[应用私有目录<br/>账号 / 配置 / 库存]
```

- GBK 响应解码、脏 JSON 容错、系统繁忙重试；`-5` Cookie 失效与 `-10086` 维护状态识别。
- 桌面端保留 GDScript 基础任务作为非 Android 环境的后备实现。
- 战斗回放页经 `viewother` 取战斗 JSON 交给主 SWF，应用监视最新战斗记录并即时送入常驻 SWF。

## 安全与限制

- Cookie 保存在应用私有数据目录，其他普通应用无法直接读取；但未接入 Android Keystore，不是硬件级加密保险库。
- Cookie 可能一两天失效，需要重新导入。
- 当前为前台手动触发；息屏或每日定时后台运行需要增加 Android 前台服务插件与通知权限。
- 各玩法可调项使用参考项目生成的默认配置，账号配置位于 `config/<QQ>.json`。
- 接口自动化和非官方代玩可能触发账号风控：请只使用自己的账号并自行承担风险，也不要把 Cookie、日志或账号截图提交到 Issue。
- 桌面端 `dld 接口` 提供本地 API（默认监听 `127.0.0.1`，需令牌）：查询类接口 + 全部任务执行（含代玩 job）+ 账号登记/注销 + 配置同步，供号主本人通过自己的机器人接入。执行类操作会真实操作账号，接入方式、边界与风险自负声明见 [docs/API.md](docs/API.md) 与 [docs/API_POLICY.md](docs/API_POLICY.md)。

## 致谢与许可

- 接口、Cookie 与任务流程参考 [gaoyuanqi/dld](https://github.com/gaoyuanqi/dld) 的整理；本项目使用 Godot + Rust 独立实现，原生任务库保留其 MIT 许可证。
- 本仓库代码以 MIT 许可发布，详见 [LICENSE](LICENSE)。
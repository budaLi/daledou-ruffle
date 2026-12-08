# 大乐斗 Ruffle 启动器

![项目宣传图](promo/poster-v2.png)

一个面向 Android 的非官方 Q宠大乐斗客户端启动器。它使用 WebView 完成 QQ 网页登录，提取本机登录态，然后进入 Godot 主界面并打开原生 Ruffle 播放器。

> 本仓库只包含登录、账号保存、游戏主界面和原生 Ruffle 渲染。它不包含批量任务、自动领奖、自动战斗、定时执行或无人值守流程。

[GitHub 仓库](https://github.com/budaLi/daledou-ruffle) · [Releases](https://github.com/budaLi/daledou-ruffle/releases) · [宣传动画](https://budali.github.io/daledou-ruffle/)

## 界面预览

主界面汇总登录状态、开始游戏与材料库存；游戏内保留右侧社交面板和底部功能面板，所有请求都由玩家主动触发。

| 主界面 | 材料汇总 | 账号与登录 |
| --- | --- | --- |
| <img src="promo/screens/home-top.png" alt="主界面" width="230"> | <img src="promo/screens/home-materials.png" alt="材料汇总" width="320"> | <img src="promo/screens/home-account.png" alt="账号与登录" width="320"> |

| 游戏主界面 | 功能面板 | 游戏内页面 |
| --- | --- | --- |
| <img src="promo/screens/game-main.png" alt="游戏主界面" width="360"> | <img src="promo/screens/game-panel.png" alt="功能面板" width="360"> | <img src="promo/screens/game-huangli.png" alt="乐斗黄历页面" width="360"> |

> 截图中的 QQ 号已脱敏，仅用于界面展示。

## 为什么单独维护这个仓库

自动化能力容易被滥用，也会提高账号风控和维护成本。因此项目采用两条隔离的产品线：

| 版本 | 包名 | 功能范围 | 仓库可见性 |
| --- | --- | --- | --- |
| 本地增强版 | `cn.daledou.assistant` | 保留现有自动化任务和本地调试能力 | 私有，不进入本仓库 |
| 开源 Ruffle 版 | `cn.daledou.ruffle` | QQ 登录、原生 Ruffle、游戏内交互界面 | 本仓库 |

两个包名不同，可以同时安装。开源版没有复制 Rust 任务库、任务桥接、任务目录或执行器，因此不会因为关闭了某个页面就重新暴露自动化接口。

## 当前功能

- 启动后直接进入主界面，头像与「QQ 一键登录」都可以发起登录。
- 登录成功后提取 `openId`、`accessToken`、`newuin` 并保存到应用私有目录。
- 支持多个本机账号切换，点击头像即可快速管理。
- 主界面「开始游戏」按钮启动独立的 Android 原生 Ruffle 渲染进程。
- 返回主界面后可重新登录或移除账号。
- 游戏内保留右侧社交面板和底部交互面板，所有请求均由玩家主动触发。
- 首页「材料汇总」按玩法分类整理兑换材料，可读取背包实际数量并按天统计净增。
- 不包含自动化任务引擎，也不提供批量完成任务入口。

## 使用方式

1. 安装 Android arm64 APK。
2. 打开应用，在主界面点击头像或「QQ 一键登录」。
3. 在网页中完成登录，Cookie 会自动提取并保存。
4. 点击「开始游戏」进入原生 Ruffle；已有账号时会直接启动。
5. 从游戏返回后，可点击头像切换账号或重新登录。

安装包和校验值请以 Releases 页面为准。请不要使用他人的 Cookie，也不要把 Cookie、日志或账号截图提交到 Issue。

## 本地构建

环境要求：

- Godot 4.5.1 stable。
- 已安装 Android Export Templates 和 Godot Android Build Template。
- JDK 17、Android SDK Platform 35、NDK 28.1。
- Windows 调试构建脚本默认使用 `D:\software\Godot_v4.5.1-stable_win64_console.exe`、`D:\software\AndroidSdk` 和 `D:\software\Java`。

```bat
tools\build_android_debug.cmd
```

输出：

```text
build\dale-dou-ruffle.apk
```

完整说明见 [docs/BUILD_ANDROID.md](docs/BUILD_ANDROID.md)。

## 架构

```mermaid
flowchart LR
    A[Godot 启动页] --> B[QQ 网页登录]
    B --> C[Cookie 本机保存]
    C --> A
    A --> D[原生 Ruffle Activity]
    D --> E[官方 SWF CDN]
    D --> F[玩家主动操作的游戏面板]
```

关键边界：

- Godot 只负责登录状态、账号列表和启动 Ruffle。
- `DldShellBridge.java` 只暴露登录与打开播放器两个能力。
- 原生 Ruffle 运行在独立 `:ruffle` 进程中。
- 游戏仓库不携带受版权保护的游戏 SWF；播放器通过官方地址加载。

详细设计见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 文档

- [架构说明](docs/ARCHITECTURE.md)
- [构建指南](docs/BUILD_ANDROID.md)
- [隐私说明](docs/PRIVACY.md)
- [接口与使用边界](docs/API_POLICY.md)
- [发布检查清单](docs/RELEASE_CHECKLIST.md)
- [GitHub 发布指南](docs/PUBLISHING_GUIDE.md)
- [宣传资料包](docs/PROMOTION_KIT.md)
- [版本路线图](ROADMAP.md)
- [安全策略](SECURITY.md)
- [贡献指南](CONTRIBUTING.md)
- [第三方组件](THIRD_PARTY_NOTICES.md)

## 宣传动画

直接打开 [promo/index.html](promo/index.html) 即可播放 32 秒 HTML 动画。页面不依赖网络资源，可部署到 GitHub Pages、对象存储或任意静态网站。

## 非官方声明

本项目与腾讯、QQ、Q宠大乐斗及 Ruffle 官方无隶属关系。游戏名称、角色和素材归其权利人所有。项目仅供个人学习、兼容性研究和自用设备测试，不承诺服务稳定性，也不鼓励商业代练、批量账号或违反游戏服务条款的使用。

## 许可证

本项目自有代码使用 MIT License。Ruffle、Godot、字体等第三方组件遵循各自许可证，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

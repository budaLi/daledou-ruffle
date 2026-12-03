# 架构说明

## 进程与模块

```mermaid
flowchart TB
    subgraph GodotActivity[主进程 cn.daledou.ruffle]
        UI[Godot 启动页]
        STORE[AccountStore]
        BRIDGE[DldShellBridge]
        LOGIN[QQ 登录 WebView]
        UI --> STORE
        UI --> BRIDGE
        BRIDGE --> LOGIN
        LOGIN --> STORE
    end

    subgraph RuffleActivity[独立进程 :ruffle]
        PLAYER[PlayerActivity]
        PANEL[游戏交互面板]
        NATIVE[libruffle_android.so]
        PLAYER --> NATIVE
        PLAYER --> PANEL
    end

    UI -->|openNativeRuffle| PLAYER
    NATIVE -->|官方 SWF| CDN[游戏 CDN]
    PANEL -->|玩家主动请求| GAMEAPI[游戏接口]
```

## 启动流程

1. `GodotApp` 在主进程中创建，并注册 `DldShellBridge`。
2. Godot 启动页读取 `user://accounts.json`。
3. 没有账号时自动调用 `openCookieLogin()`。
4. 登录 WebView 检测到完整 Cookie 后关闭并返回标准化的登录态。
5. Godot 保存账号，并调用 `openNativeRuffle(cookie, qq)`。
6. `DldShellBridge` 启动独立进程中的 `rs.ruffle.PlayerActivity`。
7. 原生播放器从官方 SWF 地址加载游戏内容。

## 公开版与本地增强版隔离

公开仓库不包含：

- `native/dld-core`。
- `libdld.so`。
- `DldNativeBridge.java`。
- 任务目录和任务执行器。
- 批量请求调度、自动重试任务和定时流程。
- 游戏 SWF 文件。

公开 APK 使用独立包名 `cn.daledou.ruffle`，因此可以和本地增强版同时安装，不会覆盖本地账号数据或任务配置。

## 游戏交互边界

游戏面板可以读取和提交玩家主动点击的功能，例如查看角色、打开商店、使用物品或发起一次玩家选择的战斗。这些交互属于游戏界面本身，不是批处理或无人值守任务。

贡献者不得把多个操作串联成自动循环，不得增加定时器驱动完成任务的入口，也不得加入批量账号控制。

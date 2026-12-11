# 大乐斗助手（Godot Android）

这是在 Android 手机上直接运行的 Q宠大乐斗接口自动化与画面查看原型。自动化由 Godot + 原生 Rust 执行；当前验证版使用 Android WebView + 本地 Ruffle，另有一条独立的原生 arm64 Ruffle 播放器路线。

项目参考了 [gaoyuanqi/dld](https://github.com/gaoyuanqi/dld) 对接口、Cookie 和任务流程的整理，但使用 Godot 4.5 + GDScript 独立实现。

## 已实现

- Cookie 导入、格式校验、本机账号管理
- 内置 Android WebView 的 QQ 登录入口，自动提取 Cookie
- `cmd=limit&op=login` 登录和防沉迷校验
- GBK 响应解码、脏 JSON 容错、系统繁忙重试
- `-5` Cookie 失效和 `-10086` 维护状态识别
- 参考项目的全部任务（共 124 个），由 Android arm64 原生 Rust 库执行
- 「智能日常」一键调度：按收益阶段执行全部玩法，按首页开放状态和账号条件自动跳过，异常立即终止
- 「文字版接口」盘点当前开放入口与未实现接口，结果写入实时日志
- 任务名称搜索、默认任务、全选、清空和逐任务进度
- 标签页布局，以及实时日志、清空、复制和 2000 条滚动上限
- “实时游戏”视图：使用现有登录态加载网页端主界面，只启动主战斗 SWF
- 自动任务产生新战斗记录后，主 SWF 直接接收该场战斗数据并播放，不重新打开回放页
- Ruffle JS/WASM 打包在 APK 内，避免播放时从 CDN 下载
- GDScript 基础任务作为非 Android 环境的后备实现
- 手机端任务勾选、顺序执行和结果日志
- 原生 arm64 Ruffle 播放器 PoC，运行在独立 `:ruffle` 进程
- 原生 `ExternalInterface` 桥接、Cookie 注入和 `FlashURLLoader` HTTP 回包

全部任务来自 `native/dld-core`，保留参考项目的 MIT 许可证。Android 端通过 `DldNativeBridge.java` 和 JNI 调用同一个任务实现，避免 GDScript 手工移植造成玩法逻辑偏差。

## Flash 与实时画面

Android WebView 不携带 Flash 插件，因此“实时游戏”视图会在原网页中注入本地 Ruffle，并替换原 `<object>`/`<embed>`。微端本质上也是 CEF/WebKit + PPAPI Flash，所以仅移植 WebKit 内核并不能解决播放问题。

原生播放器入口位于日志页的“原生Ruffle”按钮。它直接运行官方 Ruffle Android 渲染器，绕过 WebView 和 WASM，目标是显著降低 CPU 与内存占用。该路线目前仍处于设备验证阶段；主界面正常后，才会接入实时战斗监视和完整网页桥接。

游戏服务端不会按帧持续推送战斗。一次接口请求会先返回完整战斗数据和回放 ID，再由客户端本地播放整段动画；实时客户端和自动化接口拿到的都是同一份确定性战斗结果。应用监视最新战斗记录，把新战斗数据立刻送入常驻主 SWF，因此不会重新加载录像页。

## 战斗回放调研

战斗记录接口返回的是回放 ID，不是视频地址。回放页为：

```text
https://fight.pet.qq.com/replay.html?id=<回放ID>
```

该页面通过 `viewother` 获取战斗 JSON，再把数据交给 `PetFunFight-v10.27.swf`。SWF 使用 CWS 压缩、SWF 10，并通过 `ExternalInterface` 与原网页桥接。

## 本地运行

1. 安装 Godot 4.5.1。
2. 用 Godot 打开 `project.godot`。
3. 直接按 F6/F5 运行桌面预览。
4. 从 Via 浏览器访问大乐斗文字版并登录，使用“查看 Cookies”复制完整 Cookie。
5. 粘贴到应用内保存。

命令行测试：

```text
D:\software\Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tests/test_runner.gd
```

如果移动了 GBK 映射表，重新生成：

```text
python tools/generate_gbk_table.py
```

## 导出 APK

先在 Godot 中安装 4.5.1 的 Export Templates，并配置 Android SDK/JDK。Ruffle 资源已提交在 Android 资源目录；如需重新下载固定版本：

```text
python tools/download_ruffle_assets.py
```

构建：

```text
tools\build_android_debug.cmd
```

脚本优先使用用户目录下已完整下载的 Gradle 缓存，找不到时再使用工程内缓存；也可以把已有缓存目录作为第一个参数传入。

Android 构建至少需要 JDK 17。当前项目使用 Gradle 8.11.1、NDK 29 和 Android SDK Platform 35。

原生库构建：

```text
rustup target add aarch64-linux-android
cargo install cargo-ndk --locked
set ANDROID_NDK_HOME=D:\software\AndroidSdk\ndk\29.0.14206865
cargo ndk -t arm64-v8a -o ..\android-libs build --release --lib
```

原生库使用内置 WebPKI 根证书，不依赖 `rustls-platform-verifier`，因此可以在 Godot 的后台 Java 线程中安全发起 HTTPS 请求。

## 安全与限制

- Cookie 存在 Android 应用的私有数据目录，其他普通应用无法直接读取，但没有接入 Android Keystore，因此不是硬件级加密保险库。
- Cookie 可能一两天就失效，需要重新导入。
- 当前是前台手动触发。要实现息屏或每天定时后台运行，需要增加 Android 前台服务插件和通知权限。
- 各玩法的可调项当前使用参考项目生成的默认配置。账号配置位于应用私有目录 `config/<QQ>.json`。
- 接口自动化和非官方代玩可能触发账号风控，请只使用自己的账号并自行承担风险。


# Ruffle 原生桥接来源

公开 APK 中的原生库：

```text
android/build/libs/debug/arm64-v8a/libruffle_android.so
```

构建基线：

- Ruffle 核心：`ebaaae867d3a9ab536ddd4c8ae7ae2aefc7ec6e2`
- Ruffle Android：`491c36c8fff1930acecb2a32006f509ceb1fd1f6`

本目录保存了与上游不同的关键文件，供安全审计和重建参考：

- `Cargo.toml`：Android 构建依赖和 Ruffle 核心特性。
- `PlayerActivity.kt`：Cookie 参数传递。
- `custom/src/java.rs`：JNI 方法绑定与字体读取。
- `custom/src/lib.rs`：Activity 生命周期、游戏上下文和字体回退。
- `custom/src/navigator.rs`：URL/navigation 兼容。
- `custom/src/custom_event.rs`：游戏事件桥接。
- `custom/src/dld_bridge.rs`：`ExternalInterface` 与供游戏面板使用的最小桥接。

许可证全文：

- `RUFFLE_ANDROID_LICENSE.md`
- `RUFFLE_LICENSE.md`

这些文件不是完整上游工程。重建时，请克隆对应的 Ruffle 和 Ruffle Android 仓库，检出上述提交，再按文件路径覆盖并安装 Rust Android target、cargo-ndk、Android SDK 与 NDK。

Ruffle 的商标和游戏内容不属于本项目。预编译二进制来自开源代码构建，但仓库中的游戏 SWF 加载地址仍由第三方运营。

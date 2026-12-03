# Android 构建指南

## 环境

- Windows 10/11 64 位。
- Godot 4.5.1 stable。
- Godot Android Export Templates 4.5.1。
- Godot Android Build Template 4.5.1。
- JDK 17。
- Android SDK Platform 35。
- Android NDK 28.1.13356709。
- 目标设备为 arm64-v8a。

## 准备 Android 模板

1. 用 Godot 4.5.1 打开本目录的 `project.godot`。
2. 在编辑器中安装 Export Templates。
3. 在“项目”菜单安装 Android Build Template。
4. 确认项目中存在：

```text
android/.build_version
android/build/
android/build/libs/debug/godot-lib.template_debug.aar
```

`godot-lib.template_debug.aar` 由 Godot 模板安装流程生成，已加入 `.gitignore`，不要提交到仓库。

## 配置路径

调试脚本默认使用：

```text
Godot: D:\software\Godot_v4.5.1-stable_win64_console.exe
JDK:   D:\software\Java
SDK:   D:\software\AndroidSdk
```

如路径不同，请修改 `tools/build_android_debug.cmd`。

## 构建

```bat
tools\build_android_debug.cmd
```

输出：

```text
build\dale-dou-ruffle.apk
```

## 使用 D 盘构建

Android 构建会产生较大的中间文件。C 盘空间不足时，可以把整个公开目录复制到 D 盘后构建，再把 APK 复制回仓库的 `build/` 目录。

```bat
robocopy . D:\qdld-open-source-build /E /XD .godot build android\build\.gradle android\build\build android\build\assets
```

## 原生库

公开构建使用 `android/build/libs/debug/arm64-v8a/libruffle_android.so`。它来自 Ruffle Android 的定制 JNI 桥接层，构建来源和上游提交记录在 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。

## 检查

```bat
python tools\check_public_release.py --apk build\dale-dou-ruffle.apk
certutil -hashfile build\dale-dou-ruffle.apk SHA256
```

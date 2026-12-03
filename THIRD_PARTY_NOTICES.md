# 第三方组件与许可证

本仓库自有代码使用 MIT License。以下组件仍受各自许可证约束。

| 组件 | 用途 | 许可证 | 上游 |
| --- | --- | --- | --- |
| Godot Engine 4.5.1 | Android 应用外壳与启动页 | MIT | https://github.com/godotengine/godot |
| Ruffle | Flash 兼容渲染器 | MIT OR Apache-2.0 | https://github.com/ruffle-rs/ruffle |
| Ruffle Android | 原生 Android 播放器基础 | MIT OR Apache-2.0 | https://github.com/ruffle-rs/ruffle-android |
| Noto Sans CJK SC | 游戏面板中文字体 | SIL Open Font License 1.1 | https://github.com/notofonts/noto-cjk |
| Noto Serif CJK SC | 游戏面板标题字体 | SIL Open Font License 1.1 | https://github.com/notofonts/noto-cjk |

## Ruffle 构建来源

- Ruffle 核心提交：`ebaaae867d3a9ab536ddd4c8ae7ae2aefc7ec6e2`
- Ruffle Android 基线提交：`491c36c8fff1930acecb2a32006f509ceb1fd1f6`
- 定制内容：原生 Activity、JNI 桥接、Cookie 注入、游戏面板回调、中文字体兼容和输入处理。

预编译文件：

```text
android/build/libs/debug/arm64-v8a/libruffle_android.so
```

对应的定制源码摘要与上游说明位于 `third_party/ruffle/`。请同时保留各上游项目的许可证文件。

## 游戏内容

应用不包含 `PetFunFight` SWF、音频或回放数据。宣传目录中的 `promo/game-scene.png` 来自项目测试截图，仅用于说明实际界面效果；其中的游戏名称、角色和美术仍归腾讯及相关权利人所有，不属于本项目 MIT 许可证的授权范围。

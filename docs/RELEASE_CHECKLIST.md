# 发布检查清单

## 源码

- [ ] 当前分支只包含登录、Godot 主界面、游戏交互和原生 Ruffle。
- [ ] 不存在 `native/dld-core`、`libdld.so`、`DldNativeBridge.java` 或任务执行器。
- [ ] 不包含游戏 SWF、账号 Cookie、真实 QQ 号或调试日志。
- [ ] `README.md`、版本号和包名与实际构建一致。

## 构建

- [ ] 使用 Godot 4.5.1 stable。
- [ ] APK 只包含 arm64-v8a，或明确说明其他 ABI。
- [ ] 首次启动能自动打开 QQ 登录。
- [ ] 登录成功后能进入原生 Ruffle。
- [ ] 返回启动页后可以切换账号或重新登录。
- [ ] 游戏音频、右侧面板和底部面板可用。

## 安全检查

```bat
python tools\check_public_release.py --apk build\dale-dou-ruffle.apk
certutil -hashfile build\dale-dou-ruffle.apk SHA256
```

- [ ] 扫描结果为 `safe: true`。
- [ ] 在干净设备或新用户空间安装测试。
- [ ] Release 说明中公布 SHA256。
- [ ] Release 说明中明确“不含自动化任务”。

## 发布资料

- [ ] 更新 `CHANGELOG.md`。
- [ ] 更新第三方许可证和 Ruffle 上游提交号。
- [ ] 检查 `promo/index.html` 中的仓库地址、版本号和二维码占位信息。

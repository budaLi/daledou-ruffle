# GitHub 发布指南

`open_source/` 已经是独立的 Git 仓库。不要在本地增强版的工程根目录执行 `git add .` 或推送根目录，否则会把另一套功能和历史资料一起带走。

## 首次发布

```bat
cd open_source
git add .
git commit -m "Initial open-source Ruffle launcher"
git remote add origin https://github.com/<你的账号>/<仓库名>.git
git push -u origin main
```

提交前建议把 Git 邮箱设置为 GitHub noreply 地址，避免公开个人邮箱：

```bat
git config user.name "<你的 GitHub 用户名>"
git config user.email "<GitHub noreply 邮箱>"
```

## 发布 APK

APK 已被 `.gitignore` 排除，请通过 GitHub Releases 发布，而不是直接提交二进制：

1. 构建 `build/dale-dou-ruffle.apk`。
2. 执行 `python tools/check_public_release.py --apk build/dale-dou-ruffle.apk`。
3. 确认 `safe: true`。
4. 计算 SHA256。
5. 创建 `v0.1.0` Tag 和 Release。
6. 上传 APK，并在 Release 正文中写入 SHA256。

## GitHub Pages

把 `promo/` 发布为静态目录即可播放宣传动画。发布前修改 `promo/index.html` 中的：

```text
https://github.com/budaLi/daledou-ruffle
```

## 发布后检查

- 仓库首页显示宣传图。
- GitHub Topics 已填写。
- Release 明确标注“非官方”和“不含自动化任务”。
- README 中的下载链接和构建命令可用。
- Issue 模板提醒用户不要上传 Cookie。

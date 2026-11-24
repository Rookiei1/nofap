# NoFap

极简 iPhone 持续计时。打开只看两件事：当前坚持了多久，以及历次记录。

- **单页布局**：去掉底部导航、设置页、呼吸练习、提醒和装饰图形，一屏同时显示当前时长与历史记录。
- **秒级精确**：按真实开始时间重算天数与时分秒（每满 24 小时计 1 天，不受午夜和时区影响），锁屏、退出或重启后不漂移。
- **简洁操作**：确认「重新开始」后将本轮归档到下方记录，支持撤销；轻点开始时间或右上角菜单可修改起点、删除单条或清除全部记录。
- **纯本地存储**：所有记录仅保存在手机本机，兼容 1.0.0 已有数据，无账号、不上传。

## 开发

工程由 `project.yml` 经 XcodeGen 生成。最低系统 iOS 17，使用 Xcode 26 和 iOS 26 SDK 编译上传。

```bash
xcodegen generate
xcodebuild test -project NoFap.xcodeproj -scheme NoFap -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO
```

发布步骤见 `RELEASE.md`。

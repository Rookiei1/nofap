# NoFap

极简 iPhone 持续计时与反扑观察（桌面显示名称 `NF`）。打开只看当前坚持多久、反扑规律汇总与历次记录。

- **单页极简**：保持暗黑单页布局，无底部导航、无通知打扰、无多余装饰。
- **秒级精确**：按真实开始时间重算天数与时分秒（每满 24 小时计 1 天，不受午夜和时区影响），锁屏、退出或重启后不漂移。
- **冲动与反扑观察**：可「记一次冲动」（不动计时，记录扛住/没扛住、强度 1–5、触发标签与一句话）；「重新开始」时可顺手选触发因素与备注（可全跳过），轻点历史记录随时补记或修改，不改动起止时间与时长。
- **观察汇总与导出**：有记录后自动汇总平均每轮时长、抗冲动率、高发时段与高频触发因素；右上角菜单支持导出完整 JSON 数据。
- **纯本地且兼容旧数据**：仍使用 `version: 1` 存储格式（新字段全部可选），直接覆盖安装完整保留 1.0.0 / 1.1.0 已有计时与历史记录，不上传。

## 开发

工程由 `project.yml` 经 XcodeGen 生成。最低系统 iOS 17，使用 Xcode 26 和 iOS 26 SDK 编译上传。

```bash
xcodegen generate
xcodebuild test -project NoFap.xcodeproj -scheme NoFap -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO
```

发布步骤见 `RELEASE.md`。

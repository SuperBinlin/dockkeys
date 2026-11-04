# P1 构建与使用

```bash
cd /path/to/dockkeys
swift test --arch arm64
bash Scripts/run-p1.sh
```

应用路径：`.build/p1/DockKeys.app`。在 Xcode 中打开 Package.swift 可查看代码；应用 bundle 由构建脚本组装并使用 P1 沙盒 entitlement。

## 使用

- “按 Dock 顺序”：默认 Command，加数字 1 左侧键和 1～0；可组合 Command/Option/Control/Shift，至少保留一个。
- “自己指定”：添加应用，按组合键录入，再保存；取消不改变旧设置。也可编辑、停用、更换目标和移除。
- 全局开关：首次默认关闭，之后恢复你的保存状态；菜单栏可暂停/恢复。
- 冲突不会覆盖：例如想用 Command+1 绑定其他应用，请先在自动列表停用第 2 个位置，或换一个组合键。
- 未运行时启动，后台时显示，前台有可见窗口时再次按下隐藏；最小化时一次恢复。
- 关闭设置窗口继续后台运行；重新打开 app 或菜单栏“设置”可返回。Command+Q 退出，释放热键。

新安装不预置手动绑定。使用 P1 时避免旧 Snap、P0 或其他热键工具占用同一组合。

## 数据

设置保存在本应用容器的 Application Support/DockKeys/configuration.json。只保存绑定与设置，不采集使用历史；书签属于本机应用访问授权，不要公开分享配置原文。

配置损坏时原文件不会自动覆盖，全局快捷键暂停；通用页提供“备份配置并恢复默认”。系统登录启动状态由 SMAppService 管理，重置配置不擅自改变系统登录项。

## 当前支持说明

仅 Apple Silicon，开发下限 macOS 15.2，目前只在 macOS 27.2 实测。开发版为 ad-hoc 签名，未公证或提交商店。登录启动、应用移位的补验结果及其他系统等限制见 [验收记录](validation.md)。

内部测试包使用独立 Release 构建，入口和签名限制见 [测试版准备](../beta/preparation.md)。

## P1 补验入口

逐项操作见 [真实系统验收清单](acceptance-checklist.md)。临时目标可用 `bash Scripts/build-acceptance-fixture.sh` 构建；不修改日常 Dock 或配置，不使用真实业务应用做删除测试。

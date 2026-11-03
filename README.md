# DockKeys（暂定名）

Apple Silicon Mac 上的原生快捷应用启动与显隐切换工具。

默认使用 Command 加数字 1 左侧键及 1～0，按 Dock 应用顺序映射；也支持手动绑定。应用在前台时再次触发会隐藏，再按则显示。

首版完全免费，无使用期限、订阅或付费解锁。

## 当前状态

已实现 P0 最小原型，基础显隐与 Dock 重排经本机验证。P0 仍有待验证项，最低 macOS 与上架方案尚未定稿。

## 文档

- [产品总纲与阶段 PRD](docs/00-product-overview.md)
- [实施计划](docs/implementation-plan.md)
- [Mac 交互规格](docs/mac-interaction-spec.md)

GitHub：https://github.com/SuperBinlin/dockkeys

## P0 原型

- [构建与运行](docs/p0/runbook.md)
- [实际验证结果与边界](docs/p0/validation-report.md)

在 Xcode 中打开 Package.swift 查看源代码；可分发 app bundle 由 Scripts/build-p0.sh 生成。

## P1 日用开发版

已实现自动/手动绑定、配置持久化、冲突拒绝与回滚、暂停/恢复及原生菜单。仅 Apple Silicon，按 macOS 15.2 起开发，目前本机验证 macOS 27.2。

- [P1 范围与冲突规则](docs/p1/decisions.md)
- [构建和使用](docs/p1/runbook.md)
- [验收结果与未验证项](docs/p1/validation.md)

P0 保留为实验参考；当前产品入口为 P1。

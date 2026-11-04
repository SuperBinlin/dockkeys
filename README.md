# DockKeys（暂定名）

Apple Silicon Mac 上的原生快捷应用启动与显隐切换工具。

默认使用 Command 加数字 1 左侧键及 1～0，按 Dock 应用顺序映射；也支持手动绑定。应用在前台时再次触发会隐藏，再按则显示。

首版完全免费，无使用期限、订阅或付费解锁。

## 当前状态

P1 核心功能已完成本机重点验收，当前推进 P2 设置体验与首次引导。设置采用实时 Dock 映射、可操作键帽和原生手动绑定表格；最低支持系统与商店分发方案仍待进一步验证。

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

## P2 设置体验

- [界面设计与范围](docs/p2/settings-design.md)
- [设置界面验证记录](docs/p2/settings-validation.md)

继续使用 `bash Scripts/build-p1.sh` 构建。首次引导直接在设置主页面提示按下当前快捷键：打开应用后提示再按隐藏，完成后自动收起；可跳过，也可从通用设置及菜单重开。

- [首次引导与验证记录](docs/p2/onboarding-validation.md)
- [体验完善与验证记录](docs/p2/experience-polish.md)
- [中英文界面与验证记录](docs/p2/localization.md)

界面默认跟随系统，支持简体中文与英文；通用设置可手动切换，快捷键与本地配置保持原样。

## 内部测试版

当前候选 0.1.0（构建 2）。[测试版准备](docs/beta/preparation.md)包含 Release 打包入口和分发前提；[安装说明](docs/beta/install.zh-Hans.md)与[测试清单](docs/beta/test-matrix.md)随内部包提供。当前是未公证的 ad-hoc 构建，尚非面向普通用户的正式分发包。

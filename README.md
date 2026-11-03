# DockKeys

Apple Silicon Mac 上的原生应用快捷启动与显隐切换工具。

## P0 技术基线

本 PR 提供最小原型、分阶段 PRD 和本机验证记录。开发下限按已确认决策设为 macOS 15.2；真实运行验证系统为 macOS 27.2。

- [产品总纲](docs/00-product-overview.md)
- [实施计划](docs/implementation-plan.md)
- [P0 运行说明](docs/p0/runbook.md)
- [P0 验证结果](docs/p0/current-status.md)

构建：`bash Scripts/build-p0.sh sandbox-preferences`；测试：`swift test --arch arm64`。

P1 日用版将在后续堆叠 PR 提供。临时只读 Dock 偏好例外尚未获得商店审核结论。

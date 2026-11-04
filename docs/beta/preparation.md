# 测试版准备与交付边界

当前候选：0.1.0（构建 2），完全免费，Apple Silicon。保持 `local.dockkeys.p1` 身份及配置 schema v1，不在本次改名或迁移用户配置。现有图标继续使用，不扩大品牌重设计范围。

## 生成可追溯内部包

先提交源代码、保持工作区干净，然后：

```bash
bash Scripts/prepare-beta.sh
```

脚本执行回归测试，使用 Release/arm64 构建到 `.build/p1-release/DockKeys.app`，不覆盖日用 Debug app。`build-p1.sh` 不带参数仍是原有 Debug 构建；可单独指定 `release`。Release 应用写入来源提交与干净状态，打包器拒绝不同提交或带改动的旧产物。

输出位于 `.build/beta/`：

- ZIP：app、中英文安装说明、测试清单、manifest.json；不含用户配置或测试账户数据。
- `.zip.sha256`：归档校验值。

文件名含版本、构建号、internal、架构和提交短 SHA；已有同名产物拒绝覆盖。打包验证 arm64、图标、双语资源、严格签名，以及解压后的签名和可执行文件校验。当前脚本只接受 ad-hoc 产物，不自动上传或公证，也不把本机可启动当作 Gatekeeper 放行证据。

测试日志在 `.build/beta-checks/tests.txt`，不随包分享。源码与构建产物分别保存；有新变更需要重新提交、构建、测试、打包。

## 发给普通测试者前仍需完成

1. 在开发者账户准备 Developer ID Application 证书与私钥，不在聊天或仓库存放凭据。
2. 确定长期 bundle ID、签名团队及容器迁移策略；本轮保留旧身份，正式身份下的配置/书签和登录启动恢复未验证。
3. 按 Apple 文档完成内层到外层签名、Hardened Runtime、公证及 ticket staple，重新封装并核验。这些步骤未由内部打包脚本模拟或跳过。
4. 在另一台无开发数据的 Mac，使用真实下载渠道检查 Gatekeeper、首次启用、更新、登录启动与卸载。
5. 运行 [测试矩阵](test-matrix.md)，保存每台机器的实际结果；不以模板中的条目冒充验收。

参考：[Apple 公证流程](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)、[封装 Mac 软件](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)。

## 独立的商店不确定项

读取 Dock 使用只读偏好临时例外；本机沙盒成功不代表商店接受。本轮不上传商店、申请例外、购买会员、公开发版或向测试者发送文件。商店可行性应在正式分发决定前用实际审核路径验证。

## 检查范围

本轮主审覆盖构建隔离、版本来源、归档追溯、签名状态标注与安装说明；无独立审查。终审技能引用的 specialist-checks 和 requesting-code-review / receiving-code-review / verification-before-completion 未安装，不声明完整原版门禁。其他 macOS/键盘与新身份升级路径继续列为待测。

# P0 验证报告

日期：2026-11-03；环境：Apple Silicon arm64，macOS 27.2，Xcode 27.2。
状态：核心原型可运行，基础操作已验证；P0 尚未全量验收，不进入 P1。

## 已实现

原生菜单栏应用、Dock 固定应用只读枚举、每秒轮询同步、数字 1 左侧键加 1～0 共 11 个物理键、Option/Command 修饰键选择、显隐切换、按下/释放去重、启动中防重复，以及独立命令行探针。默认不注册热键，用户需主动启用。当前 UI 是实验用，不是正式产品设计。

通过 Swift Package 分离纯映射逻辑与系统/界面代码，无第三方包。Package.swift 可由 Xcode 打开。macOS 13 目前只是编译下限，未在该系统运行，最低产品支持版本仍待决定。

## 验证矩阵

| 项目 | 状态 | 实际证据与边界 |
|---|---|---|
| F01 arm64 原生 | 通过（本机） | file 确认为 Mach-O arm64；三种构建成功，codesign --verify --strict 通过；ad-hoc 签名不是商店签名 |
| F02 全局热键注册 | 通过（基础路径） | 普通 UI 显示 11 个注册成功；普通/标准沙盒独立探针 registerStatus=0、unregisterStatus=0；释放后的真实输入恢复仍待测 |
| F02 真正触发 | 通过（普通版 Option+8） | 原型状态出现隐藏 App Store 操作；用户确认连续显示→隐藏→显示正常。自动化按键未得到确认，不作为通过证据 |
| F03 物理键位置 | 部分 | 11 个唯一键码及序列测试通过；不同输入法、外接/国际键盘、首键实际触发与全序列尚未逐项验证 |
| F04 初始 Dock 枚举 | 通过（普通版/只读偏好例外版） | CFPreferences 读取固定列表；Finder 作为系统固定项补在 persistent-apps 前；文件夹、最近项、临时运行项不参与；非应用/非法 URL 被过滤 |
| F04 实时重排 | 用户实测通过（普通版） | 用户确认交换 Dock 应用后列表自动更新；未仪器测量延迟，也未完整测试新增/移除及沙盒版连续同步 |
| F05 未运行启动 | 通过（普通版计算器） | initiallyRunning=false，启动后 activeAfterOpen=true |
| F05 隐藏与恢复 | 通过（普通/标准沙盒 API 实验） | hiddenAfterHide=true；重新打开后 hiddenAfterReopen=false、activeAfterReopen=true。标准沙盒计算器本来已运行，不算沙盒冷启动验证 |
| F05 长按与特殊窗口 | 待验证 | 去重机制已实现，但尚未实际长按；最小化、多窗口、跨 Space、全屏、无窗口与启动慢场景未验证 |
| F06 标准沙盒 Dock 读取 | 确认失败 | CFPreferences 无结果；真实 ~/Library/Preferences/com.apple.dock.plist 读取失败，NSCocoaErrorDomain 257 / Operation not permitted。首次容器目录不存在的实验不用于此结论 |
| F06 沙盒＋只读偏好例外 | 本机读取通过，审核未知 | com.apple.security.temporary-exception.shared-preference.read-only 仅包含 com.apple.dock；CFPreferences 返回固定应用列表；没有关闭 App Sandbox |
| F06 沙盒完整交互 | 待验证 | 单项 API 已验证；尚未让用户在例外版完成全局实体按键→映射→显隐的整条路径 |

## 独立 API 实验原始状态摘要

普通版：registerStatus=0，unregisterStatus=0，initiallyRunning=false，activeAfterOpen=true，hideReturned=false，hiddenAfterHide=true，hiddenAfterReopen=false，activeAfterReopen=true。

标准沙盒版：除 initiallyRunning=true 外，以上状态相同。实验没有模拟键盘事件；因此注册成功不等于真正热键分发已验证。

hide() 返回 false 而下一轮 run loop 观察 isHidden=true，已修正界面反馈：发出请求后观察实际隐藏状态，不再把该布尔返回值直接展示为操作结果。更新后的反馈需在重开最新构建后验收。

原始 JSON 留在本机 .build/evidence/（已被 Git 忽略，含本机应用路径，不默认提交）。

## 自动测试

swift test --arch arm64：5 项 Swift Testing 用例通过：重排位置、非法/非应用条目、重复路径、转义及中文路径、11 键序列。输出中 XCTest 的 0 tests 不是总测试数；实际 Swift Testing 报告为 5 tests passed。

这些测试证明解析/映射的边界，不替代真实 Dock 变化、键盘输入或系统显隐测试。

## 技术决策与下一步

1. 自动模式不能仅依赖标准沙盒直接访问 Dock；保留只读共享偏好临时例外作为候选，不改成仅手动模式。
2. 临时例外是苹果文档描述的能力，但本机成功不保证 App Store 审核接受。提交前需针对用途提供说明并核对当前要求；不可把它宣传为已获批方案。
3. 在 P0 后续补齐实体键盘、退出/停用释放、窗口场景、Dock 新增/移除和例外版端到端测试。最低 macOS 与最终分发路径仍待确认。
4. UI 框架暂用 AppKit 以隔离系统实验；不据此决定正式界面必须使用纯 AppKit。
5. 未提交、push、创建 PR、提交商店或公开发布。

## 官方依据

- [App Sandbox Temporary Exception Entitlements](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html)：只读共享偏好 entitlement 及例外用途说明。
- [NSRunningApplication](https://developer.apple.com/documentation/appkit/nsrunningapplication)：状态随主 run loop 更新，不能把同一轮的同步读取当作操作后的最终状态。
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)：正式提交前重新检查适用规则。

## 第二轮进展（同日）

新增 3 项 PressGate 测试，总计 8 项 Swift Testing 通过；三种模式已重新构建。沙盒完整实例已打开，标题明确显示 sandbox-preferences，Dock 列表和 11 个热键注册正常。已停止旧普通版，避免两实例污染。

实体按键的端到端、长按和跨 Space 测试包已交给用户；模拟按键未进入 Carbon 回调，计数为 0，不能用模拟事件代替实体测试。此时仍未收到第二轮实机结果，因此不把待验证项更新为通过。完整步骤见 [第二轮清单](followup-checklist.md)。

第二轮补充观察：原生 AX 状态显示 sandbox-preferences 窗口已收到 6 次按下、6 次动作、6 次释放，并记录 App Store active=true / hidden=false 及隐藏确认。因此沙盒真实热键到映射和显隐链路已观察；此快照仍不证明长按或跨 Space 的窗口可见性。摘要保存于 .build/evidence/sandbox-ui-observation.json。

## 第三轮更新

用户已针对 sandbox-preferences 版连续显隐、长按和跨普通桌面三项回复“测下来都OK”，这三项现按本机实测通过。其余最新状态以 [当前验收状态](current-status.md) 为入口，不将旧段落中的待确认文字当作最新结论。

## 本机核心验收收尾

用户对最后四项测试回复“测试都ok”。结合最小化修复复测与前两组实测，本机核心可行性通过。以 current-status.md 为最新结论；外接/国际键盘、其他系统及商店例外审核仍有限制，不宣称全平台或发布验收通过。

# P0 构建与测试

在终端执行：

```bash
cd /path/to/dockkeys
swift test --arch arm64
bash Scripts/build-p0.sh standard
open .build/standard/DockKeysP0.app
```

默认关闭快捷键。先确保没有其他 DockKeys P0 实例，使用 Option 做初测；选 Command 前关闭旧 Snap 的对应快捷键，避免抢占。原型启用会占用列表内的组合键。关闭设置窗口不退出；从菜单栏“DK P0”选择退出，或取消启用复选框释放键位。

三种构建（一次只运行一个）：

| 参数 | 产物目录 | 用途 |
|---|---|---|
| standard | .build/standard | 非沙盒基线 |
| sandbox | .build/sandbox | 仅标准 App Sandbox，用于证明限制；不预期能读 Dock |
| sandbox-preferences | .build/sandbox-preferences | 沙盒＋仅 com.apple.dock 的只读偏好临时例外；审核可接受性未确定 |

命令行探针：

```bash
.build/standard/DockKeysP0.app/Contents/MacOS/DockKeysP0 --probe
.build/standard/DockKeysP0.app/Contents/MacOS/DockKeysP0 --capability-smoke
```

--probe 只读 Dock 并输出 JSON，无法读取时非零退出。--capability-smoke 会注册/释放 Control+Option+Return 实验键，打开计算器、隐藏再显示，并恢复先前前台应用；不发送合成输入，不证明实际热键触发。15 秒未完成会报告超时。计算器会保持运行，不强制退出既有用户应用。两种探针对其他构建目录同样可用。

## 待完成手动矩阵

- 在另一个应用前台时逐个测试首键和 1～0，核对目标；Command/Option 分别测试。
- 按住键不反复显隐；释放后下次按键能触发。
- 交换、添加、移除普通固定项；预览与实际触发一致。不要通过写 plist 或重启 Dock 伪造同步。
- 中/英文输入法、内置/外接键盘；国际布局无设备时记录未验证。
- 目标后台、前台、最小化、无窗口、多窗口、其他 Space、全屏及启动中连续按键。
- 停用、重启、退出原型后键位释放；系统保留键或其他工具抢占时显示真实失败。
- 在 sandbox-preferences 版重复上述核心流程；标准沙盒读取失败时不注册错误映射。

完整现状见 [验证报告](validation-report.md)。首次打开最新构建后确认窗口，不把旧进程展示的状态当新构建结果。编译下限 macOS 13 未经兼容性实测，不代表正式支持声明。

## 第二轮原型

使用 `bash Scripts/build-p0.sh sandbox-preferences` 构建，确认窗口标题含 `sandbox-preferences`。原生菜单支持 Command+Q 退出。

新增按下/动作/释放计数，长按观察动作数；“清零测试计数”不释放当前按键状态。最近 12 条实验事件仅保存在内存。不要运行多个构建实例。

[第二轮验证清单](followup-checklist.md)

### 定向窗口恢复探针

`--reopen-probe` 仅打开/激活系统 App Store，15 秒超时。可在最小化、无窗口或全屏场景准备后执行，JSON 返回 active/hidden/pid；窗口可见性及 Space 状态必须另外观察。App Store 在本机关闭最后窗口后会退出，不能把该情形当作无窗口存活进程测试。

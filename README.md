# PointerPing

*Find it. Jump there. Jump back.*

PointerPing 是一款 macOS 菜单栏工具。用快捷键高亮鼠标指针、跳到指定屏幕，或回到跳转前的位置。跳屏时键盘焦点留在原窗口，你可以继续打字。

**[下载 v0.1.0 Beta 1](https://github.com/vidayu/PointerPing/releases/tag/v0.1.0-beta.1)** · macOS 14 及以上 · Apple Silicon 已实测，Intel 版本已编译、尚未实机验证。

## 安装

> 此测试版使用本地签名（ad hoc），未经 Apple 公证。macOS 可能阻止首次打开。请先确认下载来源可信、文件完整，并了解风险，再按 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445) 操作。也可以[从源码构建](#从源码构建)。

1. 在发布页的 **Assets** 下下载 `PointerPing-0.1.0-beta.1.dmg`。若已在运行 PointerPing，请先从菜单栏退出，避免快捷键冲突。
2. 打开 DMG，将 **PointerPing** 拖入 **Applications（应用程序）**，然后推出磁盘映像。
3. 从「应用程序」启动 PointerPing，点击菜单栏的指针图标即可操作。按 <kbd>⌃⌘0</kbd> 试试原地定位，单屏也能用。

<details>
<summary>可选 · 校验下载文件</summary>

从同一发布页下载 `PointerPing-0.1.0-beta.1.dmg.sha256`。将两个文件保存在同一目录，在该目录的终端中运行以下命令。若校验失败，请勿安装。

```sh
shasum -a 256 -c PointerPing-0.1.0-beta.1.dmg.sha256
```

</details>

## 默认快捷键

<kbd>⌃</kbd> 表示 Control，<kbd>⌘</kbd> 表示 Command。长按只触发一次，松开后可再次触发。

| 操作 | 全局快捷键 | 效果 |
| --- | --- | --- |
| 原地定位 | <kbd>⌃⌘0</kbd> | 高亮当前位置，指针保持不动 |
| 跳到指定屏幕 | <kbd>⌃⌘1</kbd>、<kbd>⌃⌘2</kbd>、<kbd>⌃⌘3</kbd> | 默认移到对应编号的屏幕中心并高亮 |
| 返回上次位置 | <kbd>⌃⌘</kbd> + <kbd>&#96;</kbd>（反引号，通常在数字 1 左侧） | 回到最近一次有效跳转的起点 |

也可以直接点击菜单项执行这些操作。离线屏幕会置灰。若系统拒绝注册某个快捷键，菜单会标出对应的动作，其他已注册的快捷键仍然可用。

**跨屏方向指引（源码版，Beta 1 暂未包含）**　按一下原地定位快捷键，指针所在屏会高亮，其他扩展屏会短暂显示指向它的箭头。箭头跟随屏幕的实际排列，与高亮同时消失。菜单定位和设置预览只显示高亮。

## 每屏位置记忆（源码版，Beta 1 暂未包含）

在 **设置 → 通用 → 跳转落点** 选择 **上次离开的位置**。例如，在左屏写代码时按 <kbd>⌃⌘3</kbd> 去右屏看文档，再从右屏按 <kbd>⌃⌘1</kbd>，指针会回到左屏刚才的位置。下次按 <kbd>⌃⌘3</kbd>，就能回到右屏上次离开的地方。

- 仅在用快捷键成功跳到另一块屏幕时记住出发位置。菜单跳屏可使用记忆点，但不会用菜单位置覆盖它。手动移动、定位和返回也不会改写记忆点。
- 首次跳到某块屏幕、记忆点越界或选择当前屏幕时，指针回到该屏中心。调整屏幕编号后，位置仍跟随原显示器。
- 每屏只记一个坐标。退出应用或切回 **屏幕中心** 就会清空这些坐标。返回键仍只回到最近一次有效跳转的起点。

## 单步返回怎么用

假设你在 1 号屏写代码，指针停在某一行，想去 3 号屏查看文档。

1. 按 <kbd>⌃⌘3</kbd>，指针跳到 3 号屏。PointerPing 自动记住起点，无需提前标记。
2. 移动指针、滚动文档，或按 <kbd>⌃⌘0</kbd> 找到指针。起点保持不变。
3. 按 <kbd>⌃⌘</kbd> + <kbd>&#96;</kbd>，指针回到 1 号屏原来的位置，返回记录随即清空。

**菜单和快捷键共用一个返回点。** 只有跳转成功且指针实际移动时才更新它。用菜单跳屏时，起点是选中菜单项那一刻的指针位置。想记住文档中的位置，建议直接在那里按跳屏快捷键。

手动跨屏、跳转失败或已在屏幕中心时重复按键，都不会创建或覆盖记录。若原屏断开或原位置越界，PointerPing 会短暂提示原因并保留返回点，恢复后可以重试。

## 设置与暂停

点击菜单栏的指针图标，选择 **设置…**。修改后立即生效。

- **屏幕** 首次按屏幕左边界从左到右、同列从上到下编号。将一行拖到另一行，目标行高亮后松开即可互换编号，按 <kbd>Esc</kbd> 取消。快捷键跟随编号，离线屏幕保留编号。
- **快捷键** 点击动作右侧的按键组合开始录制，按 <kbd>Esc</kbd> 取消。普通按键需搭配 Control、Option 或 Command，可加 Shift，也可单独使用 F1 至 F20。录制冲突或注册失败时保留原组合。其他应用的菜单快捷键可能无法检测。
- **通用** 选择「细环收拢」（默认）、「四角聚焦」或「经典光圈」，调整颜色和持续时间，点 **预览** 查看效果。关闭自动高亮后，原地定位和预览仍可用。登录时启动默认关闭，若显示「等待系统批准」，可打开系统设置处理或取消申请。

高亮固定在触发位置，快速连按只显示最后一次。高亮和提示都不会拦截键盘或鼠标输入。

选择菜单中的 **暂停快捷键** 可临时释放全局快捷键，期间仍能点击菜单操作。选择 **恢复快捷键** 或重启应用即可恢复。

## 隐私

PointerPing 只在执行跳屏、定位、预览或返回时读取指针位置，不持续跟踪鼠标轨迹。屏幕编号、显示器 UUID、显示名称、快捷键、高亮和跳转落点偏好保存在本机。每屏记忆点和单步返回点只在内存中保留，退出应用后清空。

## 从源码构建

用支持 Swift 6 的 Xcode 打开 [PointerPing.xcodeproj](./PointerPing.xcodeproj)，选择 PointerPing 和 My Mac，按 <kbd>⌘R</kbd> 运行。工程使用本地签名，启用 App Sandbox，无第三方依赖。

也可以在仓库根目录构建并启动 Release 版本。请先退出正在运行的 PointerPing。

```sh
xcodebuild -project PointerPing.xcodeproj -scheme PointerPing -configuration Release \
  -destination 'platform=macOS' -derivedDataPath .build/DerivedData build
open -g .build/DerivedData/Build/Products/Release/PointerPing.app
```

按 <kbd>⌘U</kbd> 或执行以下命令运行自动化测试。测试使用模拟快捷键、指针和登录项，以及独立的偏好存储，无需连接三块屏幕。

```sh
xcodebuild test -project PointerPing.xcodeproj -scheme PointerPing \
  -destination 'platform=macOS' -derivedDataPath .build/DerivedData
```

运行 [打包脚本](./scripts/build-dmg.sh) 可在 `.build/releases/` 下生成 DMG 及 SHA-256 校验文件。

```sh
./scripts/build-dmg.sh 0.1.0-beta.1
```

## 许可证

[MIT License](./LICENSE) © 2026 vidayu

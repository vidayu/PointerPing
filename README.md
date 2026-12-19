<img align="right" src="./PointerPing/Assets.xcassets/AppIcon.appiconset/256.png" width="96" height="96" alt="">

# PointerPing

简体中文 · [English](./README.en.md)　｜　[安装](#安装) · [快捷键](#默认快捷键) · [从源码构建](#从源码构建) · [MIT](./LICENSE)

PointerPing 是一款 macOS 菜单栏工具，用快捷键就能找到鼠标指针、跳到指定屏幕，再回到刚才的位置。**跳屏时键盘焦点留在原窗口**，你可以继续打字。

![三屏定位示意图。指针在中屏，左右两屏边缘的箭头都指向中屏。](./assets/locate.svg)

轻按 <kbd>⌃⌘C</kbd>，指针周围会亮起一圈柔光。需要转头看另一块屏幕时，按住快捷键，沿着屏幕边缘的箭头就能找到指针。高亮期间可以照常点击和滚动。

> **[下载 v0.2.1 正式版（DMG）](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg)** · [SHA-256](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg.sha256) · [更新说明](https://github.com/vidayu/PointerPing/releases/tag/v0.2.1) · [全部版本](https://github.com/vidayu/PointerPing/releases)
>
> **从旧版升级**　原有快捷键会保留，包括旧版默认的 <kbd>⌃⌘0</kbd>。要换成新的单手组合，请在「设置 → 快捷键 → 找到鼠标」点「恢复为 ⌃⌘C」。原有定位键也支持长按。

## 安装

支持 **macOS 14 及以上**。安装包包含 Apple Silicon 和 Intel 两种架构，目前仅在 Apple Silicon 上实机验证。应用界面为简体中文。

本版使用本地签名（ad hoc），未经 Apple 公证。macOS 可能阻止首次打开。请先确认来源可信，并参考 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445)。

1. 下载 [v0.2.1 安装包](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg) 和 [SHA-256 校验文件](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg.sha256)，放在同一目录。
2. 在该目录打开终端，运行以下命令。确认结果为 `OK` 后再安装。

   ```sh
   shasum -a 256 -c PointerPing-0.2.1.dmg.sha256
   ```

3. 如果已在运行 PointerPing，先从菜单栏退出。打开 DMG，将 **PointerPing** 拖入「应用程序」，升级时选择替换。推出 DMG 后从「应用程序」启动。
4. 首次安装请按 <kbd>⌃⌘C</kbd>（Control + Command + C）定位。升级后请用原来的快捷键，点菜单栏的指针图标即可查看「找到鼠标」当前的键位。

## 默认快捷键

<kbd>⌃</kbd> 是 Control，<kbd>⌘</kbd> 是 Command。按住跳屏或返回键只执行一次。

| 操作 | 快捷键 | 效果 |
| --- | --- | --- |
| 找到鼠标 | <kbd>⌃⌘C</kbd> | 轻按高亮指针，按住可持续查看标记和其他扩展屏上的方向箭头 |
| 跳到指定屏幕 | <kbd>⌃⌘1</kbd>、<kbd>⌃⌘2</kbd>、<kbd>⌃⌘3</kbd> | 默认落在对应屏幕的中心 |
| 返回上次位置 | <kbd>⌃⌘&#96;</kbd> | 回到上一次跳转的起点。反引号键通常在数字 1 左侧 |

按下就会显示标记。按满 0.3 秒后，标记和箭头保持在按下时的位置，松开后约 0.1 秒淡出。每次最多显示 10 秒。移动鼠标后，松开再按即可标记新位置。单屏也可以定位，按该屏的编号快捷键可把指针移回屏幕中心。

选择「暂停快捷键」后，仍可在菜单栏执行这三个操作。只有用快捷键原地定位时才显示跨屏指引，菜单定位和设置预览只显示指针高亮。

### 临时查看另一块屏幕

在 1 号屏写代码时，把指针停在正在读的那一行，按 <kbd>⌃⌘3</kbd> 去 3 号屏滚动文档。看完按 <kbd>⌃⌘&#96;</kbd>，指针就回到那一行。无需提前标记。

只有成功移动指针的跳屏才会更新返回点。手动移动、原地定位或重复跳到同一落点都不会覆盖它。**成功返回一次后记录清空**。如果原屏已断开，接回后可以重试。用菜单跳屏时，起点是点击菜单项时的指针位置。

### 在两块屏幕之间来回工作

在 **设置 → 通用 → 跳转落点** 选择「上次离开的位置」。从 1 号屏的编辑器按 <kbd>⌃⌘3</kbd> 跳到 3 号屏，把指针移到文档中的某个段落。按 <kbd>⌃⌘1</kbd> 回到编辑器，再按 <kbd>⌃⌘3</kbd>，指针就会回到上次离开 3 号屏时的坐标。

每块屏幕只记一个位置，只有用快捷键成功跨屏才会更新。菜单跳屏可以使用记忆点。首次跳转、记忆点越界或选择当前屏幕时，指针落在屏幕中心。切回「屏幕中心」或退出应用会清空每屏记忆。

## 自定义设置

点击菜单栏的指针图标，选择「设置…」。

- **屏幕**　首次按从左到右、同列从上到下编号。把一行拖到另一行即可互换编号。快捷键跟随编号，每屏记忆跟随显示器。
- **快捷键**　点击按键组合或「未分配」录制新键，按 <kbd>Esc</kbd> 取消。普通键需搭配 Control、Option 或 Command，也可单独使用 F1 至 F20。
- **通用**　可预览「柔光收拢」「四角聚焦」和「经典光圈」，调整颜色、时长和跳转落点。关闭跳屏和返回时的自动高亮后，仍能原地定位。登录时启动默认关闭。

<details>
<summary>新接入的显示器没有快捷键怎么办？</summary>

PointerPing 会尝试为 4～9 号屏注册 <kbd>⌃⌘4</kbd> 至 <kbd>⌃⌘9</kbd>。若组合已被占用，或编号为 10 及以上，请在「快捷键」中点击对应行的「未分配」录制。也可以直接从菜单栏跳到该屏幕。

</details>

<details>
<summary>怎样清理不再使用的屏幕？</summary>

断开显示器会保留编号和快捷键。在「设置 → 屏幕」中，将指针移到离线屏幕所在行并点击垃圾桶，或右键选择「移除离线屏幕…」。确认后，该屏的记忆点和相关返回点会清空，其他屏幕的编号不变。1～3 号的快捷键保留，4 号及以上的快捷键释放。再次接入时按新屏处理，优先分配最小空闲编号。

</details>

<details>
<summary>快捷键冲突或想恢复默认设置怎么办？</summary>

在「快捷键」中为冲突的操作换一个组合。其他应用的菜单快捷键可能无法自动检测。v0.2.1 中，点击一行的「恢复为…」只重置该项。点击「全部恢复默认…」并确认可重置全部快捷键，10 号及以上屏幕恢复为「未分配」。屏幕编号和其他偏好保持不变。若系统拒绝注册要恢复的组合，原设置会保留。

</details>

## 隐私与权限

- PointerPing 在本机运行，启用 App Sandbox，无需联网，没有遥测。定位、跳屏和返回不申请辅助功能、输入监控或屏幕录制权限。
- 应用按需读取指针位置，不持续记录移动轨迹。返回点和每屏记忆点只保存在内存中，退出即清空。
- 显示器名称、UUID、编号和快捷键等偏好保存在本机。可选的登录项由 macOS 管理，开启时可能需要系统批准。

## 从源码构建

使用支持 Swift 6 的 Xcode 打开 [PointerPing.xcodeproj](./PointerPing.xcodeproj)，选择 **PointerPing → My Mac**，按 <kbd>⌘R</kbd> 运行，按 <kbd>⌘U</kbd> 测试。项目使用 SwiftUI、AppKit 和 Core Graphics，采用本地签名，无第三方依赖。

也可以在仓库根目录执行以下命令。启动前先退出已运行的 PointerPing，避免两份应用争用快捷键。

```sh
xcodebuild -project PointerPing.xcodeproj -scheme PointerPing -configuration Release \
  -destination 'platform=macOS' -derivedDataPath .build/DerivedData build
open -g .build/DerivedData/Build/Products/Release/PointerPing.app
```

<details>
<summary>运行测试与本地打包</summary>

应用测试使用模拟屏幕布局、指针、快捷键和登录项，无需连接多块屏幕。

```sh
xcodebuild test -project PointerPing.xcodeproj -scheme PointerPing \
  -destination 'platform=macOS' -derivedDataPath .build/DerivedData
/usr/bin/python3 scripts/test-dmg-privacy.py
```

[打包脚本](./scripts/build-dmg.sh) 在 `.build/releases/` 下生成通用 DMG 和 SHA-256 校验文件。以下命令仅在本地打包，不会上传文件或覆盖同名产物。

```sh
./scripts/build-dmg.sh 0.2.1
```

脚本将调试符号留在本地，并对待打包文件、DMG 和解压后的映像执行[隐私检查](./scripts/check-dmg-privacy.py)。发现本机路径、调试文件或检查失败时会停止打包。

</details>

## 反馈与贡献

欢迎通过 [Issues](https://github.com/vidayu/PointerPing/issues) 反馈问题。请附上应用版本、macOS 版本、屏幕排列、复现步骤和预期结果。截图或日志请先隐去用户名、设备标识和私人内容。

提交 Pull Request 时，请说明改动解决的问题和验证方式。涉及多屏行为时，建议补充模拟布局测试。

## 许可证

[MIT License](./LICENSE) © 2026 vidayu

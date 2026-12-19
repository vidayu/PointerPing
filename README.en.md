<img align="right" src="./PointerPing/Assets.xcassets/AppIcon.appiconset/256.png" width="96" height="96" alt="">

# PointerPing

[简体中文](./README.md) · English　|　[Install](#install) · [Shortcuts](#default-shortcuts) · [Build from source](#build-from-source) · [MIT](./LICENSE)

**Find it. Jump there. Jump back.** PointerPing is a macOS menu bar app that helps you find your mouse pointer, move it to a specific display, and return to where you left off. Keyboard focus stays in the original window so you can keep typing.

![Three-display example. A ring highlights the pointer on the center display. The arrows on the displays to either side point toward it.](./assets/locate.svg)

Tap <kbd>⌃⌘C</kbd> to highlight the pointer with a soft ring. Hold the shortcut while you look across your displays and follow the arrows at the edges. You can click and scroll through the highlight.

> **[Download v0.2.1 (DMG)](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg)** · [SHA-256](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg.sha256) · [Release notes](https://github.com/vidayu/PointerPing/releases/tag/v0.2.1) · [All releases](https://github.com/vidayu/PointerPing/releases)
>
> **Upgrading?** Your shortcuts stay the same, including the previous default <kbd>⌃⌘0</kbd>. To switch to the new one-handed shortcut, go to **Settings → Shortcuts → Locate** (设置 → 快捷键 → 找到鼠标) and click **恢复为 ⌃⌘C**. You can also hold your existing Locate shortcut to keep the highlight visible.

## Install

Requires **macOS 14 or later**. The DMG includes Apple Silicon and Intel builds. Only Apple Silicon has been tested on hardware. The app interface is in Simplified Chinese.

This release uses ad hoc signing and has not been notarized by Apple. macOS may block the first launch. Check that you trust the source and read [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445).

1. Download the [v0.2.1 DMG](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg) and its [SHA-256 checksum](https://github.com/vidayu/PointerPing/releases/download/v0.2.1/PointerPing-0.2.1.dmg.sha256) to the same folder.
2. Open Terminal in that folder and run the command below. Proceed only if it prints `OK`.

   ```sh
   shasum -a 256 -c PointerPing-0.2.1.dmg.sha256
   ```

3. Quit any running copy of PointerPing from the menu bar. Open the DMG and drag **PointerPing** into **Applications**. If upgrading, choose **Replace**. Eject the DMG and launch the app from Applications.
4. On a fresh install, press <kbd>⌃⌘C</kbd> (Control + Command + C) to find the pointer. After an upgrade, use your existing shortcut. Click the pointer icon in the menu bar to see the shortcut next to **Locate** (找到鼠标).

## Default shortcuts

<kbd>⌃</kbd> means Control and <kbd>⌘</kbd> means Command. Holding Jump or Go Back triggers it once.

| Action | Shortcut | What happens |
| --- | --- | --- |
| Locate | <kbd>⌃⌘C</kbd> | Tap to highlight the pointer. Hold to keep the marker and arrows on other extended displays visible. |
| Jump | <kbd>⌃⌘1</kbd>, <kbd>⌃⌘2</kbd>, <kbd>⌃⌘3</kbd> | Moves the pointer to the center of the numbered display by default. |
| Go back | <kbd>⌃⌘&#96;</kbd> | Returns to the start of the last jump. The backtick key is usually to the left of 1. |

The marker appears immediately. Hold for 0.3 seconds to keep the marker and arrows at their original positions. They fade over about 0.1 seconds on release, with a 10-second limit from the initial press. Release and press again to highlight a new position. Locate also works on one display, where the display’s number shortcut brings the pointer back to the center.

All three actions are also available from the menu bar, even when shortcuts are paused (暂停快捷键). Only the Locate shortcut shows directions on other displays. Locating from the menu or previewing a style highlights the pointer alone.

### Take a quick detour

While writing code on display 1, point to the line you’re reading and press <kbd>⌃⌘3</kbd> to scroll through a document on display 3. Press <kbd>⌃⌘&#96;</kbd> to return to that line. PointerPing saves the starting position automatically.

Only a jump that moves the pointer updates the return point. Moving by hand, locating the pointer, or jumping to the same spot leaves it intact. **A successful return clears it.** If the original display is offline, reconnect it and try again. A jump from the menu starts at the menu item you clicked.

### Work back and forth between displays

In **Settings → General → Jump destination** (设置 → 通用 → 跳转落点), select **Last position** (上次离开的位置). Press <kbd>⌃⌘3</kbd> to jump from your editor on display 1 to the document on display 3. Point at a paragraph, then press <kbd>⌃⌘1</kbd> to return to your editor. The next time you press <kbd>⌃⌘3</kbd>, the pointer lands where you left it on display 3.

PointerPing remembers one position per display. Only a successful keyboard jump to a different display updates it. Menu jumps can use saved positions. The pointer lands in the center if there’s no valid position or you choose the current display. Quitting or switching back to **Screen center** (屏幕中心) clears these positions.

## Settings

Click the pointer icon in the menu bar and choose **Settings** (设置…).

- **Displays (屏幕)** — Displays are initially numbered from left to right, then top to bottom for aligned left edges. Drag one row onto another to swap numbers. Shortcuts follow the numbers. Saved positions stay with the displays.
- **Shortcuts (快捷键)** — Click a shortcut or **Unassigned** (未分配) to record a combination. Press <kbd>Esc</kbd> to cancel. Use Control, Option, or Command with a regular key. You can also use a function key (F1–F20) on its own.
- **General (通用)** — Preview the soft ring, four corners, or classic ring. Adjust color, duration, and jump destination. Locate still works if you turn off automatic highlighting on jumps and returns. Launch at login is off by default.

<details>
<summary>Why doesn’t my new display have a shortcut?</summary>

PointerPing tries to register <kbd>⌃⌘4</kbd> through <kbd>⌃⌘9</kbd> for the corresponding displays. If a combination is taken or the display number is 10 or higher, click **Unassigned** (未分配) in Shortcuts to record one. You can also jump to the display from the menu bar.

</details>

<details>
<summary>How do I remove a display I no longer use?</summary>

A disconnected display keeps its number and shortcut. In **Settings → Displays** (设置 → 屏幕), hover over an offline row and click the trash icon, or right-click and choose **Remove offline display** (移除离线屏幕…). Confirming clears its saved position and any return point on that display. Other displays keep their numbers. Shortcuts for 1–3 stay assigned. Higher numbers release their shortcuts. Reconnecting the removed display assigns it the lowest available number.

</details>

<details>
<summary>How do I resolve a conflict or reset my shortcuts?</summary>

Choose another combination in Shortcuts. Some menu shortcuts in other apps can go undetected. In v0.2.1, click **Restore** (恢复为…) on a row to reset just that action. Click **Reset all** (全部恢复默认…) and confirm to reset all shortcuts. Displays 10 and up become unassigned. Display numbers and other preferences stay intact. If macOS rejects a replacement, PointerPing keeps your previous settings.

</details>

## Privacy and permissions

- PointerPing runs locally in the App Sandbox. It works offline and has no telemetry. Locate, Jump, and Go Back do not request Accessibility, Input Monitoring, or Screen Recording access.
- The app reads the pointer position on demand without tracking its path. Return points and per-display positions stay in memory until you quit.
- Display names, UUIDs, numbers, and preferences such as shortcuts are stored locally. macOS manages the optional login item and may ask you to approve it.

## Build from source

Open [PointerPing.xcodeproj](./PointerPing.xcodeproj) in Xcode with Swift 6 support. Choose **PointerPing → My Mac**. Press <kbd>⌘R</kbd> to run or <kbd>⌘U</kbd> to test. The app uses SwiftUI, AppKit, and Core Graphics, with ad hoc signing and no third-party dependencies.

To run a Release build from the repository root, quit any running copy first to avoid shortcut conflicts.

```sh
xcodebuild -project PointerPing.xcodeproj -scheme PointerPing -configuration Release \
  -destination 'platform=macOS' -derivedDataPath .build/DerivedData build
open -g .build/DerivedData/Build/Products/Release/PointerPing.app
```

<details>
<summary>Run tests and build a local DMG</summary>

The app tests simulate display layouts, pointer movement, shortcuts, and login items. A single display is enough.

```sh
xcodebuild test -project PointerPing.xcodeproj -scheme PointerPing \
  -destination 'platform=macOS' -derivedDataPath .build/DerivedData
/usr/bin/python3 scripts/test-dmg-privacy.py
```

The [packaging script](./scripts/build-dmg.sh) writes a universal DMG and SHA-256 checksum to `.build/releases/`. It runs locally, uploads nothing, and refuses to overwrite existing output.

```sh
./scripts/build-dmg.sh 0.2.1
```

Debug symbols stay on the build machine. The script runs [privacy checks](./scripts/check-dmg-privacy.py) on the staged files, the DMG, and the uncompressed image. Packaging stops if a check fails or detects local build paths or debug files.

</details>

## Feedback and contributions

To report a bug, [open an issue](https://github.com/vidayu/PointerPing/issues) with your PointerPing and macOS versions, display arrangement, steps to reproduce, and expected behavior. Redact usernames, device identifiers, and private content from screenshots and logs.

For pull requests, describe the problem and how you tested the change. For changes to multi-display behavior, consider including a simulated layout test.

## License

[MIT License](./LICENSE) © 2026 vidayu

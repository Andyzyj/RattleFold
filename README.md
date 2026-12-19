# RattleFold

[简体中文](#简体中文) · [English](#english)

**[下载 Mac 版 · Download for Mac](https://github.com/Andyzyj/RattleFold/releases/download/v1.1/RattleFold-1.1-arm64.dmg)** · [Release notes & SHA-256](https://github.com/Andyzyj/RattleFold/releases/tag/v1.1)

RattleFold 1.1 · Apple silicon · macOS 15+

## 简体中文

RattleFold 把菜单栏右侧的应用图标收进三列托盘。点按三角，托盘就会向下展开。你可以把常用图标留在菜单栏，系统状态图标也会保留。

### 安装

只支持搭载 Apple 芯片的 Mac。请下载上方的 DMG，安装时无需编译器。当前版本使用本地临时签名，未经 Apple 公证。

1. 打开 `RattleFold-1.1-arm64.dmg`，将 **RattleFold** 拖到 **Applications** 文件夹，然后推出磁盘映像。
2. 从“应用程序”打开 **RattleFold**。如果 macOS 提示无法验证开发者，仅在确认下载来源可信后，按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 在 **系统设置 → 隐私与安全性** 中选择 **仍要打开**。
3. 在 **系统设置 → 隐私与安全性 → 辅助功能** 中添加并开启 **RattleFold**。它使用这项权限识别菜单栏图标及其位置，并调用你点选的图标。无需屏幕录制权限。
4. 右键点按菜单栏的三角，选择 **退出 RattleFold**，再从“应用程序”打开。RattleFold 只在菜单栏显示，不占用程序坞。

### 使用

| 操作 | 方法 |
| --- | --- |
| 打开或收起托盘 | 点按菜单栏的三角。点按托盘外部也能关闭托盘。 |
| 打开应用的原菜单 | 点按托盘里的图标。原图标会短暂回到菜单栏，方便操作原菜单。 |
| 让图标常显 | 右键点按三角，选择 **在菜单栏中整理图标…**。按住 `⌘`，沿菜单栏把原图标拖到三角右侧，再点按三角完成整理。 |
| 把图标收回托盘 | 进入整理模式，按住 `⌘` 把原图标拖到竖线左侧，再点按三角。 |
| 登录时自动运行 | 右键点按三角，勾选 **登录时启动**。再次选择即可关闭。 |

请在菜单栏中拖动原图标。托盘内暂不支持直接拖出。部分应用不提供菜单栏图像或菜单操作，托盘会改用应用图标，或展开菜单栏供你手动选择。需要查看实时数值时，请将对应图标设为常显。

## English

RattleFold groups app icons on the right side of your Mac menu bar into a three-column tray. Click the triangle to open the tray below the menu bar. System status icons stay visible, and you can keep frequently used apps beside them.

### Install

RattleFold requires Apple silicon and macOS 15 or later. The DMG contains a ready-to-run app. This build has an ad hoc signature and has not been notarized by Apple.

1. Open `RattleFold-1.1-arm64.dmg`. Drag **RattleFold** to **Applications**, then eject the disk image.
2. Open **RattleFold** from **Applications**. If macOS cannot verify the developer, follow [Apple’s instructions](https://support.apple.com/en-us/102445) for **Open Anyway** in **System Settings → Privacy & Security**. Proceed only if you trust the download.
3. In **System Settings → Privacy & Security → Accessibility**, add and enable **RattleFold**. It uses Accessibility to identify and locate menu bar items and activate the one you select. It does not require Screen Recording.
4. Right-click the triangle and choose **退出 RattleFold** to quit. Reopen the app from **Applications**. Look for the triangle in the menu bar. The app has no Dock icon.

### Use the tray

The menus in version 1.1 are in Chinese.

| Task | Steps |
| --- | --- |
| Open or close the tray | Click the triangle. Click outside the tray to dismiss it. |
| Open an app’s original menu | Click its icon in the tray. The original icon briefly returns to the menu bar while you use the menu. |
| Keep an icon visible | Right-click the triangle and choose **在菜单栏中整理图标…** to arrange icons. Hold `⌘` and drag the original icon along the menu bar to the right of the triangle. Click the triangle to finish. |
| Move an icon back into the tray | Enter arrange mode. Hold `⌘` and drag the original icon to the left of the vertical line. Click the triangle to finish. |
| Start at login | Right-click the triangle and select **登录时启动**. Select it again to turn it off. |

Drag icons on the menu bar itself. You cannot drag them out of the tray. Some apps do not expose their menu bar artwork or actions. RattleFold can show the app icon or reveal the original menu bar for manual selection. Keep live readouts visible to see their current values.

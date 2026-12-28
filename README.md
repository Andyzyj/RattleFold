# RattleFold

[简体中文](#简体中文) · [English](#english)

**[下载 Mac 版 · Download for Mac](https://github.com/Andyzyj/RattleFold/releases/download/v1.4.0/RattleFold-1.4.0-arm64.dmg)** · [Release notes & SHA-256](https://github.com/Andyzyj/RattleFold/releases/tag/v1.4.0)

RattleFold 1.4.0 · Apple silicon · macOS 15+

## 简体中文

RattleFold 把菜单栏右侧的应用图标收进三列托盘。点按三角，托盘就会向下展开。你可以把常用图标留在菜单栏，系统状态图标默认常显。

### 1.4.0 更新日志

- 1.3.1 会先把图标放回菜单栏再打开菜单。现在，点按托盘图标就能在旁边打开应用提供的标准菜单。即使菜单栏放不下原图标，也能选择命令。
- 支持右键和按住 Control 点按。标准菜单会显示快捷键、勾选状态和子菜单。按 Esc 可以回到托盘继续选择。应用没有提供右键菜单时，右键不会误触左键操作。
- 改进屏幕边缘和延迟弹窗的定位。对于由辅助进程触发的独立浮窗，只有在能确认归属并且应用允许移动时，才会调整位置。

### 安装

只支持搭载 Apple 芯片的 Mac。请下载上方的 DMG，安装时无需编译器。下载版采用临时签名，未经 Apple 公证。升级前请退出旧版。如果升级后无法识别图标，请在“辅助功能”中移除旧条目，重新添加并开启新版。

1. 打开 `RattleFold-1.4.0-arm64.dmg`，将 **RattleFold** 拖到 **Applications** 文件夹，然后推出磁盘映像。
2. 从“应用程序”打开 **RattleFold**。如果 macOS 提示无法验证开发者，仅在确认下载来源可信后，按 [Apple 的说明](https://support.apple.com/zh-cn/102445) 在 **系统设置 → 隐私与安全性** 中选择 **仍要打开**。
3. 在 **系统设置 → 隐私与安全性 → 辅助功能** 中添加并开启 **RattleFold**。它使用这项权限识别菜单栏图标及其位置，调用你点选的图标，并移动你指定的菜单栏项。新消息提醒默认开启，应用会检查角标和能单独识别的通知横幅来源。无需屏幕录制权限。
4. 右键点按菜单栏的三角，选择 **退出 RattleFold**，再从“应用程序”打开。RattleFold 只在菜单栏显示，不占用程序坞。

### 使用

| 操作 | 方法 |
| --- | --- |
| 打开或收起托盘 | 点按菜单栏的三角。点按托盘外部也能关闭托盘。 |
| 打开应用菜单 | 点按或右键点按托盘里的图标。标准菜单会在图标旁弹出，菜单栏保持收起。按 Esc 取消后可继续选择其他图标。 |
| 让图标常显 | 右键点按三角，选择 **整理图标…**，将图标拖到竖线左侧的 **常显** 栏。 |
| 把图标收回托盘 | 在整理面板中拖到右侧的 **收进托盘** 栏。也可以点按图标换边，整理好后点 **完成**。 |
| 新消息时临时常显 | 右键点按三角，可开关 **新消息时临时常显**。点按临时图标打开原菜单，右键点按可提前收回。 |
| 调整提醒时长 | 右键点按三角，选择 **常显时长**。默认直到未读清除，可选 30 秒、1 分钟，或在 **自定义…** 中填写时、分、秒。留空按 0 计算，合计至少 10 秒。 |
| 登录时自动运行 | 右键点按三角，勾选 **登录时启动**。再次选择即可关闭。 |

新消息提醒默认开启。RattleFold 把首次读到的角标当作起点。应用角标增加或出现可识别的新横幅时，应用图标会暂时显示在三角旁。新消息会重新计时，未读角标清零时提前收回。临时显示不会改动原来的收纳设置。

应用需要提供可读取的数字或圆点角标，或者由系统在通知横幅中单独标明应用来源。如果只有横幅而没有未读状态，RattleFold 无法判断何时已读，可选定时或右键收回。角标和来源仅在本机处理，不读取通知正文，不保存通知历史。

整理图标不会移动你的鼠标，也不会模拟拖拽。把托盘里的普通应用改为常显后，三角旁会出现一个快捷图标。点按它可打开原菜单。新消息直接在这个图标上标红点。拖回右栏就会移除快捷图标，原图标的顺序保持不变。无法唯一识别的图标只在本次运行中记住选择。

时钟、控制中心和隐私指示器等带锁项目不能移动。对于位置只读的原生图标，RattleFold 只能调整紧邻它的分界。若图标与三角不相邻，或各屏幕上的位置无法核实，请按住 ⌘ 在菜单栏中手动整理。

标准菜单会显示应用提供的快捷键。部分应用没有公开菜单项图像，这些图像可由本机配置补充。对于只支持点按的图标，左键执行原有操作，右键会提示没有可用的右键菜单。自定义浮窗能否贴近图标取决于应用是否允许识别和调整位置。

### 本机构建与升级

将本机 Rattle 编译器加入 `PATH`，或在 `.rattle-path` 中填写编译器的绝对路径。运行 `./test.sh` 测试，运行 `./build.sh` 生成 `build/RattleFold.app`。测试使用独立目录和临时签名。

要在本机升级时保留授权，请在项目根目录的 `.rattlefold-signing` 中写入钥匙串内代码签名证书的 40 位十六进制指纹。私钥留在钥匙串中。请保留此文件和签名身份。首次构建未指定证书时使用临时签名，更新后可能需要重新授权。

## English

RattleFold groups app icons on the right side of your Mac menu bar into a three-column tray. Click the triangle to open the tray below the menu bar. System status icons stay visible by default, and you can keep frequently used apps beside them.

### What's new in 1.4.0

- In 1.3.1 the original icon had to return to the menu bar first. Standard menus now open beside the tray icon, even when the menu bar has no space for it.
- Right-click and Control-click are supported. Standard menus show shortcuts, checkmarks, and submenus. Press Esc to return to the tray. If an app has no context menu, a right-click won't trigger its primary action.
- Positioning is improved near screen edges and for delayed popovers. RattleFold moves a separate popup from a helper process only if it can identify the window and the app allows repositioning.

### Install

RattleFold requires Apple silicon and macOS 15 or later. The DMG contains a ready-to-run app. The download is ad hoc signed and has not been notarized by Apple. Quit the previous version before upgrading. If icons are missing after an update, remove the old Accessibility entry, then add and enable the new app.

1. Open `RattleFold-1.4.0-arm64.dmg`. Drag **RattleFold** to **Applications**, then eject the disk image.
2. Open **RattleFold** from **Applications**. If macOS cannot verify the developer, follow [Apple’s instructions](https://support.apple.com/en-us/102445) for **Open Anyway** in **System Settings → Privacy & Security**. Proceed only if you trust the download.
3. In **System Settings → Privacy & Security → Accessibility**, add and enable **RattleFold**. It uses Accessibility to identify and locate menu bar items, activate your selection, and move items you choose. RattleFold also checks app badges and separately identified banner sources when alerts are enabled. It does not require Screen Recording.
4. Right-click the triangle and choose **退出 RattleFold** to quit. Reopen the app from **Applications**. Look for the triangle in the menu bar. The app has no Dock icon.

### Use the tray

The app’s menus are in Chinese. The table below includes the labels you’ll see.

| Task | Steps |
| --- | --- |
| Open or close the tray | Click the triangle. Click outside the tray to dismiss it. |
| Open an app’s menu | Click or right-click its tray icon. Standard menus open next to the icon while the menu bar stays folded. Press Esc to dismiss the menu and choose another icon. |
| Keep an icon visible | Right-click the triangle and select **整理图标…** (Organize). Drag the icon to **常显** (Always visible) on the left. |
| Move an icon back into the tray | Drag the icon to **收进托盘** (Tray) on the right. You can also click a row to switch sides. Click **完成** (Done) when finished. |
| Show an icon for new activity | Right-click the triangle to toggle **新消息时临时常显**. Click a temporary icon to open its original menu or right-click it to dismiss the reminder. |
| Choose a duration | Open **常显时长**. Choose until unread clears (default), 30 seconds, 1 minute, or **自定义…** for hours, minutes and seconds. Blank fields count as zero. The minimum total is 10 seconds. |
| Start at login | Right-click the triangle and select **登录时启动**. Select it again to turn it off. |

Alerts are on by default. The first badge reading sets a baseline. A new or increased badge or an identifiable new banner brings a temporary icon next to the triangle without changing the saved arrangement. New activity restarts the timer. Clearing the badge ends the reminder early.

Detection requires an accessible count or dot badge, or a system banner that identifies its source separately. A banner alone cannot tell RattleFold when a message has been read. Choose a timer or dismiss the reminder manually in that case. Processing stays on the Mac. RattleFold does not read notification bodies or keep a notification history.

The organizer never moves your pointer or simulates a drag. Moving a regular app out of the tray adds a shortcut next to the triangle. Click it to open the original menu. New activity adds a red dot to that same shortcut. Moving it back removes the shortcut and preserves the order of the original icons. An icon without a unique identity keeps its setting for the current session only.

Locked items include the clock, Control Center, and privacy indicators. For a read-only native item, RattleFold can shift its own boundary only when the item is adjacent. If it is farther away or the layout cannot be verified on every display, hold ⌘ and drag the original icon in the menu bar.

Standard menus show shortcuts supplied by the app. Local settings can provide missing menu item images. For icons that support only a primary click, a left-click performs the usual action and a right-click shows a notice. Custom popovers can appear beside the icon when the app exposes them and allows repositioning.

### Local builds and updates

Put the Rattle compiler on your `PATH` or save its absolute path in `.rattle-path`. Run `./test.sh` for an isolated, ad hoc signed test build. Run `./build.sh` to create `build/RattleFold.app`.

To keep a consistent identity across local updates, save the 40-digit hexadecimal fingerprint of a code signing certificate in `.rattlefold-signing` at the project root. Keep that file and the corresponding identity in Keychain. The private key stays in Keychain. A first build without a configured identity uses an ad hoc signature and may require renewed permission after updates.

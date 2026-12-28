# 帧取 FrameSnap 1.0.2

macOS 菜单栏和 Windows 托盘截图工具。框选后保存 PNG 或录制 GIF，完成后自动复制到剪贴板。只在本机处理画面，不录音、不上传，不设置开机自启。

## Windows 10 / 11

[Windows 安装及操作指南](Windows/README.md) · [Windows 构建记录与成品包](https://github.com/lwyMia/FrameSnap/actions/workflows/windows.yml)

在已获仓库访问权限的 Windows 电脑上把这段话发给 Codex 即可。

> 请从 https://github.com/lwyMia/FrameSnap 克隆 main 分支或使用现有工作副本。先查看 Windows/README.md。首次在仓库根目录执行 `cmd /c Windows\install.cmd`，更新时先退出托盘中的帧取，再执行 `cmd /c Windows\update.cmd`。保留设置和截图。检查编译测试、开始菜单快捷方式、Ctrl + Shift + A 区域截图、Ctrl + Shift + G 动图录制与粘贴。

Windows 使用 C# 和 .NET Framework 4.8。完整源码下载后也可以直接双击 `Windows/install.cmd`。Windows 和 macOS 分别构建，以下章节适用于 Mac。

## 让另一台 Mac 上的 Codex 安装

在另一台 Mac 上登录有权读取本私有仓库的 GitHub 账号。可以把下面这段话直接发给 Codex。

> 请在这台 Mac 上安装或更新 https://github.com/lwyMia/FrameSnap 的 main 分支。检查 macOS 14+、Apple 命令行开发工具及仓库访问权限。首次克隆后运行 bash install.command，已有干净的 main 工作副本则运行 bash update.command。等帧取结束录制并退出后再安装。保留截图、设置及未提交的改动。安装后从脚本输出的应用路径打开帧取，检查版本和两个快捷键。屏幕录制权限由我在系统设置中确认。

## 手动安装

要求 macOS 14 或更新版本、Git、Swift 编译器和 macOS 14 或更新 SDK。已在 Apple 芯片、macOS 15.5、Swift 6.0.3 上测试。脚本按当前架构构建，未在 Intel Mac 实测。缺少 Apple 命令行工具时，执行 `xcode-select --install` 并完成系统安装。

```bash
git clone https://github.com/lwyMia/FrameSnap.git
cd FrameSnap
bash install.command
```

默认安装到 `/Applications/FrameSnap.app`。若系统目录不可写且没有系统级旧版，或之前已安装到个人目录，则使用 `~/Applications/FrameSnap.app`。从脚本输出的位置打开应用。若工作区限制写入，可执行 `bash build.command`，再通过访达将生成的应用复制到“应用程序”。

## 拉取更新

在原来的 FrameSnap 仓库根目录执行以下命令。请先退出正在运行的帧取。

```bash
bash update.command
```

脚本仅在干净的 main 分支执行快进更新，遇到分叉或本地领先会停止安装。编译及测试成功后才替换应用。内容相同时跳过替换，内容变更时会先把旧版移到同目录下的隐藏备份文件夹，路径会显示在终端中。需要回退时，先退出帧取，用访达“前往文件夹”定位备份，移走新版，再将备份移回原位置。不会修改截图目录或用户偏好设置。

## 首次授权

请先右键菜单栏取景框图标，选择“退出帧取”。仅关闭窗口会让旧版继续运行。将新版放到固定位置后再打开。窗口标题应显示 1.0.2。点右上角的“…”可打开录屏权限设置、定位当前应用或彻底退出。若已开启权限但仍被拒绝，请在系统设置的“隐私与安全性 → 录屏与系统录音”中移除旧的 FrameSnap 条目，再用“＋”添加当前应用，允许录屏后退出重开。不要只勾选录音。无需改动其他应用的权限。

## 日常操作

- ⌥⇧A 区域截图。按住鼠标左键拖动，松开保存 PNG 并复制图像。按 ⌘V 粘贴。
- ⌥⇧G 录制 GIF。拖动选择，松开后等红框及计时出现，再操作要演示的内容。再次按 ⌥⇧G、点悬浮停止按钮或菜单栏计时器停止并导出。菜单栏出现“GIF 已复制 ✓”后即可按 ⌘V 粘贴。导出完成后不自动弹出主窗口。点击菜单栏图标可重新打开主窗口，点“复制”重试或点“查看”，在访达用空格预览，或直接拖进聊天。部分聊天软件会将粘贴的动图作为静态图片处理，建议发送原文件。
- 框选时 Esc 或右键取消。一次只能选择一块显示器内的区域。最小尺寸为 8 × 8 个屏幕逻辑点。
- 关闭主窗口后仍驻留菜单栏。左键点取景框图标重新打开，右键可退出。快捷键被其他软件占用时请使用窗口按钮。
- 默认保存到 ~/Pictures/FrameSnap，可在窗口下方更改。PNG 使用屏幕像素分辨率。GIF 最长 20 秒，最高 10 帧/秒，长边最多 960 像素。压缩帧缓存达 96 MiB 时可能提前结束。静态内容会延长单帧停留时间。受保护内容可能显示黑屏。

## 本地构建

安装包含 macOS 14 或更新 SDK 的 Apple 命令行开发工具。进入源码目录执行 `bash build.command` 即可测试、构建、本机签名并验证 dist 下按版本单独存放的 FrameSnap.app。使用当前 CPU 架构，无第三方依赖。若遇到重复的 SwiftBridging 模块声明，Tools/compiler.sh 使用临时 VFS 映射，仅在编译时遮蔽重复的声明文件。重新编译后可能需要重新授权。

Tests/main.swift 使用合成画面测试 PNG、GIF、循环与时长、坐标及缩放。实际录屏请授权后分别用两种模式框选同一处区域，检查截图粘贴、动图时长和停止操作。应用测试无需提供密码或任何账号。

### 帧取 1.1.0 · 截图标注与自定义快捷键

框选后可以调整范围，添加文字、矩形、椭圆、箭头、画笔、序号、马赛克或实色遮挡。按 Enter 完成并复制，Esc 取消。支持标注撤销、重做。

在主窗口设置中可以修改或禁用截图和 GIF 快捷键。注册失败时保留原设置。习惯松开鼠标立即保存的用户可开启“快速截图”。以下为默认快捷键。

在下方 **Assets** 选择对应系统的压缩包，完整解压。无需下载 Source code。

- **FrameSnap-Windows.zip** 适用于 Windows 10 / 11，需 .NET Framework 4.8。双击 `install.cmd` 安装到当前用户，或直接运行 `FrameSnap.exe`。使用 Ctrl + Shift + A 截图，Ctrl + Shift + G 开始或停止录制。
- **FrameSnap-macOS.zip** 适用于 macOS 14 及以上的 Apple 芯片和 Intel Mac。将 `FrameSnap.app` 拖入“应用程序”，打开并授予屏幕录制权限，退出后重开。使用 ⌥⇧A 截图，⌥⇧G 开始或停止录制。

两个版本都会把文件保存在“图片”下的 FrameSnap 目录，并复制到剪贴板。GIF 最长 20 秒。如果粘贴后只显示静态图片，可直接发送原始 GIF 文件。

更新前请先从菜单栏或托盘退出旧版。Mac 包使用临时签名，未通过 Apple 公证。Windows 包未签名。系统可能提示未知开发者，请核实来源并对照 SHA256SUMS.txt 校验文件。

[使用说明与常见问题](https://github.com/lwyMia/FrameSnap#readme) · [反馈问题](https://github.com/lwyMia/FrameSnap/issues)

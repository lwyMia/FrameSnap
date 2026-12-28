# 帧取 FrameSnap

用快捷键框选屏幕，截取 PNG 或录制 GIF。完成后自动保存并复制到剪贴板。常驻 Mac 菜单栏或 Windows 托盘，无需账号，不录音。

| 系统 | 下载最新版 | 安装方法 |
| --- | --- | --- |
| Windows 10 / 11 · .NET Framework 4.8 | [FrameSnap-Windows.zip](https://github.com/lwyMia/FrameSnap/releases/latest/download/FrameSnap-Windows.zip) | 完整解压，双击 `install.cmd` 安装，或直接运行 `FrameSnap.exe` |
| macOS 14 及以上 · Apple 芯片 / Intel | [FrameSnap-macOS.zip](https://github.com/lwyMia/FrameSnap/releases/latest/download/FrameSnap-macOS.zip) | 解压，将 `FrameSnap.app` 拖入“应用程序”，打开后允许屏幕录制 |

[所有版本](https://github.com/lwyMia/FrameSnap/releases) · [校验值](https://github.com/lwyMia/FrameSnap/releases/latest/download/SHA256SUMS.txt) · [Windows 详细说明](Windows/README.md) · [反馈问题](https://github.com/lwyMia/FrameSnap/issues)

<p align="center"><img src="docs/macos.png" width="414" alt="帧取 macOS 主窗口，可选择区域截图或录制 GIF，切换鼠标显示和更改保存位置"></p>

## 快速上手

| 操作 | macOS | Windows |
| --- | --- | --- |
| 框选截图 | ⌥ Option + ⇧ Shift + A | Ctrl + Shift + A |
| 开始或停止录制 GIF | ⌥ Option + ⇧ Shift + G | Ctrl + Shift + G |
| 取消框选 | Esc 或右键 | Esc 或右键 |
| 粘贴 | ⌘ Command + V | Ctrl + V |

- **截图**　拖动选中一块屏幕区域，松开鼠标即可保存原始分辨率的 PNG。
- **录制**　框选后等待红框和计时出现，再操作屏幕。点击停止按钮或再次按录制快捷键。等复制成功后再粘贴。
- **查找文件**　默认保存在“图片”下的 FrameSnap 文件夹。可以在主窗口更改目录。部分聊天软件会把粘贴的 GIF 转成静态图，这时点“查看”，直接发送原文件。
- **退出**　关闭窗口后仍可使用快捷键。点菜单栏或托盘图标重新打开，右键选择退出。快捷键冲突时可用窗口按钮。

一次只能框选一台显示器内的区域。GIF 可选是否显示鼠标，最长 20 秒，目标每秒 10 帧，长边最多 960 像素。Mac 的压缩帧缓存达到 96 MiB 时可能提前结束。受保护内容可能显示为黑屏。

## 安装与更新

请从本仓库的 Releases 下载。Mac 版采用临时签名，未通过 Apple 公证。Windows 版未签名。系统可能提示无法验证开发者。请核实文件来源，参阅 [Apple 的说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)，受管理设备请遵循管理员要求。

在下载目录运行以下命令，把输出与同一版本的 `SHA256SUMS.txt` 比对。

- Windows PowerShell　`Get-FileHash .\FrameSnap-Windows.zip -Algorithm SHA256`
- Mac 终端　`shasum -a 256 FrameSnap-macOS.zip`

**Mac 首次授权**　在“系统设置 → 隐私与安全性 → 屏幕录制（或录屏与系统录音）”中允许 FrameSnap，从菜单栏彻底退出后重开。如果更新后仍提示权限不足，请在该设置中移除旧的 FrameSnap 条目，重新添加“应用程序”里的当前版本，再退出重开。

**更新**　先结束录制并退出旧版。Mac 替换应用，Windows 重新运行新版安装脚本或使用新解压的程序。应用设置和截图与程序分开保存。

## 隐私

帧取在本机处理画面，无需登录，不上传截图、录屏或使用统计。Windows 框选时在内存中临时冻结桌面，完成后仅保存选区。文件和剪贴板可能被系统同步服务、剪贴板管理器或目标应用读取。详见[隐私说明](PRIVACY.md)。

## 开发与反馈

请参阅[源码构建、测试和发布流程](CONTRIBUTING.md)。提交问题时请注明系统版本、帧取版本和复现步骤。请勿上传包含私人信息的截图。

[MIT License](LICENSE) · Copyright © 2026 lwyMia

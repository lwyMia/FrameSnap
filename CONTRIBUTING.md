# 开发与发布

## 本地构建

首次获取源码可执行 `git clone https://github.com/lwyMia/FrameSnap.git`，然后进入 FrameSnap 目录。

| 平台 | 环境 | 构建并测试 | 安装 | 从干净的 main 更新 |
| --- | --- | --- | --- | --- |
| Mac | macOS 14+，Swift 和 macOS 14+ SDK | `bash build.command` | `bash install.command` | `bash update.command` |
| Windows | Windows 10 / 11，.NET Framework 4.8，Windows PowerShell | `Windows\build.cmd` | `Windows\install.cmd` | `Windows\update.cmd` |

安装或更新前请先从菜单栏或托盘退出。Mac 缺少命令行工具时可运行 `xcode-select --install`。Mac 默认按本机架构构建至 dist，安装至 /Applications 或 ~/Applications，替换前保留旧版备份。Windows 在 Windows\bin 生成可执行文件，详见 [Windows 指南](Windows/README.md)。

## 测试和贡献

自动测试使用合成图像，涵盖 PNG 解码、GIF 帧数、时长、循环、剪贴板格式、选区坐标和缩放。Windows CI 还验证窗口创建、首次安装和升级备份。提交界面或录屏改动前，请在目标系统上实际框选、取消、停止、粘贴和播放，检查缩放与多显示器。不要提交真实录屏或本机配置。

欢迎通过 Pull Request 提交改动。请写明变更原因、测试环境、实际结果和未验证的平台。提交普通功能改动时不用更新 VERSION。

## 维护者发布

1. 同步修改 Info.plist 的版本与构建号、两个平台的窗口标题、Windows 程序集版本和清单。更新 Windows 说明和 RELEASE.md。
2. 在 Mac 上执行 `bash Tools/package-macos.sh`，验证双架构压缩包。确认 Windows 测试通过。
3. 将 VERSION 更新为与两端一致的三段版本号，例如 `1.1.0`。合入主仓库 main 会启动 FrameSnap Release。若本次构建失败，修复后也可以在 main 手动运行该工作流。
4. 工作流检查两端版本、测试、打包、生成 SHA-256 清单，再创建对应的 v 版本标签与 Release，重新下载两个文件校验。不会替换已发布的同名版本。发布后检查 README 的两个下载链接。

公开构建不使用个人证书或长期访问令牌。仅发布任务获得仓库内容写权限。

## 1.1.0 验收清单

将带有 VERSION 变更的更新推入原仓库 feature/framesnap-1.1.0 分支时，Release 工作流会构建两个系统并生成测试包。仅 main 允许执行 publish。直接合并包含 VERSION 变更的提交到 main 会触发正式发布。

- 在 Mac 和 Windows 上分别启动旧配置，确认保存路径和鼠标选项保留。分别测试快捷键录入、重复、禁用、恢复、重启。让另一应用占用测试键，确认原快捷键仍可用。
- 复制一段无敏感内容的文本，框选后画图并取消，确认没有新文件，剪贴板未变。打开快速模式，确认松手后只有一份 PNG。
- 标准模式覆盖正反向拖动、边角缩放、移动选区、中文多行文字移动与重编、序号、撤销重做、遮挡和马赛克重叠。检查粘贴结果和文件一致，没有工具栏、选框或未遮挡原图。
- 在 Retina、Windows 150% 缩放和左侧副屏验证导出尺寸和坐标。检查新 GIF 快捷键、托盘停止、播放及粘贴。

## 1.2.0 GIF 分享验收

- 用纯色静止画面、移动窗口及持续滚动画面分别测试原件、1 / 5 / 10 MB。解码分享文件，核对帧数、总时长、循环、局部更新和体积。测试 20 fps 以及保存路径冲突，确认原件不被删除或覆盖。
- 主窗口预览后分别试用文件复制、动图数据、ZIP。用一个无敏感内容的样本在目标软件中区分输入预览、已发送气泡和点开播放。检查接收文件的实际格式和帧数。不要把聊天软件的自动播放作为压缩成功的标准。
- 在浏览器中打开本地文件 `Tests/clipboard.html`，对同一份分享版依次选择“复制 GIF 文件”和“双格式复制”并粘贴。每次应只有一个 GIF，比较两次的字节数、SHA-256 和动画帧数。浏览器不支持帧数检测时，另用本地解码器验证。检测页无需联网。
- 开启“分享版同时复制 GIF 数据和文件地址”后重启再录制，确认自动复制与手动双格式复制一致。关闭后应恢复仅文件模式。切换到原件模式时，仍应同时复制原件数据和原件地址。

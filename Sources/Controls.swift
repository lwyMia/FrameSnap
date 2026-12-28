import SwiftUI

struct Home: View {
    @ObservedObject var app: Controller
    @AppStorage("cursor") private var cursor = true
    @AppStorage("gifDualShare") private var dualShare = false
    @AppStorage("gifTarget") private var target = 5
    @AppStorage("gifFPS") private var fps = 10
    @AppStorage("gifEdge") private var edge = 960
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "viewfinder.circle.fill").font(.system(size: 34)).foregroundStyle(.indigo)
                Text("帧取").font(.system(size: 22, weight: .bold))
                Text("FrameSnap").foregroundStyle(.secondary)
                Spacer()
                Button { app.settingsOpen = true } label: { Image(systemName: "gearshape").font(.title3) }
                    .buttonStyle(.plain).help("快捷键和截图设置").disabled(app.busy)
                Menu {
                    Button("打开录屏权限设置", action: app.openPermissions)
                    Button("在访达中显示当前应用") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                    Divider()
                    Button("退出帧取", action: app.quit)
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize().help("权限和退出")
                Button(action: app.openFolder) { Image(systemName: "folder").font(.title3) }
                    .buttonStyle(.plain).help("打开保存位置")
            }
            HStack(spacing: 12) {
                CaptureButton(gif: false, shortcut: app.shortcut(1)) { app.start(false) }
                CaptureButton(gif: true, shortcut: app.shortcut(2)) { app.start(true) }
            }.disabled(app.busy)
            HStack {
                Toggle("GIF 显示鼠标", isOn: $cursor).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Text("\(fps) 帧/秒 · \(edge) px · 最长 20 秒").foregroundStyle(.secondary)
            }
            Picker("GIF 分享", selection:$target) {
                Text("微信 · 1 MB").tag(1)
                Text("微信 · 5 MB").tag(5)
                Text("微信 · 10 MB").tag(10)
                Text("原件").tag(0)
            }.pickerStyle(.menu).disabled(app.busy)
            .help("分享模式会保留原件，另存压缩版。原件模式始终复制动图数据和文件地址。")
            Toggle("分享版同时复制 GIF 数据和文件地址", isOn: $dualShare)
                .toggleStyle(.checkbox).disabled(app.busy || target == 0)
                .help("关闭时只复制文件，适合微信。开启后部分应用可能只显示静态缩略图。")
            Divider()
            HStack(spacing: 10) {
                Image(systemName: app.last == nil ? "info.circle" : "checkmark.circle.fill")
                    .foregroundStyle(app.last == nil ? Color.secondary : Color.green)
                Text(app.message).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                if let url = app.last {
                    if let result = app.gifResult {
                        Button("预览") { app.previewGIF() }
                        Menu("复制") {
                            Button("复制 GIF 文件") { app.copyFile(url, fileOnly:true) }
                            Button("双格式复制（GIF 数据和文件地址）") { app.copyFile(url) }
                            Button("复制 ZIP（需解压）") { app.copyArchive(url) }
                            Button("复制原件") { app.copyFile(result.original) }
                            Divider()
                            Button("在访达中查看原件") { NSWorkspace.shared.activateFileViewerSelecting([result.original]) }
                        }.fixedSize().disabled(app.busy)
                    } else {
                        Button("复制") { app.copyFile(url) }
                    }
                    Button("查看") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }.frame(minHeight: 34)
            HStack {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text(app.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Spacer()
                Button("更改位置", action: app.changeFolder).buttonStyle(.link).disabled(app.busy)
            }.font(.callout)
        }.padding(20).frame(width: 414)
        .sheet(isPresented: $app.settingsOpen) { ShortcutSettings(app: app) }
    }
}

struct CaptureButton: View {
    let gif: Bool
    let shortcut: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let tint = gif ? Color.orange : Color.indigo
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: gif ? "record.circle" : "camera.viewfinder")
                        .font(.system(size: 24, weight: .medium)).foregroundStyle(tint)
                    Spacer()
                    Text(shortcut).font(.system(size: 12, weight: .medium, design: .rounded))
                        .padding(.vertical, 3).padding(.horizontal, 6)
                        .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 5))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(gif ? "录制 GIF" : "区域截图").font(.system(size: 17, weight: .semibold))
                    Text(gif ? "停止后保存并复制 GIF" : "保存 PNG 并复制").font(.callout).foregroundStyle(.secondary)
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(hover ? 0.18 : 0.09), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(tint.opacity(hover ? 0.7 : 0.22)))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

struct StopBar: View {
    @ObservedObject var app: Controller
    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(.red).frame(width: 9, height: 9)
            Text(String(format: "00:%02d", app.seconds)).monospacedDigit()
            Button(action: app.stop) { Label("停止", systemImage: "stop.fill") }
                .buttonStyle(.borderedProminent).tint(.red)
        }.padding(.horizontal, 12).frame(height: 44).background(.regularMaterial, in: Capsule())
    }
}

import SwiftUI
import Carbon.HIToolbox

final class HotKeys {
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    let action: (UInt32) -> Void
    init(_ action: @escaping (UInt32) -> Void) { self.action = action }
    func register() -> Set<UInt32> {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == 0x46534E50 else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKeys>.fromOpaque(data).takeUnretainedValue().action(key.id)
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return [] }
        var registered = Set<UInt32>()
        for (i, key) in [kVK_ANSI_A, kVK_ANSI_G].enumerated() {
            let id = EventHotKeyID(signature: 0x46534E50, id: UInt32(i + 1))
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(key), UInt32(shiftKey | optionKey), id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref); registered.insert(id.id)
            }
        }
        return registered
    }
    deinit {
        for ref in refs { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}

struct Home: View {
    @ObservedObject var app: Controller
    @AppStorage("cursor") private var cursor = true
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "viewfinder.circle.fill").font(.system(size: 34)).foregroundStyle(.indigo)
                Text("帧取").font(.system(size: 22, weight: .bold))
                Text("FrameSnap").foregroundStyle(.secondary)
                Spacer()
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
                Text("10 帧/秒 · 最长 20 秒").foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing: 10) {
                Image(systemName: app.last == nil ? "info.circle" : "checkmark.circle.fill")
                    .foregroundStyle(app.last == nil ? Color.secondary : Color.green)
                Text(app.message).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                if let url = app.last {
                    Button("复制") { app.copyFile(url) }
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

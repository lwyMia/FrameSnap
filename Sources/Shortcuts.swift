import SwiftUI
import Carbon.HIToolbox

struct BindingKey: Codable, Equatable {
    let code: UInt32
    let flags: UInt32
    let name: String

    static let defaults = [
        BindingKey(code: UInt32(kVK_ANSI_A), flags: UInt32(shiftKey | optionKey), name: "A"),
        BindingKey(code: UInt32(kVK_ANSI_G), flags: UInt32(shiftKey | optionKey), name: "G")
    ]
    static let off = BindingKey(code: 0, flags: 0, name: "")
    var title: String {
        guard flags != 0 else { return "已禁用" }
        var text = ""
        if flags & UInt32(controlKey) != 0 { text += "⌃" }
        if flags & UInt32(optionKey) != 0 { text += "⌥" }
        if flags & UInt32(shiftKey) != 0 { text += "⇧" }
        if flags & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + name
    }
    static func read(_ event: NSEvent) -> BindingKey? {
        let m = event.modifierFlags
        var mask: UInt32 = 0
        if m.contains(.control) { mask |= UInt32(controlKey) }
        if m.contains(.option) { mask |= UInt32(optionKey) }
        if m.contains(.command) { mask |= UInt32(cmdKey) }
        guard mask != 0, let name = event.characters(byApplyingModifiers: [])?.uppercased(),
              name.count == 1, let c = name.first, c.isASCII, c.isLetter || c.isNumber else { return nil }
        if m.contains(.shift) { mask |= UInt32(shiftKey) }
        return BindingKey(code: UInt32(event.keyCode), flags: mask, name: name)
    }
    static func load() -> [BindingKey] {
        if let data = UserDefaults.standard.data(forKey: "hotkeys"),
           let keys = try? JSONDecoder().decode([BindingKey].self, from: data), keys.count == 2 {
            return keys
        }
        return defaults
    }
}

final class HotKeys {
    private var refs = [UInt32: EventHotKeyRef]()
    private var handler: EventHandlerRef?
    let action: (UInt32) -> Void
    init(_ action: @escaping (UInt32) -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == 0x46534E50 else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKeys>.fromOpaque(data).takeUnretainedValue().action(key.id)
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func replace(_ index: Int, with key: BindingKey) -> Bool {
        let live = UInt32(index + 1)
        let old = refs[live] == nil ? live + 2 : live
        let next = old == live ? live + 2 : live
        if key.flags != 0 {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x46534E50, id: next)
            guard handler != nil,
                  RegisterEventHotKey(key.code, key.flags, id, GetApplicationEventTarget(), 0, &ref) == noErr,
                  let ref else { return false }
            refs[next] = ref
        }
        if let previous = refs.removeValue(forKey: old) { UnregisterEventHotKey(previous) }
        return true
    }
    func currentIndex(_ token: UInt32) -> Int? {
        refs[token] == nil ? nil : Int((token - 1) % 2)
    }
    deinit {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}

struct ShortcutSettings: View {
    @ObservedObject var app: Controller
    @AppStorage("quickPNG") private var quick = false
    @AppStorage("gifFPS") private var fps = 10
    @AppStorage("gifEdge") private var edge = 960
    @State private var monitor: Any?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("全局快捷键").font(.title2.bold())
            ForEach(0..<2, id: \.self) { i in
                HStack {
                    Text(i == 0 ? "区域截图" : "录制 GIF").frame(width: 68, alignment: .leading)
                    Button {
                        app.listening = i
                        app.keyHint = "按新组合键，Esc 放弃"
                    } label: {
                        Text(app.listening == i ? "请按组合键…" : app.bindings[i].title).frame(width: 106)
                    }
                    Button("禁用") { app.bind(i, .off) }
                    Button("恢复默认") { app.bind(i, BindingKey.defaults[i]) }
                }
            }
            Text(app.keyHint).font(.callout).foregroundStyle(.secondary)
            Divider()
            Toggle("快速截图，松开后直接保存并复制", isOn: $quick)
            Text("标准模式下按 Return 或双击选区完成，Esc 取消。").font(.callout)
            Divider()
            Text("GIF 录制").font(.headline)
            Picker("目标帧率", selection:$fps) {
                ForEach([5,10,15,20],id:\.self) { Text("\($0) fps").tag($0) }
            }.pickerStyle(.segmented)
            Picker("最长边", selection:$edge) {
                ForEach([480,720,960],id:\.self) { Text("\($0) px").tag($0) }
            }.pickerStyle(.segmented)
            Text("主窗口可设置分享版大小。原件保留录制分辨率。").font(.callout)
            HStack { Spacer(); Button("完成") { app.settingsOpen = false } }
        }
        .padding(22).frame(width: 430)
        .onAppear {
            app.keyHint = "点击组合键即可修改，设置立即生效。"
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard let i = app.listening else { return event }
                if event.keyCode == 53 { app.listening = nil; app.keyHint = "已取消修改" }
                else if let key = BindingKey.read(event) { app.bind(i, key) }
                else { app.keyHint = "请按 ⌘、⌥ 或 ⌃ 加字母或数字，可加 ⇧。" }
                return nil
            }
        }.task(id: app.listening) {
            guard app.listening != nil else { return }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled && app.listening != nil {
                app.listening = nil
                app.keyHint = "未收到组合键，可能被其他应用拦截。原设置未变。"
            }
        }.onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            app.listening = nil
        }
    }
}

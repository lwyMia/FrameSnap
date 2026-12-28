import AppKit
import SwiftUI

@MainActor
final class Controller: NSObject, ObservableObject, NSApplicationDelegate {
    @Published var busy = false
    @Published var seconds = 0
    @Published var last: URL?
    @Published var gifResult: GIFResult?
    private var preview: NSPanel?
    @Published var message = "关闭窗口后，可从菜单栏或快捷键继续使用。"
    @Published var folder = UserDefaults.standard.url(forKey: "folder") ??
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("FrameSnap")
    private var status: NSStatusItem!
    private var home: NSWindow!
    private var keys: HotKeys!
    @Published var bindings = BindingKey.load()
    @Published var unavailable = Set<Int>()
    @Published var settingsOpen = false
    @Published var listening: Int?
    @Published var keyHint = ""
    private var editor: AnnotationView?
    private let selection = Selection()
    private var bar: NSPanel?
    private var outline: NSPanel?
    private var timer: Timer?
    private var resetStatus: DispatchWorkItem?
    private var recording: Recorder?
    private var output: URL?
    private var restoreWindow = false
    private var previousApp: NSRunningApplication?
    private var choosingFolder = false
    private var smoke = CommandLine.arguments.contains("--smoke-test")

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["cursor": true])
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.target = self
        status.button?.action = #selector(statusClick)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        setStatus()
        keys = HotKeys { [weak self] key in
            DispatchQueue.main.async {
                guard let self, let i = self.keys.currentIndex(key) else { return }
                if self.settingsOpen {
                    if let target = self.listening { self.bind(target, self.bindings[i]) }
                } else if i == 1 && self.recording != nil { self.stop() }
                else { self.start(i == 1) }
            }
        }
        if !smoke {
            for i in bindings.indices where !keys.replace(i, with: bindings[i]) { unavailable.insert(i) }
            if !unavailable.isEmpty { message = "快捷键不可用，请在设置中修改。" }
        }
        let hosting = NSHostingController(rootView: Home(app: self))
        home = NSWindow(contentViewController: hosting)
        home.title = "帧取 · FrameSnap 1.2.0"
        home.styleMask = [.titled, .closable]
        home.isReleasedWhenClosed = false
        home.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        home.setContentSize(hosting.view.fittingSize)
        home.center()
        if smoke {
            let size = home.contentView!.fittingSize
            precondition(size.width > 300 && size.height > 200)
            print("Home layout OK: \(size)")
            NSApp.terminate(nil)
        } else { show() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(); return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if busy {
            if recording != nil { stop() }
            else if !selection.windows.isEmpty { selection.finish(nil) }
            else { editor?.finish(false) }
            return .terminateCancel
        }
        return .terminateNow
    }
    func applicationDidResignActive(_ notification: Notification) {
        if !selection.windows.isEmpty { selection.finish(nil) }
    }
    func shortcut(_ id: UInt32) -> String {
        let i = Int(id) - 1
        return unavailable.contains(i) ? "不可用" : bindings[i].title
    }
    func bind(_ i: Int, _ key: BindingKey) {
        listening = nil
        if key.flags != 0 && key.code == bindings[1-i].code && key.flags == bindings[1-i].flags {
            keyHint = "与另一项快捷键重复，请换一组。"; return
        }
        if bindings[i] == key && !unavailable.contains(i) { keyHint = "设置未变"; return }
        guard keys.replace(i, with: key) else {
            keyHint = "组合键已被占用或系统保留，原设置未变。"; return
        }
        unavailable.remove(i)
        bindings[i] = key
        UserDefaults.standard.set(try? JSONEncoder().encode(bindings), forKey: "hotkeys")
        keyHint = "已更新 " + key.title
        message = unavailable.isEmpty ? "快捷键设置已更新" : "仍有快捷键不可用，请在设置中修改。"
    }
    private func setStatus(_ title: String = "") {
        resetStatus?.cancel()
        resetStatus = nil
        status.button?.image = NSImage(systemSymbolName: title.isEmpty ? "camera.viewfinder" : "stop.circle.fill",
                                       accessibilityDescription: "帧取")
        status.button?.title = title
        status.button?.toolTip = title.isEmpty ? "帧取 · 左键打开，右键更多" : "录制时点击停止"
    }
    @objc private func statusClick() {
        if recording != nil { stop(); return }
        if editor != nil { NSApp.activate(ignoringOtherApps: true); show(); return }
        guard !busy else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            for (title, action) in [("区域截图    " + shortcut(1), #selector(png)),
                                     ("录制 GIF    " + shortcut(2), #selector(gif)),
                                     ("打开保存位置", #selector(openFolder)),
                                     ("退出帧取", #selector(quit))] {
                menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
            }
            if let button = status.button { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button) }
        } else { show() }
    }
    @objc private func png() { start(false) }
    @objc private func gif() { start(true) }
    @objc func quit() { NSApp.terminate(nil) }
    func show() {
        if let editor { editor.window?.makeKeyAndOrderFront(nil); return }
        guard !busy else { return }
        if let current = NSWorkspace.shared.frontmostApplication, current.processIdentifier != getpid() {
            previousApp = current
        }
        NSApp.activate(ignoringOtherApps: true)
        home.makeKeyAndOrderFront(nil)
    }
    @objc func openFolder() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } catch { fail(error) }
    }
    func changeFolder() {
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        dialog.canCreateDirectories = true
        dialog.prompt = "保存到此处"
        choosingFolder = true
        defer { choosingFolder = false }
        if dialog.runModal() == .OK, let url = dialog.url {
            folder = url
            UserDefaults.standard.set(url, forKey: "folder")
        }
    }
    private func publishGIF(_ result: GIFResult, reason: String?) {
        gifResult = result
        let fileOnly = result.fileOnly(dualShare: UserDefaults.standard.bool(forKey: "gifDualShare"))
        let copied = GIFPasteboard.write(result.file, fileOnly: fileOnly)
        last = result.file
        busy = false
        let note = reason.map { $0 + " · " } ?? ""
        message = note + result.summary + (copied ? (fileOnly ? " · 已复制文件" : " · 已双格式复制") : " · 复制失败")
        if result.isSharing && result.share == nil { show() }
        setStatus()
        guard copied else { show(); return }
        // Keep the target app focused so Command-V works as soon as export finishes.
        status.button?.title = " GIF 已复制 ✓"
        let reset = DispatchWorkItem { [weak self] in self?.setStatus() }
        resetStatus = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }
    func copyArchive(_ url: URL) {
        do {
            let archive = try GIFPasteboard.archive(url)
            let board = NSPasteboard.general
            board.clearContents()
            message = board.writeObjects([archive as NSURL]) ? "已复制 ZIP，解压后播放" : "ZIP 已保存，复制失败"
        } catch { message = "打包失败，请检查原件和保存位置" }
    }
    func previewGIF() {
        guard let result = gifResult,
              let image = NSImage(contentsOf:result.file),
              let source = CGImageSourceCreateWithURL(result.file as CFURL,nil)
        else { message = "无法打开动图"; return }
        let count = CGImageSourceGetCount(source)
        var seconds = 0.0
        for i in 0..<count {
            let p = CGImageSourceCopyPropertiesAtIndex(source,i,nil) as? [String:Any]
            let gif = p?[kCGImagePropertyGIFDictionary as String] as? [String:Any]
            seconds += gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double
                ?? gif?[kCGImagePropertyGIFDelayTime as String] as? Double ?? 0
        }
        let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:640,height:400),
                            styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        let view = NSImageView(frame:NSRect(x:0,y:0,width:640,height:400))
        view.imageScaling = .scaleProportionallyDown
        view.animates = true
        view.image = image
        panel.contentView = view
        panel.title = result.summary + String(format:" · %d 帧 · %.2f 秒",count,seconds)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        preview?.close()
        preview = panel
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }
    func copyFile(_ url: URL, fileOnly: Bool = false) {
        if url.pathExtension.lowercased() == "gif" {
            message = GIFPasteboard.write(url, fileOnly:fileOnly) ? (fileOnly ? "已复制 GIF 文件" : "已复制 GIF 数据和文件地址") : "复制失败，请检查原文件"
            return
        }
        do {
            let data = try Data(contentsOf: url)
            let pb = NSPasteboard.general
            pb.clearContents()
            let ok = pb.setData(data, forType: .png)
            message = ok ? "已复制到剪贴板" : "复制失败，文件已保存"
        } catch { fail(error) }
    }
    func openPermissions() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }
    private func permissionHelp() {
        busy = false
        last = nil
        setStatus()
        message = "需要屏幕录制权限。授权后请退出并重新打开。"
        show()
        let alert = NSAlert()
        alert.messageText = "macOS 未允许帧取读取屏幕"
        alert.informativeText = "截图和 GIF 都需要屏幕录制权限。请在“隐私与安全性 → 录屏与系统录音”中开启 FrameSnap，再退出并重新打开。\n\n如果开关已经打开，请移除旧的 FrameSnap 条目，点“＋”重新添加当前应用。帧取不录音。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "在访达中显示应用")
        alert.addButton(withTitle: "稍后")
        switch alert.runModal() {
        case .alertFirstButtonReturn: openPermissions()
        case .alertSecondButtonReturn: NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        default: break
        }
    }
    func start(_ gif: Bool) {
        guard !busy, !choosingFolder, !settingsOpen else { return }
        setStatus()
        busy = true
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { permissionHelp(); return }
        preview?.close(); preview = nil
        restoreWindow = home.isVisible
        if let current = NSWorkspace.shared.frontmostApplication, current.processIdentifier != getpid() {
            previousApp = current
        }
        home.orderOut(nil)
        selection.start(gif: gif) { [weak self] region in
            guard let self else { return }
            self.previousApp?.activate(options: [])
            guard let region else {
                self.busy = false
                if self.restoreWindow { self.show() }
                return
            }
            self.last = nil; self.gifResult = nil
            self.message = gif ? "准备录制…" : "正在截图…"
            Task { await self.capture(region, gif: gif) }
        }
    }
    private func capture(_ region: Region, gif: Bool) async {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let date = DateFormatter()
            date.locale = Locale(identifier: "en_US_POSIX")
            date.dateFormat = "yyyyMMdd-HHmmss-SSS"
            let url = folder.appendingPathComponent("FrameSnap-\(date.string(from: Date())).\(gif ? "gif" : "png")")
            let edit = !gif && !UserDefaults.standard.bool(forKey: "quickPNG")
            var target = region
            if edit {
                // Keep the monitor in memory only so a crop may grow after selection.
                target = Region(displayID: region.displayID, frame: region.screen, screen: region.screen, scale: region.scale)
            }
            let options = GIFOptions()
            let source = try await CaptureSource.make(target, gif: gif, cursor: UserDefaults.standard.bool(forKey: "cursor"), options: options)
            if gif {
                let recorder = Recorder(options: options)
                recorder.onStop = { [weak self, weak recorder] reason in
                    guard let self, let recorder, self.recording === recorder else { return }
                    self.endRecording(reason)
                }
                try await recorder.begin(source)
                recording = recorder
                output = url
                displayStopBar(region)
            } else {
                let data: Data
                if edit {
                    let image = try await source.snapshot()
                    let view = AnnotationView(image: image, region: region)
                    editor = view
                    let result: CGImage? = try await withCheckedThrowingContinuation { continuation in
                        view.open(on: region.screen) { [weak self] outcome in
                            self?.editor = nil
                            continuation.resume(with: outcome)
                        }
                    }
                    previousApp?.activate(options: [])
                    guard let result else {
                        busy = false
                        message = "已取消，未保存或复制"
                        if restoreWindow { show() }
                        return
                    }
                    data = try pngData(result)
                    try data.write(to: url, options: .withoutOverwriting)
                } else {
                    data = try await source.savePNG(to: url)
                }
                NSPasteboard.general.clearContents()
                let copied = NSPasteboard.general.setData(data, forType: .png)
                last = url
                message = copied ? "截图已保存并复制" : "截图已保存，复制失败"
                busy = false
                if restoreWindow { show() }
                else {
                    status.button?.title = " ✓"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if !self.busy { self.setStatus() } }
                }
            }
        } catch { fail(error) }
    }
    private func displayStopBar(_ region: Region) {
        let frame = region.frame, screen = region.screen
        let edge = NSPanel(contentRect: frame.insetBy(dx: -2, dy: -2), styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        edge.backgroundColor = .clear
        edge.isOpaque = false
        edge.hasShadow = false
        edge.ignoresMouseEvents = true
        edge.contentView?.wantsLayer = true
        edge.contentView?.layer?.borderColor = NSColor.systemRed.cgColor
        edge.contentView?.layer?.borderWidth = 2
        edge.level = .floating
        edge.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        edge.hidesOnDeactivate = false
        edge.orderFrontRegardless()
        outline = edge
        seconds = 0
        let view = NSHostingView(rootView: StopBar(app: self))
        let size = view.fittingSize
        let x = min(screen.maxX - size.width - 10, max(screen.minX + 10, frame.maxX - size.width))
        let y = frame.minY > screen.minY + size.height + 70 ? frame.minY - size.height - 8 :
            min(screen.maxY - size.height - 42, frame.maxY + 8)
        let panel = NSPanel(contentRect: NSRect(origin: NSPoint(x: x,y: y), size: size),
                            styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.contentView = view
        panel.isMovableByWindowBackground = true
        panel.orderFrontRegardless()
        bar = panel
        let start = ProcessInfo.processInfo.systemUptime
        setStatus(" 00:00")
        let tick = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.recording != nil else { return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                if elapsed >= GIFFrames.maxTime { self.stop(); return }
                self.seconds = Int(elapsed)
                self.status.button?.title = String(format: " 00:%02d", self.seconds)
            }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }
    func stop() { endRecording(nil) }
    private func endRecording(_ reason: String?) {
        guard let recorder = recording, let url = output else { return }
        recording = nil
        output = nil
        timer?.invalidate(); timer = nil
        bar?.orderOut(nil); bar = nil
        outline?.orderOut(nil); outline = nil
        setStatus(" 保存中…")
        Task {
            do {
                let result = try await recorder.finish(url: url)
                publishGIF(result, reason: reason)
            } catch { fail(error) }
        }
    }
    private func fail(_ error: Error) {
        if CapturePermission.denied(error) { permissionHelp(); return }
        busy = false
        last = nil
        setStatus()
        message = "操作失败，请检查权限和保存位置。"
        show()
        let alert = NSAlert(error: error)
        alert.runModal()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let controller = Controller()
    app.setActivationPolicy(.accessory)
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
}

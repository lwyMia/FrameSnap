import AppKit

final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class Selection {
    var windows = [NSPanel]()
    var completed: ((Region?) -> Void)?
    private var monitor: Any?
    func start(gif: Bool, then: @escaping (Region?) -> Void) {
        completed = then
        let location = NSEvent.mouseLocation
        var active: NSPanel?
        for screen in NSScreen.screens {
            let win = CapturePanel(contentRect: screen.frame, styleMask: .borderless,
                                   backing: .buffered, defer: false)
            win.setFrame(screen.frame, display: false)
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.level = .screenSaver
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            win.isReleasedWhenClosed = false
            win.hidesOnDeactivate = false
            let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.gif = gif
            view.screen = screen
            view.completion = { [weak self] region in self?.finish(region) }
            win.contentView = view
            win.acceptsMouseMovedEvents = true
            windows.append(win)
            win.orderFrontRegardless()
            if screen.frame.contains(location) { active = win }
        }
        NSApp.activate(ignoringOtherApps: true)
        (active ?? windows.first)?.makeKeyAndOrderFront(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.finish(nil); return nil }
            return event
        }
        if windows.isEmpty { finish(nil) }
    }
    func finish(_ region: Region?) {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        let callback = completed
        completed = nil
        callback?(region)
    }
}

final class SelectionView: NSView {
    var gif = false
    var screen: NSScreen!
    var completion: ((Region?) -> Void)?
    private var start: NSPoint?
    private var box = NSRect.zero
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        box = .zero
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let p = start else { return }
        let q = convert(event.locationInWindow, from: nil)
        box = NSRect(x: min(p.x,q.x), y: min(p.y,q.y), width: abs(q.x-p.x),
                     height: abs(q.y-p.y)).integral.intersection(bounds)
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) { completion?(nil) }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        start = nil
        guard box.width >= 8, box.height >= 8,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            box = .zero; needsDisplay = true; return
        }
        completion?(Region(displayID: id.uint32Value,
                           frame: box.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY),
                           screen: screen.frame, scale: screen.backingScaleFactor))
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.33).setFill()
        bounds.fill(using: .copy)
        let hasSelection = !box.isEmpty
        if hasSelection {
            NSColor.clear.setFill()
            box.fill(using: .copy)
            NSColor.white.setStroke()
            let line = NSBezierPath(rect: box.insetBy(dx: -1, dy: -1))
            line.lineWidth = 2
            line.stroke()
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white]
        let msg: NSString
        if hasSelection {
            let r = Region(displayID: 0, frame: box, screen: bounds, scale: screen.backingScaleFactor)
            let (w,h) = r.dimensions(gif: gif, edge: GIFOptions().edge)
            let action = UserDefaults.standard.bool(forKey: "quickPNG") ? "松开保存并复制" : "松开编辑"
            msg = "\(w) × \(h) px   ·   \(gif ? "松开开始录制" : action)" as NSString
        } else {
            msg = "\(gif ? "录制 GIF" : "截取 PNG")    拖动框选区域    ·    Esc 取消" as NSString
        }
        let size = msg.size(withAttributes: attrs)
        let x = hasSelection ? min(max(12,box.midX - size.width/2), bounds.width - size.width - 12) : bounds.midX - size.width/2
        let y = hasSelection ? (box.minY > 55 ? box.minY - 34 : min(box.maxY + 16, bounds.height - 40)) : bounds.maxY - 98
        let label = NSRect(x: x, y: y, width: size.width, height: size.height)
        NSColor(white: 0.08, alpha: 0.94).setFill()
        NSBezierPath(roundedRect: label.insetBy(dx: -14, dy: -8), xRadius: 11, yRadius: 11).fill()
        msg.draw(in: label, withAttributes: attrs)
    }
}

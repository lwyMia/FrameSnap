import AppKit

@MainActor
final class AnnotationView: NSView {
    private let image: CGImage
    private let scale: CGFloat
    private var crop: CGRect
    private var drawing = Drawing()
    private var panel: CapturePanel?
    private var resolved: ((Result<CGImage?,Error>) -> Void)?
    private let strip = NSStackView()
    private var buttons = [NSButton]()
    private var tool = MarkTool.crop
    private var weight: CGFloat = 3
    private let colors: [NSColor] = [.systemRed,.systemBlue,.systemGreen,.systemOrange,.white,.black]
    private var ink = 0
    private var pending: Mark?
    private var replace: Int?
    private var anchor: CGPoint?
    private var original = CGRect.zero
    private var edges = 0

    init(image: CGImage, region: Region) {
        self.image = image
        scale = region.scale
        crop = region.frame.offsetBy(dx:-region.screen.minX,dy:-region.screen.minY)
        super.init(frame:CGRect(origin:.zero,size:region.screen.size))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    func open(on screen: CGRect, completion: @escaping (Result<CGImage?,Error>) -> Void) {
        resolved = completion
        let win = CapturePanel(contentRect:screen,styleMask:.borderless,backing:.buffered,defer:false)
        panel = win
        win.setFrame(screen,display:false)
        win.level = .screenSaver
        win.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
        win.hidesOnDeactivate = false
        win.isReleasedWhenClosed = false
        win.contentView = self
        ink = max(0,min(colors.count-1,UserDefaults.standard.integer(forKey:"editorInk")))
        buildTools()
        NSApp.activate(ignoringOtherApps:true)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(self)
    }
    func finish(_ save: Bool) {
        guard let callback = resolved, !save || anchor == nil else { return }
        resolved = nil
        panel?.orderOut(nil); panel?.contentView = nil; panel = nil
        if !save { callback(.success(nil)); return }
        do { callback(.success(try drawing.export(image,scale:scale,crop:crop))) }
        catch { callback(.failure(error)) }
    }
    private func buildTools() {
        strip.orientation = .horizontal
        strip.spacing = 2
        strip.edgeInsets = NSEdgeInsets(top:6,left:6,bottom:6,right:6)
        strip.wantsLayer = true
        strip.layer?.cornerRadius = 9
        strip.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        let titles = MarkTool.allCases.map { $0.rawValue } + ["● 颜色","粗细 3","撤销","重做","取消","完成"]
        for (i,t) in titles.enumerated() {
            let button = NSButton(title:t,target:self,action:#selector(command(_:)))
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.tag = i
            if i == MarkTool.allCases.count { button.contentTintColor = colors[ink] }
            buttons.append(button)
        }
        for b in buttons { strip.addArrangedSubview(b) }
        if strip.fittingSize.width > bounds.width-12 {
            strip.orientation = .vertical
            for b in buttons { strip.removeArrangedSubview(b); b.removeFromSuperview() }
            strip.addArrangedSubview(NSStackView(views:Array(buttons.prefix(8))))
            strip.addArrangedSubview(NSStackView(views:Array(buttons.dropFirst(8))))
        }
        addSubview(strip)
        choose(.crop)
        positionTools()
    }
    private func choose(_ next: MarkTool) {
        tool = next
        for (i,t) in MarkTool.allCases.enumerated() {
            buttons[i].bezelColor = t == tool ? .systemIndigo : nil
        }
    }
    private func positionTools() {
        let size = strip.fittingSize
        let x = max(6,min(bounds.width-size.width-6,crop.maxX-size.width))
        var y = crop.minY-size.height-10
        if y < 6 { y = crop.maxY+10 }
        if y+size.height > bounds.height-6 { y = 10 }
        strip.frame = CGRect(origin:CGPoint(x:x,y:y),size:size)
    }
    @objc private func command(_ b: NSButton) {
        if b.tag < MarkTool.allCases.count { choose(MarkTool.allCases[b.tag]) }
        else {
            switch b.tag-MarkTool.allCases.count {
            case 0:
                ink = (ink+1)%colors.count
                UserDefaults.standard.set(ink,forKey:"editorInk")
                b.contentTintColor = colors[ink]
                b.title = ["红色","蓝色","绿色","橙色","白色","黑色"][ink]
            case 1:
                weight = weight == 3 ? 5 : weight == 5 ? 8 : weight == 8 ? 1 : 3
                b.title = "粗细 \(Int(weight))"
            case 2: drawing.history(false)
            case 3: drawing.history(true)
            case 4: finish(false); return
            default: finish(true); return
            }
        }
        panel?.makeFirstResponder(self)
        positionTools(); needsDisplay = true
    }
    private func editText(_ value: Mark, at index: Int?) {
        guard let win = panel else { return }
        let alert = NSAlert()
        alert.messageText = "文字标注"
        alert.addButton(withTitle:"确定"); alert.addButton(withTitle:"取消")
        let body = NSView(frame:NSRect(x:0,y:0,width:360,height:155))
        let scroll = NSScrollView(frame:NSRect(x:0,y:36,width:360,height:119))
        scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
        let input = NSTextView(frame:NSRect(origin:.zero,size:scroll.contentSize))
        input.isRichText = false; input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.font = .systemFont(ofSize:16)
        input.string = value.text
        scroll.documentView = input; body.addSubview(scroll)
        let size = NSPopUpButton(frame:NSRect(x:0,y:0,width:74,height:28),pullsDown:false)
        size.addItems(withTitles:["12","16","20","24","32","48","64","96"])
        size.selectItem(withTitle:String(Int(value.size))); body.addSubview(size)
        let checks = ["粗体","斜体","下划线","底色"].enumerated().map { i,t in
            let check = NSButton(checkboxWithTitle:t,target:nil,action:nil)
            check.state = [value.bold,value.italic,value.underline,value.background][i] ? .on : .off
            check.frame = NSRect(x:80+CGFloat(i)*70,y:3,width:70,height:24)
            body.addSubview(check); return check
        }
        alert.accessoryView = body
        alert.window.initialFirstResponder = input
        alert.beginSheetModal(for:win) { [weak self] response in
            guard let self else { return }
            defer { self.panel?.makeFirstResponder(self) }
            guard response == .alertFirstButtonReturn,
                  !input.string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
            var mark = value
            mark.text = input.string
            mark.size = CGFloat(Int(size.titleOfSelectedItem ?? "") ?? 24)
            UserDefaults.standard.set(Int(mark.size),forKey:"editorFontSize")
            mark.bold = checks[0].state == .on; mark.italic = checks[1].state == .on
            mark.underline = checks[2].state == .on; mark.background = checks[3].state == .on
            self.drawing.commit(mark,replacing:index); self.needsDisplay = true
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.draw(image,in:bounds)
        let shade = NSBezierPath(rect:bounds)
        shade.append(NSBezierPath(rect:crop)); shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.42).setFill(); shade.fill()
        drawing.paint(image,scale:scale,crop:crop,pending:pending,replacing:replace)
        NSColor.white.setStroke(); NSBezierPath(rect:crop).stroke()
        if tool == .crop {
            NSColor.systemIndigo.setFill()
            for x in [crop.minX,crop.maxX] {
                for y in [crop.minY,crop.maxY] { NSRect(x:x-4,y:y-4,width:8,height:8).fill() }
            }
        }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { finish(false); return }
        guard anchor == nil else { return }
        if event.keyCode == 36 || event.keyCode == 76 { finish(true); return }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            drawing.history(event.modifierFlags.contains(.shift)); needsDisplay = true
        }
    }
    override func rightMouseDown(with event: NSEvent) { finish(false) }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        panel?.makeFirstResponder(self)
        if (tool == .text || tool == .crop) && crop.contains(p),
           let i = drawing.items.lastIndex(where: { $0.tool == .text && $0.textBox.contains(p) }) {
            if event.clickCount > 1 { editText(drawing.items[i],at:i); return }
            pending = drawing.items[i]; replace = i; anchor = p; return
        }
        if tool == .crop {
            if event.clickCount > 1 && crop.contains(p) { finish(true); return }
            original = crop; edges = 0
            if abs(p.x-crop.minX)<6 { edges |= 1 } else if abs(p.x-crop.maxX)<6 { edges |= 2 }
            if abs(p.y-crop.minY)<6 { edges |= 4 } else if abs(p.y-crop.maxY)<6 { edges |= 8 }
            if !crop.insetBy(dx:-6,dy:-6).contains(p) { edges = -1 }
            strip.isHidden = true
        } else {
            guard crop.contains(p) else { return }
            var mark = Mark(tool:tool,a:p,b:p,color:colors[ink],weight:weight)
            if tool == .text {
                let saved = UserDefaults.standard.integer(forKey:"editorFontSize")
                if (12...96).contains(saved) { mark.size = CGFloat(saved) }
                editText(mark,at:nil); return
            }
            if tool == .step {
                mark.text = String(drawing.items.filter { $0.tool == .step }.count+1)
                drawing.commit(mark); needsDisplay = true; return
            }
            pending = mark
        }
        anchor = p
    }
    override func mouseDragged(with event: NSEvent) {
        guard let a = anchor else { return }
        let p = convert(event.locationInWindow,from:nil)
        let dx = p.x-a.x, dy = p.y-a.y
        func clamp(_ q: CGPoint) -> CGPoint {
            CGPoint(x:max(crop.minX,min(q.x,crop.maxX)), y:max(crop.minY,min(q.y,crop.maxY)))
        }
        if let replace {
            let start = drawing.items[replace].a
            pending?.a = clamp(CGPoint(x:start.x+dx,y:start.y+dy))
        } else if pending != nil {
            let q = clamp(p)
            pending?.b = q
            if tool == .pen { pending?.points.append(q) }
        } else if edges < 0 {
            crop = CGRect(x:min(a.x,p.x),y:min(a.y,p.y),width:abs(dx),height:abs(dy)).integral.intersection(bounds)
        } else if edges == 0 {
            crop.origin.x = max(0,min(bounds.width-original.width,(original.minX+dx).rounded()))
            crop.origin.y = max(0,min(bounds.height-original.height,(original.minY+dy).rounded()))
        } else {
            let x = edges & 1 != 0 ? max(0,min(p.x,original.maxX-8)) : original.minX
            let y = edges & 4 != 0 ? max(0,min(p.y,original.maxY-8)) : original.minY
            let endX = edges & 2 != 0 ? min(bounds.width,max(original.minX+8,p.x)) : original.maxX
            let endY = edges & 8 != 0 ? min(bounds.height,max(original.minY+8,p.y)) : original.maxY
            crop = CGRect(x:x,y:y,width:endX-x,height:endY-y).integral
        }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard anchor != nil else { return }
        mouseDragged(with:event)
        if let pending {
            if let i = replace {
                if pending.a != drawing.items[i].a { drawing.commit(pending,replacing:i) }
            } else { drawing.commit(pending) }
        }
        pending = nil; replace = nil; anchor = nil
        if crop.width < 8 || crop.height < 8 { crop = original }
        strip.isHidden = false; positionTools(); needsDisplay = true
    }
}

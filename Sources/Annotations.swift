import AppKit

enum MarkTool: String, CaseIterable {
    case crop = "选区", box = "矩形", oval = "椭圆", arrow = "箭头", pen = "画笔"
    case text = "文字", step = "序号", mosaic = "马赛克", cover = "遮挡"
}

@MainActor
struct Mark {
    let tool: MarkTool
    var a: CGPoint
    var b: CGPoint
    var color: NSColor
    var weight: CGFloat
    var points: [CGPoint] = []
    var text = ""
    var size: CGFloat = 24
    var bold = false
    var italic = false
    var underline = false
    var background = false
    var area: CGRect {
        CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y)).integral
    }
    var attrs: [NSAttributedString.Key: Any] {
        var f = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        var result: [NSAttributedString.Key: Any] = [.font:f, .foregroundColor:color]
        if underline { result[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if background { result[.backgroundColor] = color == .white ? NSColor.black : NSColor.white }
        return result
    }
    var textBox: CGRect {
        let s = (text as NSString).size(withAttributes: attrs)
        return CGRect(x: a.x, y: a.y-s.height, width: s.width, height: s.height)
    }
    func paint(_ source: CGImage, scale: CGFloat) {
        color.setStroke(); color.setFill()
        var path = NSBezierPath()
        switch tool {
        case .crop: return
        case .box: path = NSBezierPath(rect: area)
        case .oval: path = NSBezierPath(ovalIn: area)
        case .pen:
            path.move(to: a)
            for p in points { path.line(to: p) }
            if a == b && points.count < 2 {
                NSBezierPath(ovalIn: CGRect(x:a.x-weight/2,y:a.y-weight/2,width:weight,height:weight)).fill()
            }
        case .arrow:
            path.move(to: a); path.line(to: b)
            let angle = atan2(b.y-a.y,b.x-a.x)
            for t in [angle-0.5,angle+0.5] {
                path.move(to: b)
                path.line(to: CGPoint(x:b.x-cos(t)*(8+weight*2),y:b.y-sin(t)*(8+weight*2)))
            }
        case .text:
            (text as NSString).draw(at: textBox.origin, withAttributes: attrs)
            return
        case .step:
            let r = 10+weight
            NSBezierPath(ovalIn: CGRect(x:a.x-r,y:a.y-r,width:r*2,height:r*2)).fill()
            let style: [NSAttributedString.Key:Any] = [.font:NSFont.boldSystemFont(ofSize:r),
                .foregroundColor: color == .white ? NSColor.black : NSColor.white]
            let s = (text as NSString).size(withAttributes: style)
            (text as NSString).draw(at: CGPoint(x:a.x-s.width/2,y:a.y-s.height/2),withAttributes:style)
            return
        case .cover:
            NSColor.black.setFill()
            area.fill()
            return
        case .mosaic:
            let pixels = CGRect(x:area.minX*scale,y:CGFloat(source.height)-area.maxY*scale,
                                width:area.width*scale,height:area.height*scale)
            let block = 6 + weight*2
            let w = max(1,Int(area.width/block)), h = max(1,Int(area.height/block))
            guard !area.isEmpty, let part = source.cropping(to: pixels),
                  let tiny = Drawing.context(w,h), let ctx = NSGraphicsContext.current?.cgContext else { return }
            tiny.interpolationQuality = .high
            tiny.draw(part,in:CGRect(x:0,y:0,width:w,height:h))
            guard let sample = tiny.makeImage() else { return }
            ctx.saveGState(); ctx.interpolationQuality = .none
            ctx.draw(sample,in:area); ctx.restoreGState()
            return
        }
        path.lineWidth = weight
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}

@MainActor
struct Drawing {
    private(set) var items: [Mark] = []
    private var undo: [[Mark]] = []
    private var redo: [[Mark]] = []
    mutating func commit(_ mark: Mark, replacing index: Int? = nil) {
        undo.append(items); redo.removeAll()
        if let index { items[index] = mark } else { items.append(mark) }
    }
    mutating func history(_ forward: Bool) {
        if forward, let next = redo.popLast() {
            undo.append(items); items = next
        } else if !forward, let previous = undo.popLast() {
            redo.append(items); items = previous
        }
    }
    static func context(_ width: Int,_ height: Int) -> CGContext? {
        CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    func paint(_ image: CGImage, scale: CGFloat, crop: CGRect, pending: Mark? = nil, replacing: Int? = nil) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect:crop).addClip()
        for (i,m) in items.enumerated() where i != replacing && m.tool != .cover { m.paint(image,scale:scale) }
        pending?.paint(image,scale:scale)
        for m in items where m.tool == .cover { m.paint(image,scale:scale) }
    }
    func export(_ image: CGImage, scale: CGFloat, crop: CGRect) throws -> CGImage {
        let width = Int((crop.width*scale).rounded()), height = Int((crop.height*scale).rounded())
        guard let ctx = Self.context(width,height) else { throw SnapError("无法创建标注画布。") }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:false)
        ctx.scaleBy(x:scale,y:scale)
        ctx.translateBy(x:-crop.minX,y:-crop.minY)
        ctx.draw(image,in:CGRect(x:0,y:0,width:CGFloat(image.width)/scale,height:CGFloat(image.height)/scale))
        paint(image,scale:scale,crop:crop)
        guard let output = ctx.makeImage() else { throw SnapError("导出标注失败。") }
        return output
    }
}

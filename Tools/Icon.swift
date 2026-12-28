import AppKit
let target = URL(fileURLWithPath: CommandLine.arguments[1])
let tags = ["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"]
var index = 0
func block(_ tag: String, _ data: Data) -> Data {
    var size = UInt32(data.count + 8).bigEndian
    return Data(tag.utf8) + withUnsafeBytes(of: &size) { Data($0) } + data
}
var icons = Data()
for points in [16,32,128,256,512] {
    for scale in 1...2 {
        let n = points * scale
        let b = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:n, pixelsHigh:n,
            bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB,
            bytesPerRow:0, bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:b)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x:CGFloat(n)/1024, y:CGFloat(n)/1024)
        let base = NSBezierPath(roundedRect:NSRect(x:96,y:96,width:832,height:832),xRadius:194,yRadius:194)
        NSGradient(starting:NSColor(srgbRed:0.21,green:0.14,blue:0.76,alpha:1),
                   ending:NSColor(srgbRed:0.43,green:0.58,blue:1,alpha:1))!.draw(in:base,angle:65)
        NSColor.white.setStroke()
        for i in 0..<4 {
            ctx.cgContext.saveGState()
            ctx.cgContext.translateBy(x:512,y:512)
            ctx.cgContext.rotate(by:CGFloat(i) * .pi / 2)
            let p = NSBezierPath()
            p.lineWidth = 58; p.lineCapStyle = .round
            p.move(to:NSPoint(x:-95,y:249))
            p.line(to:NSPoint(x:-164,y:249))
            p.curve(to:NSPoint(x:-249,y:164),controlPoint1:NSPoint(x:-212,y:249),controlPoint2:NSPoint(x:-249,y:212))
            p.line(to:NSPoint(x:-249,y:95))
            p.stroke()
            ctx.cgContext.restoreGState()
        }
        NSColor(srgbRed:1,green:0.77,blue:0.31,alpha:1).setFill()
        NSBezierPath(ovalIn:NSRect(x:387,y:387,width:250,height:250)).fill()
        NSGraphicsContext.restoreGraphicsState()
        icons.append(block(tags[index], b.representation(using:.png,properties:[:])!))
        index += 1
    }
}
try block("icns", icons).write(to: target)

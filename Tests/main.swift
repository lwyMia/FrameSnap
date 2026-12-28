import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: path) }
let region = Region(displayID: 1, frame: CGRect(x:-1780, y:160, width:800, height:500),
                    screen: CGRect(x:-1920, y:-80, width:1920, height:1080), scale:2)
precondition(region.source == CGRect(x:140, y:340, width:800, height:500))
precondition(region.dimensions(gif:false) == (1600,1000))
precondition(region.dimensions(gif:true) == (960,600))
print("PASS region, Retina PNG, GIF scaling")
let ctx = CGContext(data:nil, width:240, height:140, bitsPerComponent:8, bytesPerRow:0,
                   space:CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func frame(_ i: Int) -> CGImage {
    ctx.setFillColor(red:0.1, green:0.1, blue:0.2, alpha:1)
    ctx.fill(CGRect(x:0,y:0,width:240,height:140))
    ctx.setFillColor(red:1, green:0.5, blue:0.2, alpha:1)
    ctx.fillEllipse(in: CGRect(x:12+i*12, y:55, width:32,height:32))
    return ctx.makeImage()!
}
let png = try pngData(frame(1))
let src = CGImageSourceCreateWithData(png as CFData, nil)!
let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
precondition(CGImageSourceGetType(src)! as String == UTType.png.identifier && img.width == 240 && img.height == 140)
print("PASS PNG encode and decode")
for n in [1,12] {
    let frames = GIFFrames()
    let url = path.appendingPathComponent("test-\(n).gif")
    for i in 0..<n { _ = try frames.append(frame(i), at: 1+Double(i)*0.1) }
    try frames.write(to:url, ending:3)
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let count = CGImageSourceGetCount(source)
    precondition(count == max(n,2))
    let header = CGImageSourceCopyProperties(source,nil) as! [String:Any]
    let gif = header[kCGImagePropertyGIFDictionary as String] as! [String:Any]
    precondition((gif[kCGImagePropertyGIFLoopCount as String] as? Int) == 0)
    var seconds = 0.0
    for i in 0..<count {
        let decoded = CGImageSourceCreateImageAtIndex(source,i,nil)!
        precondition(decoded.width == 240 && decoded.height == 140)
        let props = CGImageSourceCopyPropertiesAtIndex(source,i,nil) as! [String:Any]
        let gif = props[kCGImagePropertyGIFDictionary as String] as! [String:Any]
        seconds += gif[kCGImagePropertyGIFDelayTime as String] as! Double
    }
    precondition(abs(seconds-2) < 0.03)
    print("PASS GIF loop, \(count) frames, \(seconds) sec")
}

// The clipboard must contain the original multi-frame data and a file representation.
let saved = path.appendingPathComponent("测试 动图.gif")
try FileManager.default.copyItem(at: path.appendingPathComponent("test-12.gif"), to: saved)
let item = try GIFPasteboard.makeItem(file: saved)
let original = try Data(contentsOf: saved)
let pasted = item.data(forType: GIFPasteboard.type)!
precondition(pasted == original)
precondition(item.string(forType: .fileURL) == saved.absoluteString)
precondition(CGImageSourceGetCount(CGImageSourceCreateWithData(pasted as CFData,nil)!) == 12)
precondition((try? GIFPasteboard.makeItem(file: path.appendingPathComponent("missing.gif"))) == nil)
print("PASS original 12-frame GIF + file URL on a single clipboard item")

import ScreenCaptureKit
let denied = NSError(domain: SCStreamErrorDomain, code: -3801)
let nested = NSError(domain: NSCocoaErrorDomain, code: 1, userInfo: [NSUnderlyingErrorKey: denied])
precondition(CapturePermission.denied(denied) && CapturePermission.denied(nested))
precondition(!CapturePermission.denied(NSError(domain: SCStreamErrorDomain,code:-3802)))
precondition(!CapturePermission.denied(NSError(domain: NSCocoaErrorDomain,code:-3801)))
print("PASS screen permission denial versus other errors")

import AppKit

// The editor uses AppKit points with a bottom-left origin. Validate a non-zero Retina crop.
try MainActor.assumeIsolated {
    var document = Drawing()
    let area = CGRect(x:10,y:5,width:80,height:50)
    let source = frame(0)
    let cover = Mark(tool:.cover,a:CGPoint(x:20,y:23),b:CGPoint(x:35,y:34),color:.red,weight:3)
    var pixelate = Mark(tool:.mosaic,a:cover.a,b:cover.b,color:.blue,weight:3)
    document.commit(cover)
    document.commit(pixelate)
    let result = try document.export(source,scale:2,crop:area)
    precondition(result.width == 160 && result.height == 100)
    let bitmap = NSBitmapImageRep(cgImage:result)
    let black = bitmap.colorAt(x:30,y:50)!.usingColorSpace(.deviceRGB)!
    precondition(black.redComponent < 0.02 && black.blueComponent < 0.02)
    document.history(false); document.history(false)
    precondition(document.items.isEmpty)
    document.history(true)
    precondition(document.items.count == 1)
    pixelate.b.x = 40
    document.commit(pixelate)
    document.history(true)
    precondition(document.items.count == 2 && document.items.last!.b.x == 40)
    print("PASS annotated Retina crop, solid cover, undo and redo")
}

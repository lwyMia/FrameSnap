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

// A sharing copy must keep every timestamp, leave the original unchanged, and
// offer only a file URL for clients that flatten image representations.
let shared = ShareGIF.make(saved,megabytes:5)
guard let small = shared.share else { fatalError("share encode") }
let compact = try Data(contentsOf:small)
precondition(compact.starts(with: "GIF89a".utf8))
precondition((try? Data(contentsOf:saved)) == original)
let fileItem = try GIFPasteboard.makeItem(file:small,fileOnly:true)
precondition(fileItem.types == [.fileURL] && fileItem.string(forType:.fileURL) == small.absoluteString)
precondition(shared.fileOnly(dualShare:false))
precondition(!shared.fileOnly(dualShare:true))
let dualItem = try GIFPasteboard.makeItem(file:shared.file, fileOnly:shared.fileOnly(dualShare:true))
precondition(Set(dualItem.types) == [GIFPasteboard.type, .fileURL])
precondition(dualItem.data(forType:GIFPasteboard.type) == compact)
precondition(dualItem.string(forType:.fileURL) == small.absoluteString)
let uncompressed = ShareGIF.make(saved,megabytes:0)
precondition(!uncompressed.fileOnly(dualShare:false) && !uncompressed.fileOnly(dualShare:true))
print("PASS share mode: file only or exact GIF + matching URL on one item, original unchanged")
let disguised = path.appendingPathComponent("still.gif")
try png.write(to:disguised)
precondition((try? GIFPasteboard.makeItem(file:disguised,fileOnly:true)) == nil)
precondition(ShareGIF.make(saved,megabytes:0).file == saved)
let fallback = ShareGIF.make(saved,megabytes:5) // never overwrite
precondition(fallback.share == nil && fallback.fileOnly(dualShare:true) && fallback.file == saved)
precondition((try? Data(contentsOf:small)) == compact)
let zip = try GIFPasteboard.archive(small)
let extract = Process()
extract.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
extract.arguments = ["-p",zip.path]
let pipe = Pipe()
extract.standardOutput = pipe
try extract.run()
let extracted = pipe.fileHandleForReading.readDataToEndOfFile()
extract.waitUntilExit()
precondition(extracted == compact && extract.terminationStatus == 0)
print("PASS file-only GIF, ZIP round trip, mislabeled PNG rejection, no overwrite")

func checkShare(_ data:Data, frames:Int, ticks:Int) {
    let s = CGImageSourceCreateWithData(data as CFData,nil)!
    precondition(CGImageSourceGetCount(s) == frames)
    let info = CGImageSourceCopyProperties(s,nil) as! [String:Any]
    let meta = info[kCGImagePropertyGIFDictionary as String] as! [String:Any]
    precondition(meta[kCGImagePropertyGIFLoopCount as String] as? Int == 0)
    var total=0
    for i in 0..<frames {
        let p = CGImageSourceCopyPropertiesAtIndex(s,i,nil) as! [String:Any]
        let g = p[kCGImagePropertyGIFDictionary as String] as! [String:Any]
        total += Int(((g[kCGImagePropertyGIFUnclampedDelayTime as String] as! Double)*100).rounded())
        precondition(CGImageSourceCreateImageAtIndex(s,i,nil) != nil)
    }
    precondition(total == ticks)
}
checkShare(compact,frames:12,ticks:200)
let still = try ShareGIF.compress(path.appendingPathComponent("test-1.gif"),limit:1000000)
checkShare(still,frames:2,ticks:200)
let compressedSource = CGImageSourceCreateWithData(compact as CFData,nil)!
let lastFrame = NSBitmapImageRep(cgImage:CGImageSourceCreateImageAtIndex(compressedSource,11,nil)!)
precondition(lastFrame.colorAt(x:28,y:70)!.usingColorSpace(.deviceRGB)!.redComponent < 0.3)
precondition(lastFrame.colorAt(x:160,y:70)!.usingColorSpace(.deviceRGB)!.redComponent > 0.8)
let noisy = GIFFrames(fps:20)
let noiseURL = path.appendingPathComponent("noise.gif")
var random:UInt32=42
for i in 0..<6 {
    let raw=ctx.data!.assumingMemoryBound(to:UInt32.self)
    for k in 0..<(ctx.bytesPerRow*ctx.height/4) {
        random=random &* 1664525 &+ 1013904223
        raw[k]=random | 0xff000000
    }
    _ = try noisy.append(ctx.makeImage()!,at:Double(i)*0.05)
}
try noisy.write(to:noiseURL,ending:0.30)
let limited=try ShareGIF.compress(noiseURL,limit:30000)
precondition(limited.count <= 30000)
checkShare(limited,frames:6,ticks:30)
precondition(region.dimensions(gif:true,edge:480) == (480,300))
print("PASS shared palette, delta playback, static frame, loop, 20fps and adaptive size")

import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

// Keep timing in GIF centiseconds. Each retry starts from the full quality source.
struct GIFResult {
    let original: URL
    let share: URL?
    let target: Int
    var file: URL { share ?? original }
    var isSharing: Bool { target > 0 }
    func fileOnly(dualShare: Bool) -> Bool {
        // A failed export can fall back to a much larger original.
        isSharing && (share == nil || !dualShare)
    }
    var summary: String {
        if isSharing && share == nil { return "分享版生成失败，已保留原件" }
        let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return (isSharing ? "分享版 " : "原件 ") + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

enum ShareGIF {
    static func make(_ original: URL, megabytes: Int) -> GIFResult {
        let target = [1,5,10].contains(megabytes) ? megabytes : 0
        var share: URL?
        if target > 0 {
            do {
                let encoded = try compress(original, limit: target * 1_000_000)
                let url = original.deletingLastPathComponent()
                    .appendingPathComponent(original.deletingPathExtension().lastPathComponent + "-share.gif")
                let tmp = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".part")
                defer { try? FileManager.default.removeItem(at: tmp) }
                try encoded.write(to: tmp, options: .withoutOverwriting)
                try FileManager.default.moveItem(at: tmp, to: url)
                share = url
            } catch { /* Never lose the original or silently label it compressed. */ }
        }
        return GIFResult(original: original, share: share, target: target)
    }

    static func compress(_ url: URL, limit: Int) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache:false] as CFDictionary),
              CGImageSourceGetType(source) as String? == UTType.gif.identifier,
              CGImageSourceGetCount(source) >= 2, let first = CGImageSourceCreateImageAtIndex(source,0,nil)
        else { throw SnapError("GIF 原件无效") }
        let n = CGImageSourceGetCount(source)
        var ends = [Int](), ticks = 0
        for i in 0..<n {
            let p = CGImageSourceCopyPropertiesAtIndex(source,i,nil) as? [String:Any]
            let gif = p?[kCGImagePropertyGIFDictionary as String] as? [String:Any]
            let seconds = gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double
                ?? gif?[kCGImagePropertyGIFDelayTime as String] as? Double ?? 0.1
            ticks += max(2,Int((seconds*100).rounded()))
            ends.append(ticks)
        }
        let longest = max(first.width,first.height)
        // Sample across the timeline so a later window gets palette entries too.
        func pixels(_ i: Int, _ w: Int, _ h: Int) throws -> [UInt32] {
            try autoreleasepool {
                var raster = [UInt32](repeating: 0, count: w*h)
                try raster.withUnsafeMutableBytes { raw in
                    guard let image = CGImageSourceCreateImageAtIndex(source,i,nil),
                          let ctx = CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,
                            bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                            bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
                    else { throw SnapError("无法读取 GIF 画面") }
                    ctx.interpolationQuality = .medium
                    ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
                }
                return raster
            }
        }
        let palette = GIFPalette()
        let samples = min(n,8)
        for j in 0..<samples {
            let image = try pixels(j*(n-1)/(samples-1),first.width,first.height)
            palette.sample(image)
        }
        palette.build()
        var edge = longest
        while true {
            let w = max(1,(first.width*edge+longest/2)/longest)
            let h = max(1,(first.height*edge+longest/2)/longest)
            let writer = DeltaGIF(w,h,palette)
            var i = 0
            while i < n {
                writer.add(try pixels(i,w,h),delay:ends[i] - (i == 0 ? 0 : ends[i-1]))
                i += 1
                if writer.bytes.count+1 > limit { break }
            }
            if i == n && writer.bytes.count+1 <= limit {
                writer.bytes.append(0x3b)
                guard let decoded = CGImageSourceCreateWithData(writer.bytes as CFData,nil),
                      CGImageSourceGetCount(decoded) == writer.frames, writer.frames >= 2,
                      CGImageSourceCreateImageAtIndex(decoded,writer.frames-1,nil) != nil
                else { throw SnapError("分享版校验失败") }
                return writer.bytes
            }
            guard edge > 32 else { throw SnapError("无法达到大小目标") }
            edge = max(32,edge * (i*3 < n ? 55 : 78) / 100)
        }
    }
}

// Median cut on a 5-bit histogram. Cache nearest-colour decisions across frames.
private final class GIFPalette {
    private var freq = [Int](repeating:0,count:32768)
    private var map = [Int](repeating:-1,count:32768)
    var colors = [UInt8]()
    private func key(_ c: UInt32) -> Int {
        let r = Int(c >> 19) & 31
        let g = Int(c >> 11) & 31
        let b = Int(c >> 3) & 31
        return r*1024 + g*32 + b
    }
    func sample(_ pixels: [UInt32]) {
        for i in stride(from:0,to:pixels.count,by:7) { freq[key(pixels[i])] += 1 }
    }
    private func channel(_ bin: Int,_ shift: Int) -> Int { ((bin >> shift) & 31)*255/31 }
    private struct Box {
        let bins: [Int], axis: Int, weight: Int, score: Int
    }
    private func box(_ bins:[Int]) -> Box {
        let weight = bins.reduce(0){ $0 + freq[$1] }
        var axis = 0, span = 0
        for shift in [10,5,0] {
            var low = 255, high = 0
            for b in bins {
                let v = channel(b,shift)
                low = min(low,v); high = max(high,v)
            }
            if high-low > span { axis = shift; span = high-low }
        }
        return Box(bins:bins,axis:axis,weight:weight,score:span*span*weight)
    }
    func build() {
        // Keep basic hues for short events that fall between sample frames.
        for r in [0,10,21,31] {
            for g in [0,10,21,31] {
                for b in [0,10,21,31] { freq[r*1024+g*32+b] += 1 }
            }
        }
        var boxes = [box(freq.indices.filter{ freq[$0]>0 })]
        while boxes.count < 255, let j = boxes.indices.max(by:{ boxes[$0].score < boxes[$1].score }),
              boxes[j].score > 0 {
            let b = boxes[j]
            let bins = b.bins.sorted{ channel($0,b.axis) < channel($1,b.axis) }
            var mid=0, sum=0
            while mid < bins.count-1 && sum*2 < b.weight { sum += freq[bins[mid]]; mid += 1 }
            boxes[j] = box(Array(bins[..<mid]))
            boxes.append(box(Array(bins[mid...])))
        }
        for b in boxes {
            for shift in [10,5,0] {
                let total = b.bins.reduce(0){ $0 + channel($1,shift)*freq[$1] }
                colors.append(UInt8((total+b.weight/2)/b.weight))
            }
        }
    }
    func index(_ pixel: UInt32) -> UInt8 {
        let bin = key(pixel)
        if map[bin] < 0 {
            let r=channel(bin,10), g=channel(bin,5), b=channel(bin,0)
            var best=Int.max
            for i in stride(from:0,to:colors.count,by:3) {
                let dr=r-Int(colors[i]), dg=g-Int(colors[i+1]), db=b-Int(colors[i+2])
                let d=dr*dr*2+dg*dg*3+db*db
                if d<best { best=d; map[bin]=i/3 }
            }
        }
        return UInt8(map[bin])
    }
}

private final class DeltaGIF {
    var bytes = Data("GIF89a".utf8)
    private let width: Int, height: Int, palette: GIFPalette
    private var previous: [UInt8]
    private(set) var frames = 0
    private func word(_ x:Int) { bytes.append(UInt8(x & 255)); bytes.append(UInt8(x >> 8)) }
    init(_ w:Int,_ h:Int,_ palette:GIFPalette) {
        width=w; height=h; self.palette=palette
        previous = [UInt8](repeating:255,count:w*h)
        word(w); word(h)
        bytes.append(contentsOf:[0xf7,0,0])
        bytes.append(contentsOf:palette.colors)
        bytes.append(Data(count:768-palette.colors.count))
        bytes.append(contentsOf:[0x21,0xff,11])
        bytes.append(contentsOf:"NETSCAPE2.0".utf8)
        bytes.append(contentsOf:[3,1,0,0,0])
    }
    func add(_ pixels:[UInt32], delay:Int) {
        var delta = [UInt8](repeating:255,count:pixels.count)
        var left=width, top=height, right=0, bottom=0
        for i in pixels.indices {
            let color=palette.index(pixels[i])
            if color == previous[i] { continue }
            delta[i]=color; previous[i]=color
            let x=i%width, y=i/width
            left=min(left,x); right=max(right,x); top=min(top,y); bottom=max(bottom,y)
        }
        // A transparent one-pixel hold preserves timing even for a still recording.
        if left == width { left=0; top=0 }
        bytes.append(contentsOf:[0x21,0xf9,4,frames == 0 ? 4 : 5])
        word(delay); bytes.append(contentsOf:[255,0,0x2c])
        word(left); word(top); word(right-left+1); word(bottom-top+1)
        bytes.append(contentsOf:[0,8])
        var encoder = GIFLZW()
        for y in top...bottom {
            for x in left...right { encoder.push(Int(delta[y*width+x])) }
        }
        let block = encoder.finish()
        for i in stride(from:0,to:block.count,by:255) {
            let end=min(i+255,block.count)
            bytes.append(UInt8(end-i)); bytes.append(contentsOf:block[i..<end])
        }
        bytes.append(0); frames+=1
    }
}

// GIF codes are packed LSB first. The decoder adds dictionary entries one code later.
private struct GIFLZW {
    var table=[UInt32](repeating:0,count:8192)
    var output=[UInt8]()
    var next=258, bits=9, buffer=0, used=0, prefix = -1
    mutating func emit(_ code:Int) {
        buffer |= code << used; used += bits
        while used>=8 { output.append(UInt8(buffer & 255)); buffer >>= 8; used -= 8 }
        if next == 1<<bits && bits<12 { bits += 1 }
    }
    mutating func push(_ symbol:Int) {
        if prefix<0 { emit(256); prefix=symbol; return }
        let key = UInt32(prefix<<8 | symbol)
        var slot=Int((key &* 2654435761) >> 19)
        while table[slot] != 0 {
            if table[slot]>>12 == key { prefix=Int(table[slot]&4095); return }
            slot=(slot+1)&8191
        }
        emit(prefix)
        if next<4096 { table[slot]=(key<<12)|UInt32(next); next+=1 }
        else {
            emit(256); bits=9; next=258
            table.withUnsafeMutableBufferPointer { $0.update(repeating:0) }
        }
        prefix=symbol
    }
    mutating func finish() -> [UInt8] {
        emit(prefix); emit(257)
        if used>0 { output.append(UInt8(buffer & 255)) }
        return output
    }
}

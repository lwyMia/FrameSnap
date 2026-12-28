import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct SnapError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Region {
    let displayID: CGDirectDisplayID
    let frame: CGRect    // global AppKit points, bottom-left origin
    let screen: CGRect
    let scale: CGFloat

    var source: CGRect {
        CGRect(x: frame.minX - screen.minX, y: screen.maxY - frame.maxY,
               width: frame.width, height: frame.height)
    }
    func dimensions(gif: Bool) -> (Int, Int) {
        let factor = gif ? min(scale, 960 / max(frame.width, frame.height)) : scale
        return (max(1, Int((frame.width * factor).rounded())),
                max(1, Int((frame.height * factor).rounded())))
    }
}

func pngData(_ image: CGImage) throws -> Data {
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { throw SnapError("无法创建 PNG 图片。") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw SnapError("PNG 编码失败。") }
    return data as Data
}

final class GIFFrames {
    // Accessed on the recording queue only. Keep compressed frames in memory.
    private var frames: [(png: Data, time: Double)] = []
    private var size = 0
    static let maxTime = 20.0
    static let fps = 10
    var firstTime: Double? { frames.first?.time }
    func append(_ image: CGImage, at time: Double) throws -> Bool {
        if let last = frames.last, time - last.time < 0.075 { return true }
        if let start = firstTime, time - start >= Self.maxTime { return false }
        let png = try pngData(image)
        frames.append((png, time))
        size += png.count
        return size < 96 * 1024 * 1024 && frames.count < 205
    }
    func write(to url: URL, ending: Double) throws {
        guard let first = frames.first else { throw SnapError("未收到画面，请检查录屏权限后重试。") }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID()).gif")
        defer { try? FileManager.default.removeItem(at: temp) }
        // Even a completely still scene should produce a loopable animation.
        let count = max(2, frames.count)
        guard let dest = CGImageDestinationCreateWithURL(temp as CFURL, UTType.gif.identifier as CFString, count, nil)
        else { throw SnapError("无法创建 GIF，请检查保存位置。") }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary:
            [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let end = min(ending, first.time + Self.maxTime)
        for i in 0..<count {
            try autoreleasepool {
                let frame = frames[min(i, frames.count - 1)]
                let next = i+1 < frames.count ? frames[i+1].time : end
                let delay = max(0.05, (next - frame.time) / (frames.count == 1 ? 2 : 1))
                guard let src = CGImageSourceCreateWithData(frame.png as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
                else { throw SnapError("读取画面失败。") }
                CGImageDestinationAddImage(dest, image, [kCGImagePropertyGIFDictionary:
                    [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(dest) else { throw SnapError("GIF 保存失败，请检查磁盘空间。") }
        try FileManager.default.moveItem(at: temp, to: url)
    }
}

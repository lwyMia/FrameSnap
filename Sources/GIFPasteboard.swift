import AppKit
import UniformTypeIdentifiers

enum GIFPasteboard {
    static let type = NSPasteboard.PasteboardType(UTType.gif.identifier)

    // Keep both representations on ONE item so pasting cannot insert two attachments.
    static func makeItem(file: URL) throws -> NSPasteboardItem {
        let data = try Data(contentsOf: file)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.gif.identifier,
              CGImageSourceGetCount(source) > 1 else { throw SnapError("GIF 数据不完整。") }
        let item = NSPasteboardItem()
        guard item.setData(data, forType: type),
              item.setString(file.absoluteString, forType: .fileURL) else {
            throw SnapError("无法准备动图剪贴板。")
        }
        return item
    }

    @MainActor static func write(_ file: URL, to board: NSPasteboard = .general) -> Bool {
        guard let item = try? makeItem(file: file) else { return false }
        board.clearContents()
        return board.writeObjects([item])
    }
}

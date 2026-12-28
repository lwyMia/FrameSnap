import AppKit
import UniformTypeIdentifiers

enum GIFPasteboard {
    static let type = NSPasteboard.PasteboardType(UTType.gif.identifier)

    // Keep both representations on ONE item so pasting cannot insert two attachments.
    static func makeItem(file: URL, fileOnly: Bool = false) throws -> NSPasteboardItem {
        let data = try Data(contentsOf: file)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.gif.identifier,
              CGImageSourceGetCount(source) > 1 else { throw SnapError("GIF 数据不完整。") }
        let item = NSPasteboardItem()
        guard fileOnly || item.setData(data, forType: type),
              item.setString(file.absoluteString, forType: .fileURL) else {
            throw SnapError("无法准备动图剪贴板。")
        }
        return item
    }

    // macOS ships zip. Explicit paths and -j keep parent directories out of the archive.
    static func archive(_ file: URL) throws -> URL {
        _ = try makeItem(file:file, fileOnly:true)
        let name = file.deletingPathExtension().lastPathComponent + "-" + UUID().uuidString.prefix(6) + ".zip"
        let destination = file.deletingLastPathComponent().appendingPathComponent(String(name))
        let temp = file.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at:temp) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/zip")
        process.arguments = ["-0","-q","-X","-j",temp.path,file.path]
        process.environment = ["LANG":"en_US.UTF-8"]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw SnapError("无法打包 GIF") }
        try FileManager.default.moveItem(at:temp,to:destination)
        return destination
    }

    @MainActor static func write(_ file: URL, fileOnly: Bool = false, to board: NSPasteboard = .general) -> Bool {
        guard let item = try? makeItem(file: file, fileOnly: fileOnly) else { return false }
        board.clearContents()
        return board.writeObjects([item])
    }
}

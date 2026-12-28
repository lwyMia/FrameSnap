import AppKit
import ScreenCaptureKit
import CoreImage
import CoreMedia

struct CaptureSource {
    let filter: SCContentFilter
    let config: SCStreamConfiguration

    static func make(_ region: Region, gif: Bool, cursor: Bool, options: GIFOptions = GIFOptions()) async throws -> CaptureSource {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == region.displayID })
        else { throw SnapError("显示器已断开，请重新框选。") }
        let own = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = region.source
        (config.width, config.height) = region.dimensions(gif: gif, edge: options.edge)
        config.showsCursor = gif && cursor
        config.capturesAudio = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        config.queueDepth = 4
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.scalesToFit = true
        config.colorSpaceName = CGColorSpace.sRGB
        return CaptureSource(filter: filter, config: config)
    }
    func snapshot() async throws -> CGImage {
        try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
    func savePNG(to url: URL) async throws -> Data {
        let image = try await snapshot()
        let data = try pngData(image)
        try data.write(to: url, options: .withoutOverwriting)
        return data
    }
}

// Frame state is queue-confined. Lifecycle calls and stop notifications are main-actor isolated.
final class Recorder: NSObject, SCStreamDelegate, SCStreamOutput, @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.framesnap.frames", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let frames: GIFFrames
    private let options: GIFOptions
    init(options: GIFOptions) {
        self.options = options
        frames = GIFFrames(fps: options.fps)
    }
    private var stream: SCStream?
    private var closed = false
    private var accept = true
    @MainActor var onStop: ((String?) -> Void)?

    @MainActor func begin(_ source: CaptureSource) async throws {
        let input = SCStream(filter: source.filter, configuration: source.config, delegate: self)
        stream = input
        try input.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        do { try await input.startCapture() }
        catch { stream = nil; throw error }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onStop?("录制中断，已保留可用画面") }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard accept, !closed, type == .screen, sampleBuffer.isValid,
              let info = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pixel = sampleBuffer.imageBuffer else { return }
        autoreleasepool {
            let time = ProcessInfo.processInfo.systemUptime
            let ci = CIImage(cvPixelBuffer: pixel)
            guard let image = context.createCGImage(ci, from: ci.extent) else { return }
            do {
                if try frames.append(image, at: time) { return }
                accept = false
                DispatchQueue.main.async { self.onStop?("已达录制上限") }
            } catch {
                accept = false
                DispatchQueue.main.async { self.onStop?("编码中断，已保留可用画面") }
            }
        }
    }
    @MainActor func finish(url: URL) async throws -> GIFResult {
        let time = ProcessInfo.processInfo.systemUptime
        queue.async { self.closed = true }
        try? await stream?.stopCapture()
        stream = nil
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<GIFResult, Error>) in
            queue.async {
                do {
                    try self.frames.write(to: url, ending: time)
                    c.resume(returning: ShareGIF.make(url, megabytes:self.options.megabytes))
                } catch { c.resume(throwing: error) }
            }
        }
    }
}

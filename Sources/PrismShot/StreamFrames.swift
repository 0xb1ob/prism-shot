import CoreImage
import ScreenCaptureKit
import VideoToolbox

// Scrolling capture uses a single stream restricted to the selected region.
final class StreamFrames: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue = DispatchQueue(label: "local.prismshot.frames", qos: .userInitiated)
    private let lock = NSLock()
    private var latest: CGImage?
    private var failure: Error?
    private var stream: SCStream?
    private var closed = false
    @MainActor func current(_ source: Source) async throws -> CGImage {
        guard !closed else { throw CancellationError() }
        if stream == nil {
            let config = source.config()
            config.minimumFrameInterval = CMTime(value: 1, timescale: 6)
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.queueDepth = 3
            let capture = SCStream(filter: source.filter, configuration: config, delegate: self)
            try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            stream = capture
            try await capture.startCapture()
        }
        for _ in 0..<200 {
            try Task.checkCancellation()
            if closed { throw CancellationError() }
            let (image, error) = lock.withLock { (latest, failure) }
            if let error { throw error }
            if let image { return image }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw Failure("Timed out while waiting for a frame from the selected screen.")
    }
    @MainActor func stop() {
        guard !closed else { return }
        closed = true
        if let capture = stream {
            stream = nil
            Task {
                try? await capture.stopCapture()
                try? capture.removeStreamOutput(self, type: .screen)
            }
        }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { lock.withLock { failure = error } }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let buffer = sampleBuffer.imageBuffer,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue
        else { return }
        var image: CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image) == noErr else { return }
        lock.withLock { latest = image }
    }
}

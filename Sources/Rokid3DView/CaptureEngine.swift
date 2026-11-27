import CoreMedia
import Foundation
import ScreenCaptureKit

/// Nimmt ein einzelnes Fenster per ScreenCaptureKit auf und legt jedes fertige Bild im FrameStore ab.
final class CaptureEngine: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let frames: FrameStore
    private let onFrame: (CVPixelBuffer) -> Void
    private let queue = DispatchQueue(label: "capture", qos: .userInteractive)
    private var stream: SCStream?
    var onError: ((String) -> Void)?

    init(frames: FrameStore, onFrame: @escaping (CVPixelBuffer) -> Void) {
        self.frames = frames
        self.onFrame = onFrame
    }

    func start(window: SCWindow, maxWidth: Int = 1920, fps: Int = 60) async throws {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()

        // Fenstergröße in Pixeln, auf maxWidth begrenzt.
        let scale = CGFloat(filter.pointPixelScale)
        var w = window.frame.width * scale
        var h = window.frame.height * scale
        if w > CGFloat(maxWidth) {
            h = h * CGFloat(maxWidth) / w
            w = CGFloat(maxWidth)
        }
        config.width = max(2, Int(w) & ~1)
        config.height = max(2, Int(h) & ~1)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        config.queueDepth = 5
        config.showsCursor = true
        config.capturesAudio = false

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        guard let stream else { return }
        try? await stream.stopCapture()
        self.stream = nil
        frames.clear()
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let statusRaw = attachments.first?[.status] as? Int,
            let status = SCFrameStatus(rawValue: statusRaw),
            status == .complete,
            let pb = sampleBuffer.imageBuffer
        else { return }

        frames.put(pb)
        onFrame(pb)
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        self.stream = nil
        onError?("Aufnahme beendet: \(error.localizedDescription)")
    }
}

import AppKit
import CoreMedia
import ScreenCaptureKit

/// Reads the picture straight from Photo Booth's window, so what is analysed is exactly what you
/// see (mirrored or not) and the camera isn't shared between two apps.
@MainActor
final class WindowCapture {
    var onHands: (([Hand]) -> Void)?
    var onError: ((String) -> Void)?

    private var stream: SCStream?
    private var output: Output?
    private var target: (id: CGWindowID, size: CGSize)?
    private var starting = false
    private var retryAfter = Date.distantPast

    func watch(windowID: CGWindowID, size: CGSize) {
        if let t = target, t.id == windowID, t.size == size { return }
        if let t = target, t.id == windowID, let stream {
            target = (windowID, size)
            stream.updateConfiguration(Self.configuration(for: size)) { _ in }
            return
        }
        guard !starting, Date() > retryAfter else { return }
        stop()
        starting = true
        Task {
            defer { starting = false }
            do { try await start(windowID, size) } catch {
                retryAfter = Date().addingTimeInterval(2)
                onError?("can't read Photo Booth's window: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        stream?.stopCapture { _ in }
        stream = nil; output = nil; target = nil
    }

    private func start(_ id: CGWindowID, _ size: CGSize) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { return }
        let out = Output(
            onHands: { [weak self] hands in Task { @MainActor in self?.onHands?(hands) } },
            onStop: { [weak self] text in Task { @MainActor in self?.stop(); self?.onError?(text) } })
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                         configuration: Self.configuration(for: size), delegate: out)
        try s.addStreamOutput(out, type: .screen, sampleHandlerQueue: out.queue)
        try await s.startCapture()
        stream = s; output = out; target = (id, size)
    }

    private static func configuration(for size: CGSize) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        // enough detail to see fingertips, small enough to keep up
        let scale = min(2, 1280 / max(size.width, 1))
        c.width = max(2, Int(size.width * scale) & ~1)
        c.height = max(2, Int(size.height * scale) & ~1)
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        c.queueDepth = 4
        c.showsCursor = false
        c.ignoreShadowsSingleWindow = true
        return c
    }

    private final class Output: NSObject, SCStreamOutput, SCStreamDelegate {
        let queue = DispatchQueue(label: "fretmap.frames", qos: .userInteractive)
        private let tracker = HandTracker()
        private let onHands: ([Hand]) -> Void, onStop: (String) -> Void

        init(onHands: @escaping ([Hand]) -> Void, onStop: @escaping (String) -> Void) {
            self.onHands = onHands; self.onStop = onStop
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, buffer.isValid,
                  let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
                  let pixels = buffer.imageBuffer else { return }
            onHands(tracker.find(in: pixels))
        }

        func stream(_ stream: SCStream, didStopWithError error: Error) {
            onStop("stopped reading Photo Booth: \(error.localizedDescription)")
        }
    }
}

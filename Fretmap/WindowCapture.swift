import AppKit
import CoreImage
import CoreMedia
import FretmapCore
import ScreenCaptureKit

/// Reads the picture straight from Photo Booth's window, so what is analysed is exactly what you
/// see (mirrored or not) and the camera isn't shared between two apps.
@MainActor
final class WindowCapture {
    var onSight: ((Sight) -> Void)?
    var onError: ((String) -> Void)?

    /// Outlives the stream, so the marked neck survives Photo Booth being closed or resized.
    private let analyst = Analyst()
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

    /// Hands over the next picture, for marking the neck.
    func takeStill(_ done: @escaping (Still?) -> Void) {
        guard stream != nil else { return done(nil) }
        analyst.queue.async { [analyst] in
            analyst.wantStill = { still in DispatchQueue.main.async { done(still) } }
        }
    }

    func follow(_ neck: NeckGeometry, on still: Still, _ done: @escaping (Bool) -> Void) {
        analyst.queue.async { [analyst] in
            let ok = analyst.follower.use(neck, on: still)
            DispatchQueue.main.async { done(ok) }
        }
    }

    private func start(_ id: CGWindowID, _ size: CGSize) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { return }
        let out = Output(
            analyst: analyst,
            onSight: { [weak self] sight in DispatchQueue.main.async { MainActor.assumeIsolated { self?.onSight?(sight) } } },
            onStop: { [weak self] text in Task { @MainActor in self?.stop(); self?.onError?(text) } })
        let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                         configuration: Self.configuration(for: size), delegate: out)
        try s.addStreamOutput(out, type: .screen, sampleHandlerQueue: analyst.queue)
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

    /// Everything here runs on `queue`.
    private final class Analyst: @unchecked Sendable {
        let queue = DispatchQueue(label: "fretmap.frames", qos: .userInteractive)
        let follower = NeckFollower()
        var wantStill: ((Still?) -> Void)?
        private let tracker = HandTracker()
        private let pictures = CIContext()

        func look(at pixels: CVPixelBuffer) -> Sight? {
            let hands = tracker.find(in: pixels)
            guard let gray = NeckFollower.gray(pixels) else { return nil }
            if let give = wantStill {
                wantStill = nil
                let image = CIImage(cvPixelBuffer: pixels)
                let size = CGSize(width: gray.width, height: gray.height)
                give(pictures.createCGImage(image, from: image.extent).map {
                    Still(picture: $0, gray: gray, covers: NeckFollower.covers(hands, size))
                })
            }
            return follower.look(at: gray, hands: hands, time: ProcessInfo.processInfo.systemUptime)
        }
    }

    private final class Output: NSObject, SCStreamOutput, SCStreamDelegate {
        private let analyst: Analyst
        private let onSight: (Sight) -> Void, onStop: (String) -> Void

        init(analyst: Analyst, onSight: @escaping (Sight) -> Void, onStop: @escaping (String) -> Void) {
            self.analyst = analyst; self.onSight = onSight; self.onStop = onStop
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, buffer.isWholePicture, let pixels = buffer.imageBuffer else { return }
            if let sight = analyst.look(at: pixels) { onSight(sight) }
        }

        func stream(_ stream: SCStream, didStopWithError error: Error) {
            onStop("stopped reading Photo Booth: \(error.localizedDescription)")
        }
    }
}

extension CMSampleBuffer {
    /// ScreenCaptureKit also sends empty buffers when nothing has changed.
    var isWholePicture: Bool {
        guard isValid,
              let info = CMSampleBufferGetSampleAttachmentsArray(self, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = info.first?[.status] as? Int else { return false }
        return SCFrameStatus(rawValue: raw) == .complete
    }
}

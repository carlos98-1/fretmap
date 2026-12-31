import AppKit
@preconcurrency import AVFoundation
import ScreenCaptureKit

/// Saves Photo Booth together with the labels. Files go to Movies/Fretmap.
@MainActor
final class Recorder {
    enum Problem: LocalizedError {
        case noWindow, cannotWrite(String)
        var errorDescription: String? {
            switch self {
            case .noWindow: "Photo Booth's window isn't on screen"
            case .cannotWrite(let why): "can't write the file: \(why)"
            }
        }
    }

    private var stream: SCStream?
    private var writer: Writer?
    private var area = CGRect.zero, display = CGRect.zero
    var isRecording: Bool { writer != nil }
    /// Called if the system ends the recording.
    var onStop: ((String) -> Void)?

    static func folder() throws -> URL {
        let u = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("Fretmap", isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static func file(_ ext: String) throws -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return try folder().appendingPathComponent("Fretmap \(f.string(from: Date())).\(ext)")
    }

    func photo(of id: CGWindowID, labels: CGWindowID) async throws -> URL {
        let (filter, config, _) = try await setUp(id, labels)
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Problem.cannotWrite("no picture") }
        let url = try Self.file("png")
        try png.write(to: url)
        return url
    }

    /// Returns the function to feed microphone sound to.
    func start(_ id: CGWindowID, labels: CGWindowID) async throws -> (AVAudioPCMBuffer, AVAudioTime) -> Void {
        let (filter, config, screen) = try await setUp(id, labels)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 6
        let w = try Writer(url: Self.file("mov"), width: config.width, height: config.height)
        w.onStop = { [weak self] text in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onStop?(text) } }
        }
        let s = SCStream(filter: filter, configuration: config, delegate: w)
        try s.addStreamOutput(w, type: .screen, sampleHandlerQueue: w.queue)
        try await s.startCapture()
        stream = s; writer = w; area = config.sourceRect; display = screen; configuration = config
        return { buffer, time in w.add(buffer, time) }
    }
    private var configuration: SCStreamConfiguration?

    /// Keeps the picture on Photo Booth when its window moves. A new shape is scaled to fit.
    func follow(_ frame: NSRect) {
        guard let stream, let configuration, let main = NSScreen.screens.first else { return }
        let new = CGRect(x: frame.minX - display.minX, y: main.frame.height - frame.maxY - display.minY, width: frame.width, height: frame.height)
        guard new != area else { return }
        area = new
        configuration.sourceRect = new
        stream.updateConfiguration(configuration) { _ in }
    }

    func stop() async throws -> URL? {
        guard let w = writer else { return nil }
        let s = stream
        stream = nil; writer = nil; configuration = nil
        try? await s?.stopCapture()
        return try await w.finish()
    }

    private func setUp(_ id: CGWindowID, _ labels: CGWindowID) async throws -> (SCContentFilter, SCStreamConfiguration, CGRect) {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let windows = content.windows.filter { $0.windowID == id || $0.windowID == labels }
        guard let booth = windows.first(where: { $0.windowID == id }),
              let screen = content.displays.max(by: { Self.shared($0.frame, booth.frame) < Self.shared($1.frame, booth.frame) })
        else { throw Problem.noWindow }
        let filter = SCContentFilter(display: screen, including: windows)
        let c = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        c.sourceRect = booth.frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        c.width = max(2, Int(booth.frame.width * scale) & ~1)
        c.height = max(2, Int(booth.frame.height * scale) & ~1)
        c.showsCursor = false
        return (filter, c, screen.frame)
    }
    private static func shared(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        return i.isNull ? 0 : i.width * i.height
    }

    /// Everything here runs on `queue`.
    private final class Writer: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
        let queue = DispatchQueue(label: "fretmap.recording", qos: .userInitiated)
        var onStop: ((String) -> Void)?
        private let url: URL, writer: AVAssetWriter, video: AVAssetWriterInput, sound: AVAssetWriterInput
        private var started = false

        init(url: URL, width: Int, height: Int) throws {
            self.url = url
            writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            video = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            ])
            sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 160_000,
            ])
            super.init()
            video.expectsMediaDataInRealTime = true
            sound.expectsMediaDataInRealTime = true
            writer.add(video); writer.add(sound)
            guard writer.startWriting() else { throw Problem.cannotWrite(writer.error?.localizedDescription ?? "unknown") }
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, buffer.isWholePicture, writer.status == .writing else { return }
            if !started { writer.startSession(atSourceTime: buffer.presentationTimeStamp); started = true }
            if video.isReadyForMoreMediaData { video.append(buffer) }
        }
        func stream(_ stream: SCStream, didStopWithError error: Error) { onStop?(error.localizedDescription) }

        func add(_ b: AVAudioPCMBuffer, _ time: AVAudioTime) {
            queue.async { [self] in
                // picture and sound both carry the Mac's own clock, so they line up
                guard started, writer.status == .writing, sound.isReadyForMoreMediaData, time.isHostTimeValid,
                      let s = Self.sample(b, at: CMClockMakeHostTimeFromSystemUnits(time.hostTime)) else { return }
                sound.append(s)
            }
        }

        /// The first channel as a sample buffer.
        private static func sample(_ b: AVAudioPCMBuffer, at time: CMTime) -> CMSampleBuffer? {
            guard b.frameLength > 0, let from = b.floatChannelData?[0],
                  let mono = AVAudioFormat(standardFormatWithSampleRate: b.format.sampleRate, channels: 1),
                  let copy = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: b.frameLength), let to = copy.floatChannelData?[0] else { return nil }
            copy.frameLength = b.frameLength
            to.update(from: from, count: Int(b.frameLength))
            var out: CMSampleBuffer?
            var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(mono.sampleRate)), presentationTimeStamp: time, decodeTimeStamp: .invalid)
            guard CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
                                       formatDescription: mono.formatDescription, sampleCount: CMItemCount(b.frameLength),
                                       sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0,
                                       sampleSizeArray: nil, sampleBufferOut: &out) == noErr, let out,
                  CMSampleBufferSetDataBufferFromAudioBufferList(out, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
                                                                 flags: 0, bufferList: copy.audioBufferList) == noErr else { return nil }
            return out
        }

        func finish() async throws -> URL {
            let any = await withCheckedContinuation { c in
                queue.async { [self] in
                    if started, writer.status == .writing { video.markAsFinished(); sound.markAsFinished() }
                    c.resume(returning: started)
                }
            }
            guard any else { writer.cancelWriting(); throw Problem.cannotWrite("no pictures arrived") }
            await writer.finishWriting()
            guard writer.status == .completed else { throw Problem.cannotWrite(writer.error?.localizedDescription ?? "unknown") }
            return url
        }
    }
}

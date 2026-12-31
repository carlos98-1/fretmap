@preconcurrency import AVFoundation
import FretmapCore

/// What the microphone heard in the last moment.
struct Heard: Sendable {
    var time: Double
    var reading: ChordReading
    var note: Note?
    var plucked: Bool
}

/// Listens to the Mac's microphone. Nothing is stored unless you are recording.
@MainActor
final class MicInput {
    var onHeard: ((Heard) -> Void)?
    var onError: ((String) -> Void)?
    /// Raw sound for the recorder. Called on the audio thread.
    var onBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)? {
        didSet { let f = onBuffer; ear.queue.async { [ear] in ear.onBuffer = f } }
    }
    var strictness = Strictness.normal { didSet { let s = strictness; ear.queue.async { [ear] in ear.strictness = s } } }

    private var engine = AVAudioEngine()
    private let ear = Ear()
    private var watching: NSObjectProtocol?

    func start() {
        ear.onHeard = { [weak self] h in DispatchQueue.main.async { MainActor.assumeIsolated { self?.onHeard?(h) } } }
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] ok in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if ok { self?.open() } else { self?.onError?("allow Fretmap in System Settings > Privacy & Security > Microphone, then reopen it") }
            } }
        }
        // headphones plugged in, another microphone chosen...
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.open() }
        }
    }

    private func open() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine = AVAudioEngine()
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { onError?("no microphone found"); return }
        ear.queue.async { [ear] in ear.begin(rate: format.sampleRate) }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [ear] buffer, time in
            ear.queue.async { ear.hear(buffer, time) }
        }
        engine.prepare()
        do { try engine.start(); onError?("") } catch { onError?("can't open the microphone: \(error.localizedDescription)") }
    }

    /// Everything here runs on `queue`, except `onHeard`, which is set once before starting.
    private final class Ear: @unchecked Sendable {
        let queue = DispatchQueue(label: "fretmap.sound", qos: .userInteractive)
        var onHeard: ((Heard) -> Void)?
        var onBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?
        var strictness = Strictness.normal { didSet { chords?.strictness = strictness } }

        private var rate = 48000.0
        private var chords: ChordDetector?
        private var plucks: PluckDetector?
        private var recent: [Float] = []
        private var waiting = 0

        func begin(rate: Double) {
            self.rate = rate
            chords = ChordDetector(sampleRate: rate, strictness: strictness)
            plucks = PluckDetector(sampleRate: rate)
            recent = .init(repeating: 0, count: ChordDetector.windowSize)
            waiting = 0
        }

        func hear(_ buffer: AVAudioPCMBuffer, _ time: AVAudioTime) {
            onBuffer?(buffer, time)
            guard let data = buffer.floatChannelData?[0], let chords, let plucks else { return }
            let all = Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
            let step = Int(rate / 30)
            var plucked = false, i = 0
            // the system may deliver sound in big lumps; still read it 30 times a second
            while i < all.count {
                let n = min(all.count - i, step - waiting), part = Array(all[i..<i + n])
                i += n; waiting += n
                recent.append(contentsOf: part)
                recent.removeFirst(recent.count - ChordDetector.windowSize)
                if plucks.feed(part) > 0 { plucked = true }
                guard waiting >= step else { continue }
                waiting = 0
                let reading = chords.read(recent)
                let single = !reading.tooQuiet && reading.mono > 0.9
                let note = single ? detectPitch(recent, sampleRate: rate).map(Note.init(frequency:)) : nil
                let late = Double(all.count - i) / rate
                onHeard?(Heard(time: ProcessInfo.processInfo.systemUptime - late, reading: reading, note: note, plucked: plucked))
                plucked = false
            }
        }
    }
}

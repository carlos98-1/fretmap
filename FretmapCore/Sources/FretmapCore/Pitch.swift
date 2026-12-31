// Single notes (simplified YIN, ported from Guitar Coach) and pluck detection.
import Foundation

public struct Note: Equatable, Sendable {
    public let midi: Int
    public let cents: Double
    public var name: String { noteNames[mod12(midi)] }
    public var octave: Int { Int((Double(midi) / 12).rounded(.down)) - 1 }

    public init(frequency: Double) {
        let m = 69 + 12 * log2(frequency / 440)
        midi = Int(m.rounded()); cents = (m - m.rounded()) * 100
    }
}

/// Frequency of a single note between about 65 Hz and 1 kHz, or nil.
/// Needs at least 4096 samples.
public func detectPitch(_ samples: [Float], sampleRate: Double) -> Double? {
    let n = 2048
    guard samples.count >= n * 2, rms(samples[...]) >= 0.008 else { return nil }
    let buf = Array(samples.suffix(n * 2))
    let minLag = Int(sampleRate / 1000), maxLag = min(Int(sampleRate / 65), n - 1)
    var c = [Float](repeating: 1, count: maxLag + 1)
    var run: Float = 0
    buf.withUnsafeBufferPointer { b in
        for lag in 1...maxLag {
            var s: Float = 0
            for i in 0..<n { let d = b[i] - b[i + lag]; s += d * d }
            run += s
            c[lag] = run > 0 ? s * Float(lag) / run : 1
        }
    }
    guard var tau = (minLag...maxLag).first(where: { c[$0] < 0.15 }) else { return nil }
    while tau + 1 <= maxLag, c[tau + 1] < c[tau] { tau += 1 }
    let a = c[tau - 1], b = c[tau], d = tau + 1 <= maxLag ? c[tau + 1] : b
    let den = 2 * (a - 2 * b + d), shift = den == 0 ? 0 : (a - d) / den
    return sampleRate / (Double(tau) + (abs(shift) < 1 ? Double(shift) : 0))
}

/// Says when a string was plucked: the sound's high end jumps above its recent level.
public final class PluckDetector {
    private let spectrum = Spectrum(size: 1024, smoothing: 0)
    private var previous: [Float] = [], recent: [Float] = [], pending: [Float] = []
    private var sinceLast = Int.max / 2
    private let hop = 512, gapHops: Int
    public init(sampleRate: Double) { gapHops = Int(0.09 * sampleRate / 512) }

    /// Feed consecutive audio of any length; returns how many plucks started in it.
    public func feed(_ x: [Float]) -> Int {
        pending += x
        var count = 0, start = 0
        while pending.count - start >= 1024 {
            if step(Array(pending[start..<start + 1024])) { count += 1 }
            start += hop
        }
        pending.removeFirst(start)
        return count
    }

    private func step(_ frame: [Float]) -> Bool {
        spectrum.process(frame)
        let mag = spectrum.magnitude.map { log1p(1000 * $0) }
        defer { previous = mag }
        sinceLast += 1
        guard !previous.isEmpty else { return false }
        var flux: Float = 0
        for k in 2..<mag.count { flux += max(0, mag[k] - previous[k]) }
        flux /= Float(mag.count)
        let mean = recent.isEmpty ? 0 : recent.reduce(0, +) / Float(recent.count)
        recent.append(flux); if recent.count > 20 { recent.removeFirst() }
        guard flux > 0.05 + mean * 2, rms(frame[...]) > 0.006, sinceLast > gapHops else { return false }
        sinceLast = 0
        return true
    }
}

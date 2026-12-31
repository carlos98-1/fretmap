import Foundation

/// Power-of-two FFT with a Blackman window, giving magnitudes like the browser's AnalyserNode
/// (so Guitar Coach's tuned thresholds still apply).
final class Spectrum {
    let size: Int
    private let window: [Float], cosT: [Float], sinT: [Float], rev: [Int]
    private var re: [Float], im: [Float]
    private(set) var magnitude: [Float]
    /// 0 = no memory, towards 1 = slower.
    var smoothing: Float

    init(size: Int, smoothing: Float = 0.5) {
        precondition(size > 1 && size & (size - 1) == 0)
        self.size = size; self.smoothing = smoothing
        let n = Double(size)
        window = (0..<size).map { i in
            let a = 2 * Double.pi * Double(i) / n
            return Float(0.42 - 0.5 * cos(a) + 0.08 * cos(2 * a))
        }
        cosT = (0..<size / 2).map { Float(cos(2 * Double.pi * Double($0) / n)) }
        sinT = (0..<size / 2).map { Float(-sin(2 * Double.pi * Double($0) / n)) }
        let bits = size.trailingZeroBitCount
        rev = (0..<size).map { i in
            var r = 0, v = i
            for _ in 0..<bits { r = r << 1 | v & 1; v >>= 1 }
            return r
        }
        re = .init(repeating: 0, count: size); im = re
        magnitude = .init(repeating: 0, count: size / 2)
    }

    func reset() { for i in magnitude.indices { magnitude[i] = 0 } }

    func process(_ x: [Float]) {
        precondition(x.count == size)
        for i in 0..<size { re[rev[i]] = x[i] * window[i]; im[i] = 0 }
        let n = size
        re.withUnsafeMutableBufferPointer { re in im.withUnsafeMutableBufferPointer { im in
            var len = 2
            while len <= n {
                let half = len / 2, step = n / len
                var i = 0
                while i < n {
                    for j in 0..<half {
                        let c = cosT[j * step], s = sinT[j * step]
                        let a = i + j, b = a + half
                        let tr = re[b] * c - im[b] * s, ti = re[b] * s + im[b] * c
                        re[b] = re[a] - tr; im[b] = im[a] - ti
                        re[a] += tr; im[a] += ti
                    }
                    i += len
                }
                len *= 2
            }
        } }
        for k in 0..<n / 2 {
            let m = (re[k] * re[k] + im[k] * im[k]).squareRoot() / Float(n)
            magnitude[k] = smoothing * magnitude[k] + (1 - smoothing) * m
        }
    }
}

func rms(_ x: ArraySlice<Float>) -> Float {
    guard !x.isEmpty else { return 0 }
    var s: Float = 0
    for v in x { s += v * v }
    return (s / Float(x.count)).squareRoot()
}

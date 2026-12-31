import CoreGraphics
import FretmapCore
import Vision

struct Hand: Sendable {
    struct Joint: Sendable { let at: CGPoint; let certainty: Double }
    /// Base to tip for each finger. Places are 0...1 across the picture, origin bottom left.
    var fingers: [Finger: [Joint]] = [:]
    var wrist: Joint?
}

/// Apple's on-device hand tracking. Use from one queue only.
final class HandTracker {
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()

    private static let joints: [(Finger, [VNHumanHandPoseObservation.JointName])] = [
        (.thumb, [.thumbCMC, .thumbMP, .thumbIP, .thumbTip]),
        (.index, [.indexMCP, .indexPIP, .indexDIP, .indexTip]),
        (.middle, [.middleMCP, .middlePIP, .middleDIP, .middleTip]),
        (.ring, [.ringMCP, .ringPIP, .ringDIP, .ringTip]),
        (.little, [.littleMCP, .littlePIP, .littleDIP, .littleTip]),
    ]

    func find(in pixels: CVPixelBuffer) -> [Hand] {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        guard (try? handler.perform([request])) != nil else { return [] }
        return (request.results ?? []).compactMap { seen in
            guard let points = try? seen.recognizedPoints(.all) else { return nil }
            func joint(_ n: VNHumanHandPoseObservation.JointName) -> Hand.Joint? {
                guard let p = points[n], p.confidence > 0.25 else { return nil }
                return .init(at: p.location, certainty: Double(p.confidence))
            }
            var hand = Hand()
            hand.wrist = joint(.wrist)
            for (finger, names) in Self.joints { hand.fingers[finger] = names.compactMap(joint) }
            return hand
        }
    }
}

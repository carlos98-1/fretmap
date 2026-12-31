import AppKit

/// Opens Photo Booth and keeps track of where its window is.
/// Window positions are public information on macOS; this part needs no permission.
@MainActor
final class PhotoBoothWindow {
    struct State: Equatable {
        let id: CGWindowID
        /// In screen coordinates with the origin at the bottom left, as AppKit uses.
        let frame: NSRect
        let covered: Bool
    }

    static let bundleID = "com.apple.PhotoBooth"
    var onChange: ((State?) -> Void)?
    private var timer: Timer?
    private var last: State?
    private var reported = false

    func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func startFollowing() {
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func check() {
        let now = find()
        if now != last || !reported {
            last = now; reported = true
            onChange?(now)
        }
    }

    private func find() -> State? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }

        let me = ProcessInfo.processInfo.processIdentifier
        var infront: [CGRect] = []
        var best: (id: CGWindowID, bounds: CGRect, covered: Bool)?
        // the list runs from front to back
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != me,
                  w[kCGWindowLayer as String] as? Int == 0,
                  let number = w[kCGWindowNumber as String] as? CGWindowID,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
            if pid == app.processIdentifier {
                // the camera window is the big one; settings windows are small
                if bounds.width >= 300, bounds.height >= 250, bounds.width * bounds.height > (best.map { $0.bounds.width * $0.bounds.height } ?? 0) {
                    let covered = infront.contains { $0.intersection(bounds).width > 40 && $0.intersection(bounds).height > 40 }
                    best = (number, bounds, covered)
                }
            } else if (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 {
                infront.append(bounds)
            }
        }
        guard let best, let main = NSScreen.screens.first else { return nil }
        let frame = NSRect(x: best.bounds.minX, y: main.frame.height - best.bounds.maxY, width: best.bounds.width, height: best.bounds.height)
        return State(id: best.id, frame: frame, covered: best.covered)
    }
}

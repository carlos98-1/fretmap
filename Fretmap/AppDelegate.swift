import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let photoBooth = PhotoBoothWindow()
    private let capture = WindowCapture()
    private let panel = OverlayPanel()
    private var statusItem: NSStatusItem?
    private var frames = 0, fps = 0, fpsSince = Date()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Look.registerFont()
        makeMenu()
        photoBooth.onChange = { [weak self] in self?.follow($0) }
        capture.onHands = { [weak self] in self?.show($0) }
        capture.onError = { [weak self] in self?.panel.overlay.message = $0 }

        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        photoBooth.open()
        photoBooth.startFollowing()
    }

    private func follow(_ window: PhotoBoothWindow.State?) {
        guard let window else {
            panel.orderOut(nil)
            capture.stop()
            return
        }
        if panel.frame != window.frame { panel.setFrame(window.frame, display: true) }
        // step aside when something else covers Photo Booth
        if window.covered { panel.orderOut(nil) } else if !panel.isVisible { panel.orderFrontRegardless() }

        guard CGPreflightScreenCaptureAccess() else {
            panel.overlay.message = "allow Fretmap in System Settings > Privacy & Security > Screen Recording, then reopen it"
            return
        }
        capture.watch(windowID: window.id, size: window.frame.size)
    }

    private func show(_ hands: [Hand]) {
        frames += 1
        let elapsed = Date().timeIntervalSince(fpsSince)
        if elapsed >= 1 { fps = Int((Double(frames) / elapsed).rounded()); frames = 0; fpsSince = Date() }
        panel.overlay.message = nil
        panel.overlay.status = "hands \(hands.count)  \(fps) fps"
        panel.overlay.hands = hands
    }

    // MARK: menu

    private func makeMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "guitars", accessibilityDescription: "Fretmap")
        let menu = NSMenu()
        for (title, action, key) in [
            ("Open Photo Booth", #selector(openPhotoBooth), "o"),
            ("Show Labels", #selector(toggleLabels(_:)), "l"),
            ("Screen Recording Settings…", #selector(openSettings), ""),
        ] {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.target = self
            if action == #selector(toggleLabels(_:)) { i.state = .on }
            menu.addItem(i)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Fretmap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    @objc private func openPhotoBooth() { photoBooth.open() }
    @objc private func toggleLabels(_ sender: NSMenuItem) {
        sender.state = sender.state == .on ? .off : .on
        panel.overlay.isHidden = sender.state == .off
    }
    @objc private func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

import AppKit
import AVFoundation
import FretmapCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let photoBooth = PhotoBoothWindow()
    private let capture = WindowCapture()
    private let mic = MicInput()
    private let session = Session()
    private let recorder = Recorder()
    private let panel = OverlayPanel()
    private var overlay: OverlayView { panel.overlay }

    private var statusItem: NSStatusItem?
    private var window: PhotoBoothWindow.State?
    private var busy = false // counting down, or marking
    private var micProblem: String?
    private var frames = 0, fps = 0, fpsSince = Date()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Look.registerFont()
        makeMenu()
        photoBooth.onChange = { [weak self] in self?.follow($0) }
        capture.onSight = { [weak self] in self?.show($0) }
        capture.onError = { [weak self] in self?.say($0) }
        session.onChange = { [weak self] in guard let self else { return }; overlay.music = session.music }
        mic.onHeard = { [weak self] in self?.session.hear($0) }
        mic.onError = { [weak self] in self?.micProblem = $0.isEmpty ? nil : $0; self?.overlay.remark = self?.micProblem }
        mic.strictness = session.strictness
        recorder.onStop = { [weak self] _ in self?.endRecording() }

        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        photoBooth.open()
        photoBooth.startFollowing()
        mic.start()
    }

    // MARK: following Photo Booth

    private func follow(_ new: PhotoBoothWindow.State?) {
        window = new
        guard let new else {
            panel.endMarking()
            panel.orderOut(nil)
            capture.stop()
            if recorder.isRecording { endRecording() }
            return
        }
        if panel.frame != new.frame {
            panel.setFrame(new.frame, display: true)
            recorder.follow(new.frame)
        }
        // step aside when something else covers Photo Booth
        if new.covered { panel.orderOut(nil) } else if !panel.isVisible { panel.orderFrontRegardless() }

        guard CGPreflightScreenCaptureAccess() else {
            overlay.message = "allow Fretmap in System Settings > Privacy & Security > Screen Recording, then reopen it"
            return
        }
        capture.watch(windowID: new.id, size: new.frame.size)
    }

    private func show(_ sight: Sight) {
        frames += 1
        let elapsed = Date().timeIntervalSince(fpsSince)
        if elapsed >= 1 { fps = Int((Double(frames) / elapsed).rounded()); frames = 0; fpsSince = Date() }
        if !busy { overlay.message = nil }
        overlay.sight = sight
        session.see(sight)
        overlay.music = session.music
    }

    private func say(_ text: String) {
        overlay.message = text
    }
    /// A remark that goes away by itself.
    private func remark(_ text: String) {
        overlay.remark = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.overlay.remark == text { self?.overlay.remark = self?.micProblem }
        }
    }

    /// Time to put the mouse down and pick up the guitar.
    private func countdown(_ what: String, then act: @escaping () -> Void) {
        guard !busy else { return }
        busy = true
        func tick(_ n: Int) {
            if n == 0 { busy = false; overlay.message = nil; act(); return }
            overlay.message = "\(what)  \(n)"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { tick(n - 1) }
        }
        tick(3)
    }

    // MARK: actions

    @objc private func markNeck() {
        guard window != nil else { photoBooth.open(); return }
        countdown("show the whole neck up to the 12th fret, and hold still") { [weak self] in
            self?.capture.takeStill { still in
                guard let self, let still else { self?.remark("no picture from Photo Booth yet. try again"); return }
                self.panel.beginMarking(on: still) { neck in
                    guard let neck else { return }
                    self.capture.follow(neck, on: still) { ok in
                        if !ok { self.remark("not enough detail on the neck to follow. try more light, closer to the camera") }
                    }
                }
            }
        }
    }

    @objc private func takePhoto() {
        countdown("photo in") { [weak self] in
            // give the screen a moment to lose the countdown
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                guard let self, let id = self.window?.id else { return }
                Task {
                    do {
                        let url = try await self.recorder.photo(of: id, labels: CGWindowID(self.panel.windowNumber))
                        self.remark("saved \(url.lastPathComponent) in Movies/Fretmap")
                    } catch { self.remark("photo not saved: \(error.localizedDescription)") }
                }
            }
        }
    }

    @objc private func toggleRecording() {
        if recorder.isRecording { return endRecording() }
        countdown("recording in") { [weak self] in
            guard let self, let id = self.window?.id else { return }
            Task {
                do {
                    self.mic.onBuffer = try await self.recorder.start(id, labels: CGWindowID(self.panel.windowNumber))
                    self.showIcon()
                } catch { self.remark("can't record: \(error.localizedDescription)") }
            }
        }
    }

    private func endRecording() {
        mic.onBuffer = nil
        Task {
            do { if let url = try await recorder.stop() { remark("saved \(url.lastPathComponent) in Movies/Fretmap") } }
            catch { remark("recording not saved: \(error.localizedDescription)") }
            showIcon()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard recorder.isRecording else { return .terminateNow }
        mic.onBuffer = nil
        Task { _ = try? await recorder.stop(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    @objc private func openPhotoBooth() { photoBooth.open() }
    @objc private func startOver() { session.startOver() }
    @objc private func openFolder() { if let u = try? Recorder.folder() { NSWorkspace.shared.open(u) } }
    @objc private func setFeeling(_ i: NSMenuItem) { session.feeling = i.representedObject as? Mood }
    @objc private func setKey(_ i: NSMenuItem) { session.lockedKey = i.representedObject as? Key }
    @objc private func setStrictness(_ i: NSMenuItem) {
        guard let s = i.representedObject as? Strictness else { return }
        session.strictness = s; mic.strictness = s
    }
    @objc private func toggleLayer(_ i: NSMenuItem) {
        guard let l = i.representedObject as? OverlayView.Layer else { return }
        if overlay.switchedOff.contains(l) { overlay.switchedOff.remove(l) } else { overlay.switchedOff.insert(l) }
    }

    // MARK: menu

    private func makeMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem?.menu = menu
        showIcon()
    }
    private func showIcon() {
        statusItem?.button?.image = NSImage(systemSymbolName: recorder.isRecording ? "record.circle" : "guitars",
                                            accessibilityDescription: recorder.isRecording ? "Fretmap, recording" : "Fretmap")
    }

    /// Built fresh each time it opens, so ticks are always right.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ action: Selector?, on: Bool = false, _ value: Any? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.state = on ? .on : .off; i.representedObject = value
            return i
        }
        func sub(_ title: String, _ items: [NSMenuItem]) {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""), m = NSMenu()
            items.forEach(m.addItem); i.submenu = m; menu.addItem(i)
        }
        menu.addItem(item("Mark Neck…", #selector(markNeck)))
        menu.addItem(.separator())
        sub("Feeling", [item("All", #selector(setFeeling), on: session.feeling == nil)]
            + Mood.allCases.map { item($0.rawValue.capitalized, #selector(setFeeling), on: session.feeling == $0, $0) })
        sub("Key", [item("Auto", #selector(setKey), on: session.lockedKey == nil), .separator()]
            + Key.all.map { item($0.name, #selector(setKey), on: session.lockedKey == $0, $0) })
        sub("Strictness", Strictness.allCases.map { item($0.rawValue.capitalized, #selector(setStrictness), on: session.strictness == $0, $0) })
        sub("Show", OverlayView.Layer.allCases.map { item($0.rawValue, #selector(toggleLayer), on: !overlay.switchedOff.contains($0), $0) })
        menu.addItem(item("New Song", #selector(startOver)))
        menu.addItem(.separator())
        menu.addItem(item("Take Photo", #selector(takePhoto)))
        menu.addItem(item(recorder.isRecording ? "Stop Recording" : "Record", #selector(toggleRecording)))
        menu.addItem(item("Open Saved Files", #selector(openFolder)))
        menu.addItem(.separator())
        menu.addItem(item("Open Photo Booth", #selector(openPhotoBooth)))
        menu.addItem(NSMenuItem(title: "Speed: \(fps) pictures a second", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Quit Fretmap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }
}

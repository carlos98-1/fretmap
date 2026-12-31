import AppKit

// `Fretmap --snapshot file.png` draws the overlay with made-up hands and quits,
// so the look can be checked on a machine without Photo Booth.
if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 {
    MainActor.assumeIsolated { exit(Snapshot.write(to: CommandLine.arguments[i + 1]) ? 0 : 1) }
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory) // lives in the menu bar, no Dock icon
NSApplication.shared.run()

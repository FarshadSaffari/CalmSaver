import AppKit
import CalmCore

/// The settings page in a normal window. Closing it only hides it.
final class SettingsWindow: NSWindow, NSWindowDelegate {
    private struct Command: Encodable { let type: String }

    let page: WebPage
    var onOpen: () -> Void = {}

    init() {
        let size = NSSize(width: 1080, height: 720)
        page = WebPage(path: "settings/index.html", frame: NSRect(origin: .zero, size: size))
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        title = "CalmSaver"
        minSize = NSSize(width: 920, height: 620)
        appearance = NSAppearance(named: .darkAqua)
        backgroundColor = NSColor(red: 0.055, green: 0.059, blue: 0.063, alpha: 1)
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        delegate = self
        contentView = page.webView
        center()
        page.onReady = { [weak self] in
            guard let self else { return }
            onOpen()
            page.post(Command(type: isVisible ? "resumePreview" : "pausePreview"))
        }
    }

    func open() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        onOpen()
        page.post(Command(type: "resumePreview"))
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        page.post(Command(type: "pausePreview"))
        orderOut(nil)
        return false
    }
}

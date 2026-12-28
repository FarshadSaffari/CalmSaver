import AppKit
import CalmCore

private struct ShowMessage: Encodable {
    let type: String
    let fadeInMs: Int
    let sceneId: String
    let sceneParams: [String: Double]
    let overlay: OverlayConfig
    let targetFps: Int
    let renderScale: Double
    let sceneDefaultScale: Double
}

private struct SimpleMessage: Encodable {
    let type: String
    var durationMs: Int?
}

/// Covers one display until it wakes, then closes. It never takes the keyboard from the app in use.
final class OverlayPanel: NSPanel {
    struct Look {
        let monitor: MonitorConfig
        let fadeInMs: Int
        let targetFps: Int
        let renderScale: Double
        let sceneDefaultScale: Double
    }

    let page: WebPage
    var onDismiss: () -> Void = {}
    var onClosed: () -> Void = {}
    private var look: Look?
    private var shouldShow = false
    private var hideWork: DispatchWorkItem?

    init(frame: NSRect) {
        page = WebPage(path: "saver/index.html", frame: NSRect(origin: .zero, size: frame.size))
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .black
        isOpaque = true
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = page.webView

        page.onReady = { [weak self] in
            guard let self else { return }
            if shouldShow { sendLook(type: "show", fadeInMs: look?.fadeInMs ?? 0) } else { page.post(SimpleMessage(type: "pause")) }
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown { onDismiss() }
        super.sendEvent(event)
    }

    func show(_ look: Look, frame: NSRect) {
        self.look = look
        shouldShow = true
        hideWork?.cancel()
        setFrame(frame, display: true)
        orderFrontRegardless()
        sendLook(type: "show", fadeInMs: look.fadeInMs)
    }

    func update(_ look: Look) {
        self.look = look
        if shouldShow { sendLook(type: "updateConfig", fadeInMs: 0) }
    }

    func fadeOut(ms: Int) {
        shouldShow = false
        page.post(SimpleMessage(type: "fadeOut", durationMs: max(50, ms)))
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.closeNow() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(max(60, ms + 40)), execute: work)
    }

    func closeNow() {
        shouldShow = false
        hideWork?.cancel()
        close()
        onClosed()
    }

    private func sendLook(type: String, fadeInMs: Int) {
        guard let look else { return }
        page.post(ShowMessage(
            type: type, fadeInMs: fadeInMs, sceneId: look.monitor.sceneId,
            sceneParams: look.monitor.sceneParams[look.monitor.sceneId] ?? [:], overlay: look.monitor.overlay,
            targetFps: look.targetFps, renderScale: look.renderScale, sceneDefaultScale: look.sceneDefaultScale))
    }
}

/// Shows a display's number for a moment.
final class IdentifyPanel: NSPanel {
    init(number: Int, name: String, screenFrame: NSRect) {
        let size = NSSize(width: 260, height: 170)
        super.init(contentRect: NSRect(x: screenFrame.midX - size.width / 2, y: screenFrame.midY - size.height / 2,
                                       width: size.width, height: size.height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        backgroundColor = NSColor(white: 0.055, alpha: 0.96)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        let digit = NSTextField(labelWithString: "\(number)")
        digit.font = .systemFont(ofSize: 78, weight: .light)
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 14)
        label.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [digit, label])
        stack.orientation = .vertical
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 20, right: 16)
        contentView = stack

        orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.orderOut(nil) }
    }
}

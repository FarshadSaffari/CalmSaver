import AppKit
import CalmCore

private struct StatePayload: Encodable {
    let displays: [DisplaySnapshot]
    let config: AppConfig
    let scenes: [SceneManifest]
    let version: String
    let hotkeyRegistered: Bool
    let hotkeyLabel: String
}

private struct StatusPayload: Encodable {
    let displays: [DisplaySnapshot]
    let globalPaused: Bool
    let startWithWindows: Bool
    let hotkeyRegistered: Bool
    let hotkeyLabel: String
}

private struct Message<Payload: Encodable>: Encodable {
    let type: String
    let payload: Payload
}

private struct UpdateMessage: Encodable {
    let type = "updateResult"
    let status: String
    var version: String?
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    private static let tickSeconds = 0.15
    private static let statusPushMs = 900
    private static let focusSettleMs = 1000
    private static let releasesAPI = URL(string: "https://api.github.com/repos/FarshadSaffari/CalmSaver/releases?per_page=20")!
    // The page sends only a key, so it can never make the app open any other address.
    private static let links = [
        "website": "https://www.farshad-saffari.com/",
        "about": "https://www.farshad-saffari.com/index.php/aboutme/",
        "project": "https://www.farshad-saffari.com/index.php/portfolio/calmsaver/",
        "source": "https://github.com/FarshadSaffari/CalmSaver",
        "releases": "https://github.com/FarshadSaffari/CalmSaver/releases",
    ]

    let store: ConfigStore
    private(set) var config: AppConfig
    let scenes = SceneCatalog.load(from: WebPage.webRoot.appendingPathComponent("scenes"))
    private(set) var displays: [Display] = []
    // The settings window and the overlays exist only while they are on screen. Each one needs a browser,
    // and the browser is most of the memory CalmSaver uses.
    private(set) var overlays: [String: OverlayPanel] = [:]
    private(set) var settings: SettingsWindow?
    private var settingsFrame: NSRect?

    private let tracker = IdleTracker()
    private let guards = Guards()
    private let input = InputWatcher()
    private lazy var hotkey: Hotkey = Hotkey { [weak self] in self?.sleepIdleOrWake() }
    private var focusedKey: String?
    private var ignoreFocusUntilMs = 0
    private var snapshots: [DisplaySnapshot] = []
    private var lastPushMs = 0
    private var isLocked = false
    private var timer: Timer?
    private var identifyPanels: [IdentifyPanel] = []

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let sleepItem = NSMenuItem(title: "", action: #selector(AppDelegate.sleepIdleOrWake), keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "Pause all screensavers", action: #selector(AppDelegate.togglePause), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at login", action: #selector(AppDelegate.toggleLogin), keyEquivalent: "")

    init(store: ConfigStore = ConfigStore()) {
        self.store = store
        config = store.load()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isFirstRun = !store.exists
        config.startWithWindows = LoginItem.isEnabled
        refreshDisplays()
        buildMenus()
        hotkey.setEnabled(config.hotkeyEnabled)
        updateMenu()
        observeSystem()

        let timer = Timer(timeInterval: Self.tickSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common) // Keeps running while a menu is open.
        self.timer = timer
        if isFirstRun || !config.startMinimizedToTray { openSettings() }
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSettings()
        return false
    }

    // MARK: Loop

    private var nowMs: Int { Int(ProcessInfo.processInfo.systemUptime * 1000) }

    private func tick(forcePush: Bool = false) {
        guard !isLocked else { return }
        let now = nowMs
        if input.poll() || focusedKey == nil { focusedKey = Guards.focusedDisplay(displays) }
        // Closing settings can move the focus to a window behind a screensaver. Nobody chose that display,
        // so the click or key that did it counts for the display with the cursor.
        let chosenKey = now >= ignoreFocusUntilMs ? focusedKey : nil
        let cursor = input.cursor
        let result = tracker.update(IdleInput(
            nowMs: now, displays: displays, config: config, cursor: cursor,
            cursorKey: displays.first { $0.frame.contains(cursor) }?.key,
            focusedKey: chosenKey, inputCount: input.count,
            blockReasons: guards.reasons(displays, config.guards, nowMs: now)))

        result.toSleep.forEach { showOverlay(on: $0, fadeInMs: config.fadeInMs) }
        result.toWake.forEach { overlays[$0.key]?.fadeOut(ms: config.fadeOutMs) }
        snapshots = result.snapshots
        if settings != nil && (forcePush || now - lastPushMs >= Self.statusPushMs) {
            lastPushMs = now
            pushStatus()
        }
    }

    private func showOverlay(on display: Display, fadeInMs: Int) {
        guard let screen = Displays.screen(for: display) else { return }
        let overlay = overlays[display.key] ?? OverlayPanel(frame: screen.frame)
        overlay.onDismiss = { [weak self] in
            guard let self else { return }
            tracker.wake(display.key, nowMs: nowMs)
            tick(forcePush: true)
        }
        overlay.onClosed = { [weak self] in self?.overlays[display.key] = nil }
        overlays[display.key] = overlay
        overlay.show(look(for: display.key, fadeInMs: fadeInMs), frame: screen.frame)
    }

    private func look(for key: String, fadeInMs: Int = 0) -> OverlayPanel.Look {
        let monitor = config.monitor(key)
        return OverlayPanel.Look(
            monitor: monitor, fadeInMs: fadeInMs, targetFps: config.targetFps, renderScale: config.renderScale,
            sceneDefaultScale: scenes.first { $0.id == monitor.sceneId }?.defaultRenderScale ?? 1)
    }

    private func updateSleepingOverlays() {
        for key in tracker.sleeping { overlays[key]?.update(look(for: key)) }
    }

    // MARK: System changes

    private func observeSystem() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.displaysChanged() } }

        let system = DistributedNotificationCenter.default()
        system.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setLocked(true) }
        }
        system.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setLocked(false) }
        }
    }

    private func setLocked(_ locked: Bool) {
        isLocked = locked
        tracker.wakeAll(nowMs: nowMs)
        if locked { overlays.values.forEach { $0.closeNow() } } else { tick(forcePush: true) }
    }

    private func refreshDisplays() {
        displays = Displays.current()
        for display in displays where config.monitors[display.key] == nil { config.monitors[display.key] = MonitorConfig() }
        guards.invalidate()
        focusedKey = nil
    }

    private func displaysChanged() {
        refreshDisplays()
        let present = Set(displays.map(\.key))
        for (key, overlay) in overlays where !present.contains(key) { overlay.closeNow() }
        for display in displays where tracker.sleeping.contains(display.key) { showOverlay(on: display, fadeInMs: 0) }
        tick(forcePush: true)
        pushState()
    }

    // MARK: Actions

    @objc func openSettings() {
        refreshDisplays()
        let window = settings ?? makeSettings()
        settings = window
        window.open()
    }

    @objc func sleepIdleOrWake() {
        guard !isLocked else { return }
        if tracker.sleeping.isEmpty {
            let cursor = input.cursor
            let active = displays.first { $0.frame.contains(cursor) }?.key ?? focusedKey
            tracker.forceSleepIdle(displays, config: config, activeKey: active, nowMs: nowMs)
        } else {
            tracker.wakeAll(nowMs: nowMs)
        }
        tick(forcePush: true)
    }

    @objc private func togglePause() {
        config.globalPaused.toggle()
        saveAndRefresh()
    }

    @objc private func toggleLogin() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
        config.startWithWindows = LoginItem.isEnabled
        saveAndRefresh()
        pushState()
    }

    @objc private func identify() {
        identifyPanels = displays.compactMap { display in
            Displays.screen(for: display).map { IdentifyPanel(number: display.index, name: display.name, screenFrame: $0.frame) }
        }
    }

    func preview(_ key: String) {
        tracker.forcePreview(key, nowMs: nowMs)
        tick(forcePush: true)
    }

    private func saveAndRefresh() {
        store.save(config)
        updateMenu()
        tick(forcePush: true)
    }

    // MARK: Settings page

    private func makeSettings() -> SettingsWindow {
        let window = SettingsWindow()
        window.onOpen = { [weak self] in self?.pushState() }
        window.onClosed = { [weak self, weak window] in
            guard let self, let window else { return }
            settingsFrame = window.frame
            settings = nil
            ignoreFocusUntilMs = nowMs + Self.focusSettleMs
            DispatchQueue.main.async { withExtendedLifetime(window) {} } // AppKit still uses it until this turn ends.
        }
        window.page.onMessage = { [weak self] in self?.handle($0) }
        if let settingsFrame { window.setFrame(settingsFrame, display: false) }
        return window
    }

    private func pushState() {
        guard let settings else { return }
        if snapshots.map(\.monitorKey) != displays.map(\.key) {
            snapshots = displays.map {
                let monitor = config.monitor($0.key)
                return DisplaySnapshot($0, state: monitor.enabled ? "active" : "disabled", idleSeconds: 0,
                                       timeoutSeconds: monitor.timeoutSeconds, blockReason: nil)
            }
        }
        settings.page.post(Message(type: "state", payload: StatePayload(
            displays: snapshots, config: config, scenes: scenes, version: Self.version,
            hotkeyRegistered: hotkey.isRegistered, hotkeyLabel: Hotkey.label)))
    }

    private func pushStatus() {
        settings?.page.post(Message(type: "statusUpdate", payload: StatusPayload(
            displays: snapshots, globalPaused: config.globalPaused, startWithWindows: config.startWithWindows,
            hotkeyRegistered: hotkey.isRegistered, hotkeyLabel: Hotkey.label)))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ value: Any?) -> T? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func handle(_ message: [String: Any]) {
        let key = message["monitorKey"] as? String ?? ""
        switch message["type"] as? String {
        case "ready":
            pushState()
        case "updateMonitorConfig":
            guard displays.contains(where: { $0.key == key }), let monitor = decode(MonitorConfig.self, message["monitorConfig"]) else { return }
            config.monitors[key] = monitor
            applyChange()
        case "applyTimeoutToAll":
            guard let seconds = message["timeoutSeconds"] as? Int else { return }
            for display in displays {
                config.monitors[display.key, default: MonitorConfig()].timeoutSeconds = clamp(seconds, 5, 14400)
                config.monitors[display.key]?.useSecondsUnit = message["useSecondsUnit"] as? Bool ?? false
            }
            applyChange()
            pushState()
        case "applyStyleToAll":
            guard let source = decode(MonitorConfig.self, message["monitorConfig"]) else { return }
            for display in displays {
                var monitor = config.monitor(display.key)
                monitor.sceneId = source.sceneId
                monitor.overlay = source.overlay
                monitor.sceneParams.merge(source.sceneParams) { _, new in new }
                config.monitors[display.key] = monitor
            }
            applyChange()
            pushState()
        case "updateGuards":
            guard let new = decode(GuardConfig.self, message["guards"]) else { return }
            config.guards = new
            guards.invalidate()
            applyChange()
        case "updateGeneral":
            updateGeneral(message)
        case "previewDisplay":
            if displays.contains(where: { $0.key == key }) { preview(key) }
        case "sleepIdleNow":
            sleepIdleOrWake()
        case "identifyDisplays":
            identify()
        case "refreshDisplays":
            displaysChanged()
        case "togglePause":
            togglePause()
        case "openLink":
            if let link = Self.links[message["link"] as? String ?? ""], let url = URL(string: link) { NSWorkspace.shared.open(url) }
        case "checkForUpdates":
            checkForUpdates()
        default:
            break
        }
    }

    private func updateGeneral(_ message: [String: Any]) {
        func flag(_ name: String) -> Bool { message[name] as? Bool ?? false }
        LoginItem.setEnabled(flag("startWithWindows"))
        config.startWithWindows = LoginItem.isEnabled
        config.startMinimizedToTray = flag("startMinimizedToTray")
        config.hotkeyEnabled = flag("hotkeyEnabled")
        config.fadeInMs = message["fadeInMs"] as? Int ?? config.fadeInMs
        config.fadeOutMs = message["fadeOutMs"] as? Int ?? config.fadeOutMs
        config.targetFps = message["targetFps"] as? Int ?? config.targetFps
        config.renderScale = message["renderScale"] as? Double ?? config.renderScale
        config.normalize()
        hotkey.setEnabled(config.hotkeyEnabled)
        applyChange()
    }

    private func applyChange() {
        store.save(config)
        updateMenu()
        updateSleepingOverlays()
        pushStatus()
    }

    private func checkForUpdates() {
        let current = Self.version
        var request = URLRequest(url: Self.releasesAPI, timeoutInterval: 10)
        request.setValue("CalmSaver", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let result: UpdateMessage
            do {
                guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let newer = try Updates.newer(in: data, than: current)
                result = UpdateMessage(status: newer == nil ? "current" : "available", version: newer)
            } catch {
                result = UpdateMessage(status: "failed")
            }
            DispatchQueue.main.async { self.settings?.page.post(result) }
        }.resume()
    }

    // MARK: Menus

    private func buildMenus() {
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open CalmSaver settings", action: #selector(openSettings), keyEquivalent: ",")
        let numbers = NSMenuItem(title: "Identify displays", action: #selector(identify), keyEquivalent: "")
        for item in [open, sleepItem, pauseItem, NSMenuItem.separator(), numbers, loginItem, NSMenuItem.separator()] {
            if !item.isSeparatorItem { item.target = self }
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem(title: "Quit CalmSaver", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        statusItem.button?.image = Self.menuBarIcon()
        statusItem.button?.setAccessibilityLabel("CalmSaver")

        // Keyboard shortcuts while the settings window is in front.
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        appMenu.addItem(NSMenuItem(title: "Quit CalmSaver", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = editMenu
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func updateMenu() {
        pauseItem.state = config.globalPaused ? .on : .off
        loginItem.state = config.startWithWindows ? .on : .off
        let shortcut = !config.hotkeyEnabled ? "" : hotkey.isRegistered ? " (\(Hotkey.label))" : " (shortcut unavailable)"
        sleepItem.title = "Sleep inactive displays now\(shortcut)"
    }

    private static func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            for (width, height) in [(16.0, 14.0), (10.5, 9.0), (4.6, 3.8)] {
                let ring = NSBezierPath(ovalIn: NSRect(x: 9 - width / 2, y: 9 - height / 2, width: width, height: height))
                ring.lineWidth = 1.2
                ring.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

import AppKit
import CalmCore
import Metal

/// Runs the real app with a temporary settings file: every scene, the settings page, sleeping and waking.
@MainActor
final class SelfTest {
    let delegate: AppDelegate
    private let folder: URL
    private var failures = 0
    private var hasWebGL = false

    init(folder: String) {
        setvbuf(stdout, nil, _IOLBF, 0)
        WebPage.recordsProblems = true
        self.folder = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        let settings = FileManager.default.temporaryDirectory.appendingPathComponent("calmsaver-\(UUID().uuidString)/config.json")
        let store = ConfigStore(url: settings)
        var config = AppConfig()
        config.globalPaused = true // Nothing sleeps on its own until the idle test.
        config.guards.pauseOnFullscreenApp = false
        store.save(config)
        delegate = AppDelegate(store: store)
    }

    func start() {
        Task { @MainActor in
            await run()
            await checkBrowserEnds()
            print(failures == 0 ? "SELF-TEST PASS" : "SELF-TEST FAIL: \(failures) problem(s)")
            exit(failures == 0 ? 0 : 1)
        }
    }

    private func check(_ ok: Bool, _ what: String) {
        print("\(ok ? "ok  " : "FAIL") \(what)")
        if !ok { failures += 1 }
    }

    private func run() async {
        await pause(2)
        check(!delegate.displays.isEmpty, "displays: " + delegate.displays.map { "\($0.index) \($0.name) \($0.frame) \($0.refreshHz) Hz" }.joined(separator: "; "))
        check(delegate.scenes.count == 8, "scenes: \(delegate.scenes.count)")

        memory("after the start")
        delegate.openSettings()
        await pause(3)
        guard let settings = delegate.settings else { return check(false, "settings window opens") }
        check(settings.isVisible && settings.page.isReady, "settings window is open and loaded")
        for tab in ["display", "scene", "guards", "about"] {
            await evaluate(settings.page, "document.querySelector('[data-tab=\(tab)]').click()")
            await pause(0.6)
            await save(settings.page, "settings-\(tab)")
        }
        let cards = await evaluate(settings.page, "document.querySelectorAll('.scene-card').length") as? Int
        check(cards == 8, "scene cards in settings: \(cards ?? -1)")
        let version = await evaluate(settings.page, "document.getElementById('about-version').textContent") as? String
        check(version == AppDelegate.version, "version shown: \(version ?? "none")")

        let graphics = await evaluate(settings.page, """
        (() => { const gl = document.createElement('canvas').getContext('webgl2'); if (!gl) return 'none';
          const info = gl.getExtension('WEBGL_debug_renderer_info'); return String(gl.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER)); })()
        """) as? String ?? "unknown"
        let metal = MTLCreateSystemDefaultDevice()?.name ?? "none"
        hasWebGL = !["none", "null", "unknown"].contains(graphics)
        print("graphics: WebGL2 = \(graphics), Metal = \(metal)")
        guard let display = delegate.displays.first else { return }
        let key = display.key
        for scene in delegate.scenes {
            await evaluate(settings.page, "[...document.querySelectorAll('.scene-card')].find((c) => c.textContent.includes('\(scene.name)')).click()")
            await pause(0.3)
            check(delegate.config.monitor(key).sceneId == scene.id, "picking \(scene.name) in settings is saved")
            delegate.preview(key)
            await pause(1.6)
            // Virtual Macs show WebGL as black on screen, so this reads what the scene drew. Real Macs show both.
            let onScreen = capture("screen-\(scene.id)")
            let lit = await drawn(delegate.overlays[key]?.page, "scene-\(scene.id)")
            print(String(format: "graphics: %@ drew %.1f%%, the screen shows %.1f%%", scene.name, lit, onScreen))
            if !hasWebGL {
                print("skip \(scene.name): this machine has no WebGL2")
            } else {
                check(lit > 1, String(format: "%@ draws on the display (%.1f%% lit)", scene.name, lit))
            }
        }

        memory("settings and one scene open")
        await describe(settings.page, "settings")
        await compareWithPlainPicture(delegate.overlays[key]?.page)
        if let page = delegate.overlays[key]?.page { await describe(page, "overlay") }

        guard let overlay = delegate.overlays[key], let screen = NSScreen.screens.first else { return }
        check(overlay.isVisible && overlay.frame == screen.frame, "overlay covers the display: \(overlay.frame)")
        check(!overlay.isKeyWindow, "overlay does not take the keyboard")
        capture("screen-asleep")
        await moveCursor()
        check(!isAsleep(key), "moving the pointer wakes the display")

        // Sleep on its own after the shortest timeout, then wake again.
        await evaluate(settings.page, "document.getElementById('btn-pause').click()")
        await evaluate(settings.page, "(() => { const i = document.getElementById('num-timeout'); document.getElementById('unit-sec').click(); i.value = 5; i.dispatchEvent(new Event('change')); })()")
        await pause(0.5)
        check(delegate.config.monitor(key).timeoutSeconds == 5 && !delegate.config.globalPaused, "timeout of 5 seconds is saved")
        await moveCursor()
        await pause(3)
        check(!isAsleep(key), "still awake after 3 seconds")
        await pause(4.5)
        check(isAsleep(key), "sleeps on its own after 5 seconds")
        await moveCursor()
        check(!isAsleep(key), "wakes again")
        await evaluate(settings.page, "document.getElementById('btn-pause').click()")
        await pause(0.3)
        settings.performClose(nil)
        check(delegate.settings == nil, "closing settings closes the window")
        check(ConfigStore(url: delegate.store.url).load() == delegate.config, "settings file reads back the same")
    }

    private func isAsleep(_ key: String) -> Bool { delegate.overlays[key]?.isVisible == true }

    /// Nothing is on screen: the pages must be gone, and come back each time they are needed.
    private func checkBrowserEnds() async {
        guard let key = delegate.displays.first?.key else { return }
        check(delegate.settings == nil && delegate.overlays.isEmpty, "every window is closed")
        await pause(6)
        let left = memory("waiting")
        check(!left.contains { $0.contains("WebContent") }, "no page is left in memory: \(left)")
        for turn in 1...4 {
            delegate.preview(key)
            await pause(2.5)
            let frames = await evaluate(delegate.overlays[key]?.page, "calmFrames") as? Int ?? 0
            check(isAsleep(key) && (frames > 0 || !hasWebGL), "sleep \(turn) after the browser ended draws (\(frames) frames)")
            delegate.sleepIdleOrWake()
            await pause(1)
            check(delegate.overlays.isEmpty, "and wake \(turn) closes the overlay")
        }
        delegate.preview(key) // Woken while the page still loads.
        await pause(0.05)
        delegate.sleepIdleOrWake()
        delegate.openSettings() // Closed while it still loads.
        await pause(0.05)
        delegate.settings?.performClose(nil)
        await pause(2)
        delegate.openSettings()
        await pause(3)
        let cards = await evaluate(delegate.settings?.page, "document.querySelectorAll('.scene-card').length") as? Int
        check(cards == 8, "settings open again with every scene: \(cards ?? -1)")
        delegate.settings?.performClose(nil)
        await pause(6)
        let leftAgain = memory("waiting again")
        check(!leftAgain.contains { $0.contains("WebContent") }, "no page is left again: \(leftAgain)")
    }

    /// Prints the memory of the app and of all WebKit processes, as Activity Monitor counts it. Returns the names of WebKit's.
    @discardableResult private func memory(_ when: String) -> [String] {
        // top knows the memory but cuts names off, ps knows the full names.
        let sizes = Dictionary(columns("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"]), uniquingKeysWith: { first, _ in first })
        let rows = columns("/bin/ps", ["-axo", "pid=,comm="])
            .filter { $0.0 == "\(getpid())" || $0.1.contains("com.apple.WebKit") }
            .map { (name: $0.1.components(separatedBy: "/").last ?? $0.1, size: sizes[$0.0] ?? "ended") }
        print("memory: \(when): " + rows.map { "\($0.name) \($0.size)" }.joined(separator: ", "))
        return rows.map(\.name).filter { $0.contains("WebKit") }
    }

    /// Runs a command and splits each line of its answer after the first word.
    private func columns(_ command: String, _ arguments: [String]) -> [(String, String)] {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = arguments
        process.standardOutput = pipe
        try? process.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return text.split(separator: "\n").compactMap { line in
            let words = line.split(separator: " ", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return words.count == 2 ? (words[0], words[1]) : nil
        }
    }

    /// Shows whether this machine can put any WebGL picture on its screen, next to a normal one.
    private func compareWithPlainPicture(_ page: WebPage?) async {
        guard let page else { return }
        for kind in ["2d", "webgl2", "webgl"] {
            await evaluate(page, """
            (() => { document.getElementById('calm-test')?.remove(); const c = document.createElement('canvas'); c.id = 'calm-test';
              c.width = 600; c.height = 400; c.style.cssText = 'position:fixed;left:100px;top:100px;width:600px;height:400px;z-index:99';
              const g = c.getContext('\(kind)', {}); document.body.append(c);
              const paint = () => { if ('\(kind)' === '2d') { g.fillStyle = 'red'; g.fillRect(0, 0, 600, 400); }
                else { g.clearColor(1, 0, 0, 1); g.clear(g.COLOR_BUFFER_BIT); } if (c.isConnected) requestAnimationFrame(paint); };
              paint(); })()
            """)
            await pause(1)
            print(String(format: "graphics: plain red %@ picture, the screen shows %.1f%%", kind, capture("plain-\(kind)")))
        }
        await evaluate(page, "document.getElementById('calm-test').remove()")
    }

    private func describe(_ page: WebPage, _ name: String) async {
        let state = await evaluate(page, """
        JSON.stringify({ visible: document.visibilityState, frames: calmFrames, problems: calmProblems.slice(0, 6),
          contexts: calmContexts.map((gl) => gl && ({ lost: gl.isContextLost(), error: gl.getError(), program: !!gl.getParameter(gl.CURRENT_PROGRAM), size: [gl.canvas.width, gl.canvas.height, gl.canvas.clientWidth, gl.canvas.clientHeight] })) })
        """) as? String
        print("graphics: \(name) page \(state ?? "gave no answer")")
    }

    private func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    private func moveCursor() async {
        let center = CGPoint(x: 300, y: 300)
        CGWarpMouseCursorPosition(center)
        await pause(1.2)
        CGWarpMouseCursorPosition(CGPoint(x: center.x + 80, y: center.y + 60))
        await pause(1)
    }

    @discardableResult private func evaluate(_ page: WebPage?, _ script: String) async -> Any? {
        guard let page else { return nil }
        do { return try await page.webView.evaluateJavaScript("(() => { const r = (\(script)); return r === undefined ? null : r; })()") } catch {
            check(false, "script failed: \(error.localizedDescription) in \(script.prefix(80))")
            return nil
        }
    }

    private func save(_ page: WebPage?, _ name: String) async {
        guard let image = try? await page?.webView.takeSnapshot(configuration: nil),
              let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { return }
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// Saves a picture of the real screen and returns how much of it is lit, in percent.
    @discardableResult private func capture(_ name: String) -> Double {
        let file = folder.appendingPathComponent("\(name).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", file.path]
        try? process.run()
        process.waitUntilExit()
        return lit(try? Data(contentsOf: file))
    }

    /// Reads the scene's canvas right after it was drawn, saves it and returns how much of it is lit, in percent.
    private func drawn(_ page: WebPage?, _ name: String) async -> Double {
        guard let page else { return 0 }
        await evaluate(page, "window.calmPicture = '', window.calmWantsPicture = 8")
        await pause(0.8)
        let address = await evaluate(page, "window.calmPicture") as? String ?? ""
        let data = address.split(separator: ",").last.flatMap { Data(base64Encoded: String($0)) }
        try? data?.write(to: folder.appendingPathComponent("\(name).png"))
        return lit(data)
    }

    private func lit(_ picture: Data?) -> Double {
        guard let picture, let bitmap = NSBitmapImageRep(data: picture) else { return 0 }
        var lit = 0, total = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 5) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 5) {
                total += 1
                if (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0) > 0.2 { lit += 1 }
            }
        }
        return 100 * Double(lit) / Double(max(total, 1))
    }
}

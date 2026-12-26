import XCTest
@testable import CalmCore

final class CalmCoreTests: XCTestCase {
    private let main = Display(id: 1, key: "MAIN", index: 1, name: "Main", isPrimary: true,
                               frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), refreshHz: 60)
    private let side = Display(id: 2, key: "SIDE", index: 2, name: "Side", isPrimary: false,
                               frame: CGRect(x: 2560, y: 0, width: 1920, height: 1080), refreshHz: 60)

    private func config(timeout: Int = 10) -> AppConfig {
        var config = AppConfig()
        for key in ["MAIN", "SIDE"] {
            config.monitors[key] = MonitorConfig()
            config.monitors[key]?.timeoutSeconds = timeout
        }
        return config
    }

    private func input(_ ms: Int, x: Double = 500, cursorKey: String = "MAIN", focused: String = "MAIN", count: Int = 0,
                       config: AppConfig? = nil, blocked: [String: String] = [:]) -> IdleInput {
        IdleInput(nowMs: ms, displays: [main, side], config: config ?? self.config(), cursor: CGPoint(x: x, y: 500),
                  cursorKey: cursorKey, focusedKey: focused, inputCount: count, blockReasons: blocked)
    }

    func testTypingOnMainSleepsOnlyTheSideDisplay() {
        let tracker = IdleTracker()
        _ = tracker.update(input(0))
        _ = tracker.update(input(9_000, count: 1))
        let result = tracker.update(input(11_000, count: 2))
        XCTAssertEqual(result.toSleep.map(\.key), ["SIDE"])
        XCTAssertEqual(tracker.sleeping, ["SIDE"])
    }

    func testMovingThePointerWakesOnlyThatDisplay() {
        let tracker = IdleTracker()
        _ = tracker.update(input(0))
        XCTAssertEqual(tracker.update(input(10_000)).toSleep.count, 2)
        let result = tracker.update(input(12_000, x: 3000, cursorKey: "SIDE"))
        XCTAssertEqual(result.toWake.map(\.key), ["SIDE"])
        XCTAssertEqual(tracker.sleeping, ["MAIN"])
    }

    func testSlowPointerMovementIsNotLost() {
        let tracker = IdleTracker()
        _ = tracker.update(input(0))
        _ = tracker.update(input(10_000))
        XCTAssertTrue(tracker.update(input(12_000, x: 503)).toWake.isEmpty)
        XCTAssertTrue(tracker.update(input(12_150, x: 506)).toWake.isEmpty)
        XCTAssertEqual(tracker.update(input(12_300, x: 509)).toWake.map(\.key), ["MAIN"])
    }

    func testBlockedDisplayStaysAwakeAndSaysWhy() {
        let tracker = IdleTracker()
        _ = tracker.update(input(0))
        _ = tracker.update(input(11_000))
        let result = tracker.update(input(12_000, blocked: ["SIDE": "Media playing"]))
        XCTAssertEqual(result.toWake.map(\.key), ["SIDE"])
        XCTAssertEqual(result.snapshots[1].state, "blocked")
        XCTAssertEqual(result.snapshots[1].blockReason, "Media playing")
    }

    func testForcedSleepIgnoresTheClickThatStartedIt() {
        let tracker = IdleTracker()
        _ = tracker.update(input(0))
        tracker.forceSleepIdle([main, side], config: config(), activeKey: "MAIN", nowMs: 1_000)
        XCTAssertEqual(tracker.update(input(1_000)).toSleep.map(\.key), ["SIDE"])
        XCTAssertTrue(tracker.update(input(1_500, x: 3000, cursorKey: "SIDE")).toWake.isEmpty)
        XCTAssertEqual(tracker.update(input(2_500, x: 3100, cursorKey: "SIDE")).toWake.map(\.key), ["SIDE"])
    }

    func testPausedAndDisabledDisplaysNeverSleep() {
        var paused = config()
        paused.globalPaused = true
        let tracker = IdleTracker()
        _ = tracker.update(input(0, config: paused))
        XCTAssertTrue(tracker.update(input(60_000, config: paused)).toSleep.isEmpty)

        var disabled = config()
        disabled.monitors["SIDE"]?.enabled = false
        XCTAssertEqual(tracker.update(input(90_000, config: disabled)).toSleep.map(\.key), ["MAIN"])
    }

    func testVideoCountsOnlyWhereItsWindowCanBeSeen() {
        func window(_ pid: Int32, _ x: Double, layer: Int = 0, owner: String = "App") -> ScreenWindow {
            ScreenWindow(pid: pid, owner: owner, layer: layer, alpha: 1, frame: CGRect(x: x, y: 100, width: 800, height: 600))
        }
        let displays = [main, side]
        XCTAssertEqual(ScreenWindows.showing([7], [window(1, 100), window(7, 2700)], displays), ["SIDE"])
        XCTAssertEqual(ScreenWindows.showing([7], [window(1, 2700), window(7, 2700)], displays), [], "covered")
        XCTAssertEqual(ScreenWindows.showing([7], [window(1, 100)], displays), [], "minimized")
        XCTAssertEqual(ScreenWindows.showing([7], [window(9, 100, layer: 3, owner: "PIPAgent")], displays), ["MAIN"], "picture in picture")
        XCTAssertEqual(ScreenWindows.showing([], [window(9, 100, layer: 3, owner: "PIPAgent")], displays), [])
    }

    func testFullscreenNeedsTheWholeDisplay() {
        let full = ScreenWindow(pid: 1, owner: "Game", layer: 0, alpha: 1, frame: side.frame)
        let zoomed = ScreenWindow(pid: 1, owner: "Editor", layer: 0, alpha: 1, frame: CGRect(x: 0, y: 25, width: 2560, height: 1415))
        XCTAssertEqual(ScreenWindows.fullscreen([full, zoomed], [main, side]), ["SIDE"])
    }

    func testSettingsAreRepairedAndKept() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("calm-\(UUID().uuidString)/config.json")
        let store = ConfigStore(url: url)
        XCTAssertEqual(store.load(), AppConfig())
        var config = AppConfig()
        config.monitors["MAIN"] = MonitorConfig()
        config.monitors["MAIN"]?.sceneParams["shoreline"] = ["density": 0.72]
        XCTAssertTrue(store.save(config))
        XCTAssertEqual(store.load(), config)

        try Data(#"{"targetFps": 45, "fadeInMs": 9, "monitors": {"MAIN": {"timeoutSeconds": 1, "sceneId": " ", "overlay": {"mode": "x"}}}}"#.utf8).write(to: url)
        let repaired = store.load()
        XCTAssertEqual(repaired.targetFps, 30)
        XCTAssertEqual(repaired.fadeInMs, 100)
        XCTAssertEqual(repaired.monitor("MAIN").timeoutSeconds, 5)
        XCTAssertEqual(repaired.monitor("MAIN").sceneId, "cartographic-drift")
        XCTAssertEqual(repaired.monitor("MAIN").overlay.mode, "digital-calendar")

        try Data("{ broken".utf8).write(to: url)
        XCTAssertEqual(store.load(), AppConfig())
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path + ".corrupt"))
    }

    func testAllShippedScenesLoad() {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../src/CalmSaver/Web/scenes").standardizedFileURL
        XCTAssertEqual(SceneCatalog.load(from: folder).map(\.id), [
            "cartographic-drift", "elevation-horizon", "scanning-ribbons", "silken-interference",
            "shoreline", "low-sun", "rain-on-still-water", "moon-over-water",
        ])
    }

    func testUpdateCheckNeedsAMacDownload() throws {
        let json = Data("""
        [{"tag_name": "v0.3.0", "draft": true, "assets": [{"name": "CalmSaver-mac.zip"}]},
         {"tag_name": "v0.2.0", "draft": false, "assets": [{"name": "CalmSaver-win-x64.zip"}]},
         {"tag_name": "v0.1.10", "draft": false, "assets": [{"name": "CalmSaver-v0.1.10-mac.zip"}]},
         {"tag_name": "nightly", "draft": false, "assets": [{"name": "mac.zip"}]}]
        """.utf8)
        XCTAssertEqual(try Updates.newer(in: json, than: "0.1.9"), "0.1.10")
        XCTAssertNil(try Updates.newer(in: json, than: "0.1.10"))
    }
}

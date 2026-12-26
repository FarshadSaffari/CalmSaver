import Foundation

// Same names and defaults as the Windows version, so both read the same config.json.

public struct OverlayConfig: Codable, Equatable {
    public var mode = "digital-calendar"
    public var position = "bottom-left"
    public var use24Hour = true
    public var showSeconds = false
    public var pixelDrift = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? mode
        position = try c.decodeIfPresent(String.self, forKey: .position) ?? position
        use24Hour = try c.decodeIfPresent(Bool.self, forKey: .use24Hour) ?? use24Hour
        showSeconds = try c.decodeIfPresent(Bool.self, forKey: .showSeconds) ?? showSeconds
        pixelDrift = try c.decodeIfPresent(Bool.self, forKey: .pixelDrift) ?? pixelDrift
        if !["none", "digital-calendar", "analog"].contains(mode) { mode = "digital-calendar" }
        if !["center", "bottom-left", "bottom-right"].contains(position) { position = "bottom-left" }
    }
}

public struct MonitorConfig: Codable, Equatable {
    public var enabled = true
    public var timeoutSeconds = 300
    public var useSecondsUnit = false
    public var sceneId = "cartographic-drift"
    public var overlay = OverlayConfig()
    public var sceneParams: [String: [String: Double]] = [:]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
        timeoutSeconds = clamp(try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? timeoutSeconds, 5, 14400)
        useSecondsUnit = try c.decodeIfPresent(Bool.self, forKey: .useSecondsUnit) ?? useSecondsUnit
        let scene = try c.decodeIfPresent(String.self, forKey: .sceneId)?.trimmingCharacters(in: .whitespaces) ?? ""
        sceneId = scene.isEmpty ? sceneId : scene
        overlay = try c.decodeIfPresent(OverlayConfig.self, forKey: .overlay) ?? overlay
        let params = try c.decodeIfPresent([String: [String: Double]].self, forKey: .sceneParams) ?? [:]
        sceneParams = params.mapValues { $0.mapValues { clamp($0, 0, 2) } }
    }
}

public struct GuardConfig: Codable, Equatable {
    public var pauseOnFullscreenApp = true
    public var pauseOnMediaPlaying = true
    public var pauseOnPresentation = true
    public var pauseOnActiveCall = true
    public var pauseOnScreenShare = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pauseOnFullscreenApp = try c.decodeIfPresent(Bool.self, forKey: .pauseOnFullscreenApp) ?? true
        pauseOnMediaPlaying = try c.decodeIfPresent(Bool.self, forKey: .pauseOnMediaPlaying) ?? true
        pauseOnPresentation = try c.decodeIfPresent(Bool.self, forKey: .pauseOnPresentation) ?? true
        pauseOnActiveCall = try c.decodeIfPresent(Bool.self, forKey: .pauseOnActiveCall) ?? true
        pauseOnScreenShare = try c.decodeIfPresent(Bool.self, forKey: .pauseOnScreenShare) ?? true
    }
}

public struct AppConfig: Codable, Equatable {
    /// "Open at login" on a Mac. The name comes from the Windows version.
    public var startWithWindows = false
    public var startMinimizedToTray = true
    public var fadeInMs = 600
    public var fadeOutMs = 180
    public var globalPaused = false
    public var hotkeyEnabled = true
    public var targetFps = 30
    public var renderScale = 0.0
    public var guards = GuardConfig()
    public var monitors: [String: MonitorConfig] = [:]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startWithWindows = try c.decodeIfPresent(Bool.self, forKey: .startWithWindows) ?? startWithWindows
        startMinimizedToTray = try c.decodeIfPresent(Bool.self, forKey: .startMinimizedToTray) ?? startMinimizedToTray
        fadeInMs = try c.decodeIfPresent(Int.self, forKey: .fadeInMs) ?? fadeInMs
        fadeOutMs = try c.decodeIfPresent(Int.self, forKey: .fadeOutMs) ?? fadeOutMs
        globalPaused = try c.decodeIfPresent(Bool.self, forKey: .globalPaused) ?? globalPaused
        hotkeyEnabled = try c.decodeIfPresent(Bool.self, forKey: .hotkeyEnabled) ?? hotkeyEnabled
        targetFps = try c.decodeIfPresent(Int.self, forKey: .targetFps) ?? targetFps
        renderScale = try c.decodeIfPresent(Double.self, forKey: .renderScale) ?? renderScale
        guards = try c.decodeIfPresent(GuardConfig.self, forKey: .guards) ?? guards
        monitors = try c.decodeIfPresent([String: MonitorConfig].self, forKey: .monitors) ?? monitors
        normalize()
    }

    public mutating func normalize() {
        fadeInMs = clamp(fadeInMs, 100, 3000)
        fadeOutMs = clamp(fadeOutMs, 50, 1500)
        targetFps = [0, 30, 60].contains(targetFps) ? targetFps : 30
        renderScale = renderScale <= 0 ? 0 : clamp(renderScale, 0.5, 1)
    }

    public func monitor(_ key: String) -> MonitorConfig { monitors[key] ?? MonitorConfig() }
}

public final class ConfigStore {
    public let url: URL

    public init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CalmSaver/config.json")
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func load() -> AppConfig {
        guard let data = try? Data(contentsOf: url) else { return AppConfig() }
        if let config = try? JSONDecoder().decode(AppConfig.self, from: data) { return config }
        // Keep the broken file for the user, then start with defaults.
        let backup = url.appendingPathExtension("corrupt")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.copyItem(at: url, to: backup)
        return AppConfig()
    }

    @discardableResult
    public func save(_ config: AppConfig) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(config).write(to: url, options: .atomic)
            return true
        } catch {
            NSLog("CalmSaver could not save its settings: %@", error.localizedDescription)
            return false
        }
    }
}

public func clamp<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T { min(max(value, low), high) }

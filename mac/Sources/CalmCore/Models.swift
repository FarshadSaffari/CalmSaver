import CoreGraphics
import Foundation

/// A display in global coordinates with the origin at the top left of the main display, as in CoreGraphics.
public struct Display: Equatable {
    public let id: UInt32
    public let key: String
    public let index: Int
    public let name: String
    public let isPrimary: Bool
    public let frame: CGRect
    public let refreshHz: Int

    public init(id: UInt32, key: String, index: Int, name: String, isPrimary: Bool, frame: CGRect, refreshHz: Int) {
        self.id = id
        self.key = key
        self.index = index
        self.name = name
        self.isPrimary = isPrimary
        self.frame = frame
        self.refreshHz = refreshHz
    }
}

/// One row of the settings page. The names match what `Web/settings/app.js` reads.
public struct DisplaySnapshot: Codable, Equatable {
    public var deviceName: String
    public var monitorKey: String
    public var index: Int
    public var friendlyName: String
    public var isPrimary: Bool
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var refreshHz: Int
    public var state: String
    public var idleSeconds: Int
    public var timeoutSeconds: Int
    public var blockReason: String?

    public init(_ display: Display, state: String, idleSeconds: Int, timeoutSeconds: Int, blockReason: String?) {
        deviceName = "display-\(display.id)"
        monitorKey = display.key
        index = display.index
        friendlyName = display.name
        isPrimary = display.isPrimary
        x = Int(display.frame.minX)
        y = Int(display.frame.minY)
        width = Int(display.frame.width)
        height = Int(display.frame.height)
        refreshHz = display.refreshHz
        self.state = state
        self.idleSeconds = idleSeconds
        self.timeoutSeconds = timeoutSeconds
        self.blockReason = blockReason
    }
}

public struct SceneParameter: Codable {
    public var key: String
    public var label: String
    public var min: Double
    public var max: Double
    public var step: Double
    public var `default`: Double
}

public struct SceneManifest: Codable {
    public var id: String
    public var name: String
    public var description: String
    public var category: String
    public var shaderFile: String
    public var defaultRenderScale: Double
    public var parameters: [SceneParameter]
}

public enum SceneCatalog {
    private static let order = [
        "cartographic-drift", "elevation-horizon", "scanning-ribbons", "silken-interference",
        "shoreline", "low-sun", "rain-on-still-water", "moon-over-water",
    ]

    /// Broken scene folders are skipped, so one of them never hides the others.
    public static func load(from folder: URL) -> [SceneManifest] {
        let files = FileManager.default
        let folders = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let scenes = folders.compactMap { dir -> SceneManifest? in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
                  let scene = try? JSONDecoder().decode(SceneManifest.self, from: data),
                  files.fileExists(atPath: dir.appendingPathComponent(scene.shaderFile).path)
            else { return nil }
            return scene
        }
        func rank(_ scene: SceneManifest) -> Int { order.firstIndex(of: scene.id) ?? order.count }
        return scenes.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
    }
}

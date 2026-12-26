import CoreGraphics
import Foundation

/// A window that is on screen now. Minimized windows and other Spaces are not listed.
public struct ScreenWindow {
    public let pid: Int32
    public let owner: String
    public let layer: Int
    public let alpha: Double
    public let frame: CGRect

    public init(pid: Int32, owner: String, layer: Int, alpha: Double, frame: CGRect) {
        self.pid = pid
        self.owner = owner
        self.layer = layer
        self.alpha = alpha
        self.frame = frame
    }
}

/// Answers which displays show something, from a window list ordered front to back.
public enum ScreenWindows {
    private static let edgeTolerance = 4.0
    private static let minVisibleShare = 0.10 // A smaller visible part counts as covered.
    private static let pictureInPictureOwners: Set<String> = ["PIPAgent", "Picture in Picture"]

    public static func display(of frame: CGRect, in displays: [Display]) -> Display? {
        func area(_ display: Display) -> CGFloat {
            let part = display.frame.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        return displays.filter { area($0) > 0 }.max { area($0) < area($1) }
    }

    /// Displays covered edge to edge by a normal window.
    public static func fullscreen(_ windows: [ScreenWindow], _ displays: [Display]) -> Set<String> {
        let normal = windows.filter { $0.layer == 0 && $0.alpha > 0 }
        return Set(displays.filter { display in
            normal.contains { $0.frame.insetBy(dx: -edgeTolerance, dy: -edgeTolerance).contains(display.frame) }
        }.map(\.key))
    }

    /// Displays where a window of one of these processes can be seen.
    public static func showing(_ pids: Set<Int32>, _ windows: [ScreenWindow], _ displays: [Display]) -> Set<String> {
        guard !pids.isEmpty else { return [] }
        var keys = Set<String>()
        for (index, window) in windows.enumerated() where window.alpha > 0 && window.frame.width > 80 && window.frame.height > 60 {
            guard pids.contains(window.pid) || pictureInPictureOwners.contains(window.owner) else { continue }
            let above = windows[..<index].filter { (0...3).contains($0.layer) && $0.alpha > 0.9 }.map(\.frame)
            if visibleShare(of: window.frame, below: above) >= minVisibleShare,
               let display = display(of: window.frame, in: displays) {
                keys.insert(display.key)
            }
        }
        return keys
    }

    /// Checks a grid of points, which is precise enough to tell a covered window from a visible one.
    private static func visibleShare(of frame: CGRect, below covers: [CGRect]) -> Double {
        let steps = 16
        var visible = 0
        for row in 0..<steps {
            for column in 0..<steps {
                let point = CGPoint(x: frame.minX + frame.width * (Double(column) + 0.5) / Double(steps),
                                    y: frame.minY + frame.height * (Double(row) + 0.5) / Double(steps))
                if !covers.contains(where: { $0.contains(point) }) { visible += 1 }
            }
        }
        return Double(visible) / Double(steps * steps)
    }
}

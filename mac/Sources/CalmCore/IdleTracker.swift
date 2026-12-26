import CoreGraphics
import Foundation

// The same rules as src/CalmSaver/Services/IdleTracker.cs. Change both together.

public struct IdleInput {
    public var nowMs: Int
    public var displays: [Display]
    public var config: AppConfig
    public var cursor: CGPoint
    public var cursorKey: String?
    public var focusedKey: String?
    /// Changes whenever a key, button or scroll event happened.
    public var inputCount: Int
    public var blockReasons: [String: String]

    public init(nowMs: Int, displays: [Display], config: AppConfig, cursor: CGPoint, cursorKey: String?,
                focusedKey: String?, inputCount: Int, blockReasons: [String: String] = [:]) {
        self.nowMs = nowMs
        self.displays = displays
        self.config = config
        self.cursor = cursor
        self.cursorKey = cursorKey
        self.focusedKey = focusedKey
        self.inputCount = inputCount
        self.blockReasons = blockReasons
    }
}

public struct IdleResult {
    public var toSleep: [Display] = []
    public var toWake: [Display] = []
    public var snapshots: [DisplaySnapshot] = []
}

public final class IdleTracker {
    private struct State {
        var lastActiveMs: Int
        var isSleeping = false
        var notifiedSleeping = false
        var forced = false
        var graceUntilMs = 0

        mutating func wake(at nowMs: Int) {
            isSleeping = false
            forced = false
            lastActiveMs = nowMs
        }

        mutating func forceSleep(until graceMs: Int) {
            isSleeping = true
            forced = true
            graceUntilMs = graceMs
        }
    }

    private static let moveThreshold = 6.0
    private var states: [String: State] = [:]
    private var anchor: CGPoint?
    private var previousCursor = CGPoint.zero
    private var previousInputCount: Int?

    public init() {}

    public var sleeping: Set<String> { Set(states.filter { $0.value.isSleeping }.keys) }

    public func forcePreview(_ key: String, nowMs: Int, graceMs: Int = 450) {
        states[key, default: State(lastActiveMs: nowMs)].forceSleep(until: nowMs + graceMs)
    }

    /// Puts every enabled display to sleep except the active one. A single display always sleeps.
    public func forceSleepIdle(_ displays: [Display], config: AppConfig, activeKey: String?, nowMs: Int, graceMs: Int = 900) {
        let enabled = displays.filter { config.monitor($0.key).enabled }
        for display in enabled where enabled.count == 1 || display.key != activeKey {
            states[display.key, default: State(lastActiveMs: nowMs)].forceSleep(until: nowMs + graceMs)
        }
    }

    public func wake(_ key: String, nowMs: Int) {
        states[key, default: State(lastActiveMs: nowMs)].wake(at: nowMs)
    }

    public func wakeAll(nowMs: Int) {
        for key in states.keys { states[key]?.wake(at: nowMs) }
    }

    public func update(_ input: IdleInput) -> IdleResult {
        let start = anchor ?? input.cursor
        let anyCursorDelta = anchor != nil && input.cursor != previousCursor
        // The anchor stays until the threshold is crossed, so slow movement is never lost.
        let cursorMoved = abs(input.cursor.x - start.x) > Self.moveThreshold || abs(input.cursor.y - start.y) > Self.moveThreshold
        anchor = cursorMoved ? input.cursor : start
        previousCursor = input.cursor

        let newInput = previousInputCount != nil && previousInputCount != input.inputCount
        previousInputCount = input.inputCount

        var result = IdleResult()
        for display in input.displays {
            let config = input.config.monitor(display.key)
            var state = states[display.key] ?? State(lastActiveMs: input.nowMs)

            let active = (cursorMoved && display.key == input.cursorKey)
                || (newInput && !anyCursorDelta && display.key == (input.focusedKey ?? input.cursorKey))
            if active && (!state.isSleeping || input.nowMs >= state.graceUntilMs) {
                state.wake(at: input.nowMs)
            }

            let blockReason = input.blockReasons[display.key]
            let timeoutSeconds = max(5, config.timeoutSeconds)
            let name = Self.advance(&state, config: config, paused: input.config.globalPaused,
                                    blocked: blockReason != nil, timeoutMs: timeoutSeconds * 1000, nowMs: input.nowMs)

            if state.isSleeping != state.notifiedSleeping {
                state.notifiedSleeping = state.isSleeping
                if state.isSleeping { result.toSleep.append(display) } else { result.toWake.append(display) }
            }
            states[display.key] = state

            let counting = !["disabled", "paused", "blocked"].contains(name)
            result.snapshots.append(DisplaySnapshot(
                display, state: name,
                idleSeconds: counting ? max(0, (input.nowMs - state.lastActiveMs) / 1000) : 0,
                timeoutSeconds: timeoutSeconds, blockReason: blockReason))
        }

        let present = Set(input.displays.map(\.key))
        states = states.filter { present.contains($0.key) }
        return result
    }

    private static func advance(_ state: inout State, config: MonitorConfig, paused: Bool, blocked: Bool,
                                timeoutMs: Int, nowMs: Int) -> String {
        if !state.forced {
            let held = !config.enabled ? "disabled" : paused ? "paused" : blocked ? "blocked" : nil
            if let held {
                state.wake(at: nowMs)
                return held
            }
        }
        if state.isSleeping { return "sleeping" }

        let idleMs = max(0, nowMs - state.lastActiveMs)
        if idleMs >= timeoutMs {
            state.isSleeping = true
            state.graceUntilMs = nowMs + 600
            return "sleeping"
        }
        return idleMs >= 5000 ? "idle" : "active"
    }
}

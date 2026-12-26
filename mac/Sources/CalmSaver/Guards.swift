import AppKit
import CalmCore
import CoreAudio
import CoreMediaIO
import IOKit.pwr_mgt

/// Decides which displays must stay awake. Everything is read in memory and nothing is stored.
final class Guards {
    private static let cacheMs = 2500
    private static let captureApps: Set<String> = ["com.obsproject.obs-studio", "com.streamlabs.slobs"]
    private static let listeningServices: Set<String> = ["com.apple.CoreSpeech", "com.apple.corespeechd"]
    private static let ownPid = ProcessInfo.processInfo.processIdentifier

    private var cached: [String: String] = [:]
    private var checkedMs = Int.min / 2

    func invalidate() { checkedMs = Int.min / 2 }

    func reasons(_ displays: [Display], _ config: GuardConfig, nowMs: Int) -> [String: String] {
        if nowMs - checkedMs >= Self.cacheMs {
            checkedMs = nowMs
            cached = evaluate(displays, config)
        }
        return cached
    }

    private func evaluate(_ displays: [Display], _ config: GuardConfig) -> [String: String] {
        func all(_ reason: String) -> [String: String] {
            Dictionary(displays.map { ($0.key, reason) }, uniquingKeysWith: { first, _ in first })
        }
        if config.pauseOnActiveCall && (Self.isMicrophoneInUse() || Self.isCameraInUse()) { return all("Active call (mic/camera)") }
        if config.pauseOnScreenShare && Self.isCaptureAppRunning() { return all("Screen capture active") }

        var reasons: [String: String] = [:]
        let windows = Self.windows()
        if config.pauseOnMediaPlaying {
            for key in ScreenWindows.showing(Self.playingPids(), windows, displays) { reasons[key] = "Media playing" }
        }
        if config.pauseOnFullscreenApp {
            for key in ScreenWindows.fullscreen(windows, displays) { reasons[key] = "Fullscreen app" }
        }
        return reasons
    }

    /// Windows of other apps, front to back. Titles are not read, because they need an extra permission.
    static func windows() -> [ScreenWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != ownPid,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            return ScreenWindow(pid: pid, owner: info[kCGWindowOwnerName as String] as? String ?? "",
                                layer: info[kCGWindowLayer as String] as? Int ?? 0,
                                alpha: info[kCGWindowAlpha as String] as? Double ?? 1, frame: frame)
        }
    }

    /// The display with the front app's front window.
    static func focusedDisplay(_ displays: [Display]) -> String? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let window = windows().first(where: { $0.pid == pid && $0.layer == 0 }) else { return nil }
        return ScreenWindows.display(of: window.frame, in: displays)?.key
    }

    /// Apps that ask macOS to keep the display on, which is what video players do. Music alone does not.
    private static func playingPids() -> Set<Int32> {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess,
              let byProcess = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        let displayTypes: Set<String> = [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep]
        var pids = Set<Int32>()
        for (process, assertions) in byProcess {
            for assertion in assertions where displayTypes.contains(assertion[kIOPMAssertionTypeKey] as? String ?? "") {
                guard (assertion[kIOPMAssertionLevelKey] as? Int ?? 0) != kIOPMAssertionLevelOff else { continue }
                // Browsers play video in a helper process, so the app itself counts too.
                let helper = (assertion["AssertionOnBehalfOfPID"] as? NSNumber)?.int32Value ?? process.int32Value
                pids.formUnion([process.int32Value, helper, responsiblePid(helper)])
            }
        }
        return pids.subtracting([ownPid])
    }

    /// The app a helper process belongs to. macOS has no public call for this, so a missing symbol is fine.
    private static let responsibility: (@convention(c) (Int32) -> Int32)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (Int32) -> Int32).self)
    }()

    private static func responsiblePid(_ pid: Int32) -> Int32 {
        let owner = responsibility?(pid) ?? pid
        return owner > 0 ? owner : pid
    }

    private static func isCaptureAppRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { captureApps.contains($0.bundleIdentifier ?? "") }
    }

    private static func isMicrophoneInUse() -> Bool {
        let processes: [AudioObjectID] = audioValues(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
        return processes.contains { process in
            let running: [UInt32] = audioValues(process, kAudioProcessPropertyIsRunningInput)
            return running.first == 1 && !listeningServices.contains(bundleID(of: process))
        }
    }

    private static func audioValues<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [T] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        return [T](unsafeUninitializedCapacity: Int(size) / MemoryLayout<T>.stride) { buffer, count in
            let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, buffer.baseAddress!)
            count = status == noErr ? Int(size) / MemoryLayout<T>.stride : 0
        }
    }

    private static func bundleID(of process: AudioObjectID) -> String {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else { return "" }
        return value.map { $0.takeRetainedValue() as String } ?? ""
    }

    private static func isCameraInUse() -> Bool {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        return cameraValues(system, CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices)).contains { device in
            cameraValues(device, CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)).first == 1
        }
    }

    private static func cameraValues(_ object: CMIOObjectID, _ selector: CMIOObjectPropertySelector) -> [UInt32] {
        var address = CMIOObjectPropertyAddress(mSelector: selector,
                                                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var values = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.stride)
        var used: UInt32 = 0
        let status = CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, &values)
        return status == noErr ? values : []
    }
}

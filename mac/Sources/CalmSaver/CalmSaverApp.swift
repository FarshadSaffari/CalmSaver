import AppKit

@main
@MainActor
enum CalmSaverApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory) // Lives in the menu bar, with no Dock icon.

        // --self-test <folder> runs the real app with its own settings file, saves pictures and exits.
        let arguments = CommandLine.arguments
        let selfTest = arguments.firstIndex(of: "--self-test").map {
            SelfTest(folder: arguments.dropFirst($0 + 1).first ?? "self-test")
        }
        let delegate = selfTest?.delegate ?? AppDelegate()
        app.delegate = delegate
        selfTest?.start()
        withExtendedLifetime(delegate) { app.run() } // NSApplication does not keep its delegate alive.
    }
}

import AppKit

@main
enum Main {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            Settings.openOnHover: false,
            Settings.haptics: true,
            Settings.liveActivities: true,
        ])
        controller = NotchController()
        controller?.start()
    }
}

enum Settings {
    static let openOnHover = "openOnHover"
    static let haptics = "haptics"
    static let liveActivities = "liveActivities"
}

import AppKit

public enum AppActivation {
    /// Turns a menu-bar (`.accessory`) app into a regular app with a working menu bar.
    ///
    /// macOS shows the app's menus right after `setActivationPolicy(.regular)` but they ignore
    /// clicks until the app is activated again. Handing activation to the Dock and taking it
    /// back makes the menu bar live.
    @MainActor
    public static func becomeRegularApp() {
        guard NSApp.activationPolicy() != .regular else {
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        NSApp.setActivationPolicy(.regular)
        if let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            dock.activate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.keyWindow?.makeKeyAndOrderFront(nil)
        }
    }
}

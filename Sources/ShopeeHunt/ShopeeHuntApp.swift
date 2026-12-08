import AppKit
import SharedCore
import SwiftUI

final class ShopeeHuntAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            _ = ShopeeLANServer.shared // start Bonjour/Wi-Fi control server
        }
        Task.detached(priority: .utility) {
            await ShopeeVisionOCR.warmUp() // load the OCR model now, not at hunt time
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            sender.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Must run synchronously: an async Task would never execute before the process exits,
        // leaving an orphaned xcodebuild/WDA runner behind.
        MainActor.assumeIsolated {
            ShopeeWDAManager.shared.stopWDA()
        }
    }
}

@main
struct ShopeeHuntApp: App {
    @NSApplicationDelegateAdaptor(ShopeeHuntAppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Săn Shopee") {
            ShopeeMacRootView()
                .frame(minWidth: 1020, minHeight: 680)
        }
        .defaultSize(width: 1200, height: 780)
        .windowStyle(.hiddenTitleBar)
    }
}

import AppKit
import SwiftUI

/// Apple's `.translationTask` needs a SwiftUI view on screen. With no main window, this tiny
/// panel is that view for the whole app run (research R18): transparent, click-through, never
/// key, hidden from screen sharing. It also does the work the dashboard used to do in the
/// background: warm up the installed language pair and accept resolved AI model names.
@MainActor
final class TranslationHostPanel {
    static let shared = TranslationHostPanel()
    private var panel: NSPanel?

    func start(model: MeetingModel) {
        guard panel == nil else { return }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 2, height: 2),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.01 // fully transparent windows are not treated as on screen
        panel.level = .normal
        panel.sharingType = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: TranslationHostView(model: model))
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.frame.minX, y: screen.frame.minY))
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

private struct TranslationHostView: View {
    @ObservedObject var model: MeetingModel

    var body: some View {
        Color.clear
            .frame(width: 2, height: 2)
            .enableAppleTranslationSession(source: model.sourceLanguage, target: model.targetLanguage)
            .task(id: "\(model.provider.rawValue):\(model.sourceLanguage.rawValue):\(model.targetLanguage.rawValue)") {
                #if canImport(Translation)
                if #available(macOS 15.0, *) {
                    await AppleNativeTranslator.prepareInstalledBidirectional(from: model.sourceLanguage, to: model.targetLanguage)
                }
                #endif
            }
            .onReceive(NotificationCenter.default.publisher(for: AITransport.modelResolved)) { notification in
                model.acceptResolvedModel(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                guard model.applications.isEmpty else { return }
                Task { await model.refresh() }
            }
    }
}

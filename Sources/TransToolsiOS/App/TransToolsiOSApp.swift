import SwiftUI

@main
struct TransToolsiOSApp: App {
    @State private var store = ConversationStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ConversationScreen()
                .environment(store)
                .tint(VoiceTheme.accent)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { store.suspend() }
            if phase == .active { Task { await store.packs.refreshAll() } }
        }
    }
}

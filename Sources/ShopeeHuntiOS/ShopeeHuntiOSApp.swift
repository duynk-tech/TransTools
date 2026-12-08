import ShopeeCore
import SwiftUI
#if os(iOS)

@main
struct ShopeeHuntiOSApp: App {
    @StateObject private var store = ShopeeHuntiOSStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ShopeeHuntiOSRootView()
                .environmentObject(store)
                .onAppear {
                    store.requestNotificationPermission()
                    store.updateIdleTimer()
                }
                .onChange(of: scenePhase) { _, phase in
                    // Sockets die while suspended (e.g. Shopee is foreground during a hunt): reconnect on return.
                    if phase == .active, !store.lan.isConnected { store.lan.restart() }
                }
        }
    }
}

struct ShopeeHuntiOSRootView: View {
    @EnvironmentObject private var store: ShopeeHuntiOSStore
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            HuntDashboardTabView()
                .tabItem {
                    Label("Săn đơn", systemImage: "bolt.circle.fill")
                }
                .tag(0)

            AuditAndSettingsTabView()
                .tabItem {
                    Label("Đồng bộ & Log", systemImage: "icloud.and.arrow.up.fill")
                }
                .tag(2)
        }
        .tint(ShopeeTheme.orange)
    }
}
#endif

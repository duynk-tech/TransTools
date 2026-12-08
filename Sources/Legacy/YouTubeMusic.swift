import AppKit
import SwiftUI
import WebKit

/// A first-party music surface. Google authentication stays in the system browser;
/// browser cookies are never copied into the app or represented as Premium access.
@MainActor final class YouTubeMusicController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let shared = YouTubeMusicController()
    static let home = URL(string: "https://music.youtube.com/")!
    @Published var message: String?
    @Published var loading = false
    private var window: NSWindow?
    private(set) lazy var webView: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        return view
    }()

    func show() {
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                 backing: .buffered, defer: false)
            panel.title = "YouTube Music · Trans Tools"
            panel.minSize = NSSize(width: 660, height: 480)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: YouTubeMusicView(controller: self))
            panel.center()
            window = panel
            webView.load(URLRequest(url: Self.home))
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    func signIn() {
        message = "Đăng nhập trong trình duyệt. Phiên đăng nhập và Premium của trình duyệt không tự chuyển vào cửa sổ này."
        var parts = URLComponents(string: "https://accounts.google.com/ServiceLogin")!
        parts.queryItems = [URLQueryItem(name: "service", value: "youtube"),
                           URLQueryItem(name: "continue", value: Self.home.absoluteString)]
        if let url = parts.url { NSWorkspace.shared.open(url) }
    }
    func openInBrowser() { NSWorkspace.shared.open(webView.url ?? Self.home) }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        let host = url.host?.lowercased() ?? ""
        if host == "accounts.google.com" || host.hasSuffix(".accounts.google.com") {
            message = "Google yêu cầu đăng nhập bằng trình duyệt. Để dùng tài khoản Premium, hãy chọn Mở trình duyệt."
            if navigationAction.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        } else if url.scheme == "https", host == "music.youtube.com" || host == "www.youtube.com" || host == "consent.youtube.com" || host == "consent.google.com" {
            decisionHandler(.allow)
        } else if navigationAction.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
        } else {
            if navigationAction.navigationType == .linkActivated, url.scheme == "https" { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
        return nil
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true; message = nil }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) {
        loading = false
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        message = "Chưa tải được YouTube Music. Thử tải lại hoặc mở bằng trình duyệt."
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        message = "Trình phát đã dừng. Nhấn Tải lại để tiếp tục."
    }
}

private struct YouTubeMusicView: View {
    @ObservedObject var controller: YouTubeMusicController
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label("YouTube Music", systemImage: "music.note.list").font(.headline)
                Button { controller.webView.goBack() } label: { Image(systemName: "chevron.left") }.help("Quay lại")
                Button { controller.webView.reload() } label: { Image(systemName: "arrow.clockwise") }.help("Tải lại")
                if controller.loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("Đăng nhập Google", action: controller.signIn)
                Button("Mở trình duyệt", action: controller.openInBrowser)
            }.padding(12)
            if let message = controller.message {
                Text(message).font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            MusicWebView(webView: controller.webView)
            Text("Premium cần gói đăng ký đang hoạt động. Quyền lợi trong trình phát nhúng chưa được xác minh.")
                .font(.caption).foregroundStyle(.secondary).padding(8)
        }.tint(TransToolsTheme.accent)
    }
}
private struct MusicWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

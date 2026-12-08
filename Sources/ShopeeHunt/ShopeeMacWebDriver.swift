import AppKit
import Foundation
import ShopeeCore
import SwiftUI
import WebKit

struct CapturedMacProduct: Equatable {
    var title: String
    var price: Int
    var shopID: String
    var shopName: String
    var imageURL: String
    var url: String
    var variantGroups: [ProductVariantGroup]
    var pdpLoaded: Bool = false

    static func == (lhs: CapturedMacProduct, rhs: CapturedMacProduct) -> Bool {
        lhs.url == rhs.url && lhs.title == rhs.title && lhs.price == rhs.price && lhs.shopID == rhs.shopID && lhs.variantGroups == rhs.variantGroups && lhs.pdpLoaded == rhs.pdpLoaded
    }
}

enum MacWebPageState: String {
    case product, checkout, voucherHub, botCheck, login, other
}

@MainActor
final class ShopeeMacWebDriver: NSObject, ObservableObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = ShopeeMacWebDriver()

    @Published var currentURLString: String = "https://shopee.vn"
    @Published var isLoading: Bool = false
    @Published var isLoggedIn: Bool = false
    @Published var accountProfile: ShopeeAccountProfile?
    @Published var lastCapturedProduct: CapturedMacProduct?

    let webView: WKWebView
    let inspectorWebView: WKWebView
    private var inspectorCapturedProduct: CapturedMacProduct?
    private let automationWorld = WKContentWorld.world(name: "ShopeeHuntAutomation")
    private var navigationContinuation: CheckedContinuation<Void, Never>?
    private var inspectorNavContinuation: CheckedContinuation<Void, Never>?

    private static let pdpPassiveCaptureScript = """
    (function() {
      if (window.__shCoreHooked) return;
      window.__shCoreHooked = true;
      function emitProduct(obj) {
        try {
          if (!obj || typeof obj !== 'object') return;
          const data = obj.data || obj;
          const item = data.item || data.product || data;
          if (!item || typeof item !== 'object') return;
          const tiers = item.tier_variations || item.tierVariations || data.tier_variations || [];
          const title = item.title || item.name || "";
          if (!title && (!Array.isArray(tiers) || tiers.length === 0)) return;
          const payload = {
            type: "pdp",
            title: String(title),
            price: Number(item.price || item.price_min || 0),
            shopID: String(item.shopid || data.shopid || ""),
            shopName: String((data.shop_detailed && data.shop_detailed.name) || item.shop_name || ""),
            image: String(item.image || (Array.isArray(item.images) && item.images[0]) || ""),
            variants: Array.isArray(tiers) ? tiers.map(t => ({
              name: String((t && t.name) || "Phân loại"),
              options: Array.isArray(t && t.options) ? t.options.map(String) : []
            })) : []
          };
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.shopeeBridge) {
            window.webkit.messageHandlers.shopeeBridge.postMessage(payload);
          }
        } catch (e) {}
      }
      const origFetch = window.fetch;
      if (origFetch) {
        window.fetch = async function(...args) {
          const resp = await origFetch.apply(this, args);
          try {
            const u = typeof args[0] === 'string' ? args[0] : ((args[0] && args[0].url) || '');
            if (u.includes('/pdp/') || u.includes('/item/') || u.includes('get_pc') || u.includes('get_rw')) {
              resp.clone().json().then(emitProduct).catch(() => {});
            }
          } catch (e) {}
          return resp;
        };
      }
      const origOpen = XMLHttpRequest.prototype.open;
      const origSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(method, url) {
        this.__shURL = String(url || '');
        return origOpen.apply(this, arguments);
      };
      XMLHttpRequest.prototype.send = function() {
        this.addEventListener('load', function() {
          try {
            const u = this.__shURL || '';
            if (u.includes('/pdp/') || u.includes('/item/') || u.includes('get_pc') || u.includes('get_rw')) {
              emitProduct(JSON.parse(this.responseText));
            }
          } catch (e) {}
        });
        return origSend.apply(this, arguments);
      };
    })();
    """

    private static let classifyPageScript = """
    const url = (location.href || "").toLowerCase();
    const text = (document.body ? document.body.innerText : "").toLowerCase();
    if (url.includes("/verify/") || url.includes("captcha") || (text.includes("xác minh") && text.includes("kéo mảnh ghép"))) {
      return { kind: "botCheck" };
    }
    if (url.includes("/buyer/login") || (text.includes("đăng nhập") && document.querySelector('input[type="password"]'))) {
      return { kind: "login" };
    }
    if (url.includes("/checkout")) return { kind: "checkout" };
    if (url.includes("/product/") || /-i\\.\\d+\\.\\d+/.test(url)) return { kind: "product" };
    if (url.includes("voucher") || url.includes("m/ma-giam-gia") || url.includes("flash_sale")) return { kind: "voucherHub" };
    return { kind: "other" };
    """

    private static let claimVisibleVouchersScript = """
    const buttons = Array.from(document.querySelectorAll('button, [role="button"]'));
    let clicked = 0;
    const labels = [];
    for (const btn of buttons) {
      const t = (btn.innerText || "").trim().toLowerCase();
      if ((t === "lưu" || t === "thu thập" || t === "lưu mã") && !btn.disabled) {
        const rect = btn.getBoundingClientRect();
        if (rect.width > 0 && rect.height > 0) {
          btn.click();
          clicked += 1;
          const card = btn.closest('div');
          if (card && card.innerText) {
            labels.push(card.innerText.replace(/\\s+/g, ' ').slice(0, 120));
          }
        }
      }
    }
    return { clicked, labels };
    """

    private static let selectVariantsAndBuyScript = """
    const wanted = Array.isArray(variants) ? variants.map(v => String(v).toLowerCase().trim()) : [];
    const clickable = Array.from(document.querySelectorAll('button, [role="button"], span, div'));
    for (const target of wanted) {
      if (!target) continue;
      const el = clickable.find(node => {
        const txt = (node.innerText || "").toLowerCase().trim();
        if (txt !== target) return false;
        const r = node.getBoundingClientRect();
        return r.width > 12 && r.height > 12 && r.height < 80;
      });
      if (el) el.click();
    }
    await new Promise(r => setTimeout(r, 250));
    const buyBtn = Array.from(document.querySelectorAll('button, [role="button"]')).find(b => {
      const t = (b.innerText || "").toLowerCase().trim();
      return !b.disabled && (t.includes("mua ngay") || t.includes("mua với voucher"));
    });
    if (buyBtn) {
      buyBtn.click();
      return { ok: true };
    }
    return { ok: false };
    """

    private static let applyVoucherScript = """
    const codeStr = typeof voucherCode === 'string' ? voucherCode.trim() : "";
    const trigger = Array.from(document.querySelectorAll('button, [role="button"], div')).find(el => {
      const t = (el.innerText || "").toLowerCase().trim();
      return t === "chọn hoặc nhập mã" || t === "shopee voucher" || t.startsWith("chọn voucher");
    });
    if (!trigger) return { opened: false, applied: false };
    trigger.click();
    await new Promise(r => setTimeout(r, 450));
    if (codeStr.length > 0) {
      const input = document.querySelector('input[placeholder*="mã"], input[placeholder*="voucher" i]');
      if (input) {
        const setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
        setter.call(input, codeStr);
        input.dispatchEvent(new Event('input', { bubbles: true }));
        await new Promise(r => setTimeout(r, 150));
        const applyBtn = Array.from(document.querySelectorAll('button')).find(b =>
          (b.innerText || "").toLowerCase().includes("áp dụng") && !b.disabled
        );
        if (applyBtn) {
          applyBtn.click();
          await new Promise(r => setTimeout(r, 400));
        }
      }
    }
    const confirmBtn = Array.from(document.querySelectorAll('button')).find(b => {
      const t = (b.innerText || "").toLowerCase().trim();
      return (t === "đồng ý" || t === "ok") && !b.disabled;
    });
    if (confirmBtn) {
      confirmBtn.click();
      await new Promise(r => setTimeout(r, 350));
      return { opened: true, applied: true };
    }
    return { opened: true, applied: false };
    """

    private static let readCheckoutSnapshotScript = """
    const bodyText = document.body ? document.body.innerText : "";
    const lines = bodyText.split(/\\n+/).map(s => s.trim()).filter(Boolean);
    function findMoneyAfter(keywords) {
      for (let i = 0; i < lines.length; i++) {
        const lower = lines[i].toLowerCase();
        if (keywords.some(k => lower.includes(k))) {
          const windowText = lines[i] + " " + (lines[i + 1] || "");
          const m = windowText.match(/₫\\s*([\\d\\.,]+)/) || windowText.match(/([\\d\\.,]+)\\s*₫/);
          if (m) {
            const val = parseInt(m[1].replace(/[\\.,]/g, ""), 10);
            if (!Number.isNaN(val)) return val;
          }
        }
      }
      return null;
    }
    const subtotal = findMoneyAfter(["tổng tiền hàng", "tạm tính"]);
    const shippingFee = findMoneyAfter(["tổng tiền phí vận chuyển", "phí vận chuyển"]);
    const voucherDiscount = findMoneyAfter(["tổng cộng voucher giảm giá", "voucher giảm giá", "giảm giá"]);
    const finalTotal = findMoneyAfter(["tổng thanh toán"]);
    const paymentLine = lines.find(l => {
      const f = l.toLowerCase();
      return f.includes("thanh toán khi nhận hàng") || f.includes("shopeepay") || f.includes("spaylater") || f.includes("thẻ tín dụng");
    }) || "";
    const variantLine = lines.find(l => l.toLowerCase().startsWith("loại:") || l.toLowerCase().includes("phân loại")) || "";
    const addressIdx = lines.findIndex(l => l.toLowerCase().includes("địa chỉ nhận hàng"));
    const addressText = addressIdx >= 0 ? lines.slice(addressIdx, addressIdx + 4).join(" ") : "";
    const qtyMatch = bodyText.match(/(?:số lượng|x)\\s*(\\d+)/i);
    const quantity = qtyMatch ? parseInt(qtyMatch[1], 10) : 1;
    const coinsChecked = Boolean(document.querySelector('input[type="checkbox"][aria-label*="Xu" i]:checked'));
    return {
      subtotal, shippingFee, voucherDiscount, finalTotal,
      paymentText: paymentLine, variantLabel: variantLine, addressText, quantity,
      usesShopeeCoins: coinsChecked,
      hasVoucherApplied: voucherDiscount !== null && voucherDiscount > 0,
      hasFreeshipApplied: shippingFee === 0 || bodyText.toLowerCase().includes("miễn phí vận chuyển")
    };
    """

    private static let clickPlaceOrderScript = """
    const btn = Array.from(document.querySelectorAll('button, [role="button"]')).find(b => {
      const t = (b.innerText || "").toLowerCase().trim();
      return (t === "đặt hàng" || t === "đặt mua") && !b.disabled;
    });
    if (btn) { btn.click(); return { clicked: true }; }
    return { clicked: false };
    """

    private static let fetchAccountProfileScript = """
    try {
      const resp = await fetch('/api/v4/account/basic/get_account_info', { credentials: 'include' });
      if (resp.ok) {
        const json = await resp.json();
        const d = json && json.data ? json.data : {};
        if (d && (d.userid || d.username)) {
          const portrait = d.portrait ? ('https://cf.shopee.vn/file/' + d.portrait) : '';
          return {
            ok: true,
            userID: String(d.userid || ''),
            username: String(d.username || ''),
            displayName: String(d.nickname || d.username || ''),
            avatarURL: portrait
          };
        }
      }
    } catch (e) {}
    return { ok: false };
    """

    private override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(
            source: Self.pdpPassiveCaptureScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        config.userContentController = ucc

        self.webView = WKWebView(frame: .zero, configuration: config)
        self.webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

        let inspConfig = WKWebViewConfiguration()
        inspConfig.websiteDataStore = .default()
        inspConfig.defaultWebpagePreferences.allowsContentJavaScript = true
        let inspUCC = WKUserContentController()
        inspUCC.addUserScript(WKUserScript(
            source: Self.pdpPassiveCaptureScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        inspConfig.userContentController = inspUCC
        self.inspectorWebView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900), configuration: inspConfig)
        self.inspectorWebView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

        super.init()
        if let savedData = UserDefaults.standard.data(forKey: "ShopeeHuntMac_AccountProfile"),
           let saved = try? JSONDecoder().decode(ShopeeAccountProfile.self, from: savedData) {
            self.accountProfile = saved
        }
        ucc.add(self, name: "shopeeBridge")
        inspUCC.add(self, name: "shopeeBridge")
        webView.navigationDelegate = self
        inspectorWebView.navigationDelegate = self
        if let url = URL(string: "https://shopee.vn") {
            webView.load(URLRequest(url: url))
        }
        Task { await refreshLoginCookies() }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "shopeeBridge", let dict = message.body as? [String: Any] else { return }
        guard (dict["type"] as? String) == "pdp" else { return }
        let title = (dict["title"] as? String) ?? ""
        let price = (dict["price"] as? Int) ?? Int((dict["price"] as? Double) ?? 0)
        let shopID = (dict["shopID"] as? String) ?? ""
        let shopName = (dict["shopName"] as? String) ?? ""
        let image = (dict["image"] as? String) ?? ""
        let rawVariants = (dict["variants"] as? [[String: Any]]) ?? []
        let parsedVariants: [ProductVariantGroup] = rawVariants.compactMap { v in
            let n = (v["name"] as? String) ?? "Phân loại"
            let opts = (v["options"] as? [String]) ?? []
            return opts.isEmpty ? nil : ProductVariantGroup(name: n, options: opts)
        }
        let isInspector = (message.webView === inspectorWebView)
        let urlStr = (isInspector ? inspectorWebView.url?.absoluteString : webView.url?.absoluteString) ?? currentURLString
        let product = CapturedMacProduct(
            title: title,
            price: price > 100_000_000 ? price / 100_000 : price,
            shopID: shopID,
            shopName: shopName,
            imageURL: image.hasPrefix("http") ? image : (image.isEmpty ? "" : "https://cf.shopee.vn/file/\(image)"),
            url: urlStr,
            variantGroups: parsedVariants,
            pdpLoaded: true
        )
        if isInspector {
            inspectorCapturedProduct = product
        } else {
            lastCapturedProduct = product
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        isLoading = true
        if let u = webView.url?.absoluteString { currentURLString = u }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === inspectorWebView {
            inspectorNavContinuation?.resume()
            inspectorNavContinuation = nil
            return
        }
        isLoading = false
        if let u = webView.url?.absoluteString { currentURLString = u }
        navigationContinuation?.resume()
        navigationContinuation = nil
        Task {
            await refreshLoginCookies()
            if isLoggedIn && accountProfile == nil {
                await fetchAccountProfile(from: webView)
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === inspectorWebView {
            inspectorNavContinuation?.resume()
            inspectorNavContinuation = nil
            return
        }
        isLoading = false
        navigationContinuation?.resume()
        navigationContinuation = nil
    }

    func refreshLoginCookies() async {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let loggedIn = cookies.contains {
            $0.domain.contains("shopee.vn") && (
                ($0.name == "SPC_U" && !$0.value.isEmpty && $0.value != "-") ||
                ($0.name == "SPC_EC" && !$0.value.isEmpty) ||
                ($0.name == "SPC_ST" && !$0.value.isEmpty)
            )
        }
        isLoggedIn = loggedIn
        if !loggedIn {
            accountProfile = nil
            UserDefaults.standard.removeObject(forKey: "ShopeeHuntMac_AccountProfile")
        }
    }

    func fetchAccountProfile(from targetWebView: WKWebView? = nil) async {
        let wv = targetWebView ?? webView
        guard let res = try? await wv.callAsyncJavaScript(
            Self.fetchAccountProfileScript,
            arguments: [:],
            in: nil,
            contentWorld: automationWorld
        ) as? [String: Any], (res["ok"] as? Bool) == true else { return }

        let profile = ShopeeAccountProfile(
            userID: (res["userID"] as? String) ?? "",
            username: (res["username"] as? String) ?? "",
            displayName: (res["displayName"] as? String) ?? "",
            avatarURL: (res["avatarURL"] as? String) ?? ""
        )
        accountProfile = profile
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: "ShopeeHuntMac_AccountProfile")
        }
    }

    func logoutShopee() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies = await store.allCookies()
        for cookie in cookies where cookie.domain.contains("shopee.vn") {
            await store.deleteCookie(cookie)
        }
        isLoggedIn = false
        accountProfile = nil
        UserDefaults.standard.removeObject(forKey: "ShopeeHuntMac_AccountProfile")
        if let url = URL(string: "https://shopee.vn") {
            webView.load(URLRequest(url: url))
        }
    }

    func load(urlString: String, timeoutSeconds: Double = 8.0) async {
        guard let url = URL(string: urlString) else { return }
        currentURLString = urlString
        webView.load(URLRequest(url: url))
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                await withCheckedContinuation { cont in
                    self.navigationContinuation?.resume()
                    self.navigationContinuation = cont
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
            }
            await group.next()
            group.cancelAll()
            self.navigationContinuation?.resume()
            self.navigationContinuation = nil
        }
    }

    private func runJS(_ body: String, arguments: [String: Any] = [:]) async -> [String: Any]? {
        do {
            let result = try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: automationWorld)
            return result as? [String: Any]
        } catch {
            return nil
        }
    }

    func classifyPage() async -> MacWebPageState {
        guard let res = await runJS(Self.classifyPageScript),
              let kind = res["kind"] as? String,
              let state = MacWebPageState(rawValue: kind) else { return .other }
        return state
    }

    private static let directPDPFetchScript = """
    try {
      const endpoints = [
        `/api/v4/pdp/get_pc?shop_id=${shopID}&item_id=${itemID}`,
        `/api/v4/item/get?shopid=${shopID}&itemid=${itemID}`
      ];
      for (const ep of endpoints) {
        const resp = await fetch(ep, { credentials: 'include' });
        if (!resp.ok) continue;
        const json = await resp.json();
        const data = json && json.data ? json.data : null;
        const item = data ? (data.item || data.product || data) : null;
        if (!item || typeof item !== 'object') continue;
        const tiers = item.tier_variations || item.tierVariations || (data && data.tier_variations) || [];
        const title = item.title || item.name || "";
        if (!title && (!Array.isArray(tiers) || tiers.length === 0)) continue;
        const img = item.image || (Array.isArray(item.images) && item.images[0]) || "";
        return {
          ok: true,
          title: String(title),
          price: Number(item.price || item.price_min || 0),
          shopName: String((data && data.shop_detailed && data.shop_detailed.name) || item.shop_name || ""),
          image: String(img),
          variants: Array.isArray(tiers) ? tiers.map(t => ({
            name: String((t && t.name) || "Phân loại"),
            options: Array.isArray(t && t.options) ? t.options.map(String) : []
          })).filter(g => g.options.length > 0) : []
        };
      }
    } catch (e) {}
    return { ok: false };
    """

    private static let extractPDPFromDOMScript = """
    const titleMeta = document.querySelector('meta[property="og:title"]')?.content || document.querySelector('h1')?.innerText || document.title || "";
    const imageMeta = document.querySelector('meta[property="og:image"]')?.content || "";
    const bodyText = document.body ? document.body.innerText : "";
    let price = 0;
    const priceMatch = bodyText.match(/₫\\s*([\\d\\.,]+)/);
    if (priceMatch) {
      const n = parseInt(priceMatch[1].replace(/[\\.,]/g, ""), 10);
      if (!Number.isNaN(n) && n >= 1000) price = n;
    }
    const groups = [];
    const seen = new Set();
    const skip = new Set(["mua ngay", "thêm vào giỏ hàng", "thêm vào giỏ", "chat ngay", "xem shop", "theo dõi", "chia sẻ", "đã thích", "tố cáo", "đồng ý", "xác nhận", "1", "2", "3", "4", "5", "tất cả", "có hình ảnh", "có bình luận"]);

    // Strategy 1: Shopee desktop uses <section> rows containing an <h3> label and a sibling container of <button aria-label="...">
    for (const sec of Array.from(document.querySelectorAll('section, div'))) {
      const heading = sec.querySelector(':scope > h3, :scope > label, :scope > div > h3');
      if (!heading) continue;
      const rawName = (heading.innerText || "").split('\\n')[0].trim();
      if (!rawName || rawName.length > 32) continue;
      const key = rawName.toLowerCase();
      if (seen.has(key) || skip.has(key) || key.includes("số lượng") || key.includes("vận chuyển") || key.includes("đánh giá")) continue;
      const btns = Array.from(sec.querySelectorAll('button')).filter(b => {
        const t = (b.getAttribute('aria-label') || b.innerText || "").replace(/\\s+/g, ' ').trim();
        return t.length > 0 && t.length <= 50 && !skip.has(t.toLowerCase()) && !/^₫|\\d+đ$/i.test(t);
      });
      const opts = Array.from(new Set(btns.map(b => (b.getAttribute('aria-label') || b.innerText || "").replace(/\\s+/g, ' ').trim())));
      if (opts.length >= 1 && opts.length <= 30) {
        seen.add(key);
        groups.push({ name: rawName, options: opts });
      }
      if (groups.length >= 3) break;
    }

    // Strategy 2: Direct .product-variation buttons fallback
    if (groups.length === 0) {
      const varBtns = Array.from(document.querySelectorAll('button.product-variation, button[class*="selection-box"], button[aria-label]')).filter(b => {
        const cls = (b.className || "").toLowerCase();
        if (!cls.includes("variation") && !cls.includes("selection") && !b.closest('[class*="variation"]')) return false;
        const t = (b.getAttribute('aria-label') || b.innerText || "").trim();
        return t.length > 0 && t.length <= 50 && !skip.has(t.toLowerCase());
      });
      const opts = Array.from(new Set(varBtns.map(b => (b.getAttribute('aria-label') || b.innerText || "").trim())));
      if (opts.length >= 1) {
        groups.push({ name: "Phân loại", options: opts });
      }
    }

    const hasBuyBtn = bodyText.toLowerCase().includes("mua ngay") || bodyText.toLowerCase().includes("thêm vào giỏ");
    return {
      title: titleMeta.replace(/\\s*\\|\\s*Shopee.*$/i, "").trim(),
      price,
      image: imageMeta,
      variants: groups,
      pdpLoaded: hasBuyBtn || groups.length > 0
    };
    """

    func claimVisibleVouchers() async -> (clicked: Int, labels: [String]) {
        guard let res = await runJS(Self.claimVisibleVouchersScript) else { return (0, []) }
        return ((res["clicked"] as? Int) ?? 0, (res["labels"] as? [String]) ?? [])
    }

    private func runInspectorJS(_ body: String) async -> [String: Any]? {
        do {
            let result = try await inspectorWebView.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: automationWorld)
            return result as? [String: Any]
        } catch {
            return nil
        }
    }

    func inspectProductURL(_ rawInput: String) async -> CapturedMacProduct? {
        let extractedURL = ShopeeCoreLink.extractFirstShopeeURL(from: rawInput) ?? rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !extractedURL.isEmpty, let url = URL(string: extractedURL) else { return nil }
        let ids = ShopeeCoreLink.productIDs(from: extractedURL)
        let slugTitle = ShopeeCoreLink.titleFromSlug(of: extractedURL) ?? ""

        // Fast path (<300ms): Direct same-origin PDP fetch from the signed-in main webView
        if let ids, let direct = await runJS(Self.directPDPFetchScript, arguments: ["shopID": ids.shopID, "itemID": ids.itemID]),
           (direct["ok"] as? Bool) == true {
            let parsedVariants = ((direct["variants"] as? [[String: Any]]) ?? []).compactMap { v -> ProductVariantGroup? in
                let n = (v["name"] as? String) ?? "Phân loại"
                let opts = (v["options"] as? [String]) ?? []
                return opts.isEmpty ? nil : ProductVariantGroup(name: n, options: opts)
            }
            let rawPrice = (direct["price"] as? Int) ?? Int((direct["price"] as? Double) ?? 0)
            let img = (direct["image"] as? String) ?? ""
            let title = ((direct["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return CapturedMacProduct(
                title: title.isEmpty ? slugTitle : title,
                price: rawPrice > 100_000_000 ? rawPrice / 100_000 : rawPrice,
                shopID: ids.shopID,
                shopName: (direct["shopName"] as? String) ?? "",
                imageURL: img.hasPrefix("http") ? img : (img.isEmpty ? "" : "https://cf.shopee.vn/file/\(img)"),
                url: extractedURL,
                variantGroups: parsedVariants,
                pdpLoaded: true
            )
        }

        // Fallback path: Load page in mounted hidden inspectorWebView and wait for XHR/fetch capture or DOM buttons
        inspectorCapturedProduct = nil
        inspectorWebView.load(URLRequest(url: url))
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                await withCheckedContinuation { cont in
                    self.inspectorNavContinuation?.resume()
                    self.inspectorNavContinuation = cont
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
            }
            await group.next()
            group.cancelAll()
            self.inspectorNavContinuation?.resume()
            self.inspectorNavContinuation = nil
        }

        for _ in 0..<8 {
            if let captured = inspectorCapturedProduct, captured.pdpLoaded {
                var enriched = captured
                if enriched.title.isEmpty { enriched.title = slugTitle }
                if enriched.shopID.isEmpty { enriched.shopID = ids?.shopID ?? "" }
                return enriched
            }
            if let dom = await runInspectorJS(Self.extractPDPFromDOMScript) {
                let domVariants = ((dom["variants"] as? [[String: Any]]) ?? []).compactMap { v -> ProductVariantGroup? in
                    let n = (v["name"] as? String) ?? "Phân loại"
                    let opts = (v["options"] as? [String]) ?? []
                    return opts.isEmpty ? nil : ProductVariantGroup(name: n, options: opts)
                }
                let loaded = (dom["pdpLoaded"] as? Bool) ?? false
                if !domVariants.isEmpty || loaded {
                    let domTitle = ((dom["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalTitle = !domTitle.isEmpty ? domTitle : (inspectorCapturedProduct?.title.isEmpty == false ? inspectorCapturedProduct!.title : slugTitle)
                    let domPrice = (dom["price"] as? Int) ?? 0
                    let domImg = (dom["image"] as? String) ?? ""
                    return CapturedMacProduct(
                        title: finalTitle,
                        price: domPrice > 0 ? domPrice : (inspectorCapturedProduct?.price ?? 0),
                        shopID: inspectorCapturedProduct?.shopID.isEmpty == false ? inspectorCapturedProduct!.shopID : (ids?.shopID ?? ""),
                        shopName: inspectorCapturedProduct?.shopName ?? "",
                        imageURL: !domImg.isEmpty ? domImg : (inspectorCapturedProduct?.imageURL ?? ""),
                        url: inspectorWebView.url?.absoluteString ?? extractedURL,
                        variantGroups: domVariants,
                        pdpLoaded: loaded
                    )
                }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return inspectorCapturedProduct ?? CapturedMacProduct(
            title: slugTitle,
            price: 0,
            shopID: ids?.shopID ?? "",
            shopName: "",
            imageURL: "",
            url: inspectorWebView.url?.absoluteString ?? extractedURL,
            variantGroups: [],
            pdpLoaded: false
        )
    }

    func readCheckoutSnapshot() async -> CheckoutSnapshot {
        guard let res = await runJS(Self.readCheckoutSnapshotScript) else { return CheckoutSnapshot() }
        var slots = Set<VoucherSlot>()
        if (res["hasVoucherApplied"] as? Bool) == true { slots.insert(.platform) }
        if (res["hasFreeshipApplied"] as? Bool) == true { slots.insert(.freeship) }
        return CheckoutSnapshot(
            subtotal: res["subtotal"] as? Int,
            shippingFee: res["shippingFee"] as? Int,
            voucherDiscount: res["voucherDiscount"] as? Int,
            finalTotal: res["finalTotal"] as? Int,
            paymentMethod: CheckoutPaymentMethod.detect(from: (res["paymentText"] as? String) ?? ""),
            appliedVoucherSlots: slots,
            variantLabel: (res["variantLabel"] as? String) ?? "",
            quantity: res["quantity"] as? Int,
            addressText: (res["addressText"] as? String) ?? "",
            usesShopeeCoins: (res["usesShopeeCoins"] as? Bool) ?? false
        )
    }

    func executeHunt(
        task: HuntTaskItem,
        vault: [VaultVoucher],
        onProgress: @escaping @MainActor (HuntRunStatus, String) -> Void
    ) async -> HuntAuditEntry {
        onProgress(.preWarming, "Đang đồng bộ đồng hồ server Shopee...")
        _ = await PrecisionClock.shared.syncWithShopee(sampleCount: 3)

        if !task.voucherClaimURL.isEmpty {
            onProgress(.claimingVoucher, "Đang mở trang thu thập mã giảm giá...")
            await load(urlString: task.voucherClaimURL)
            let p = await classifyPage()
            if p == .botCheck || p == .login {
                return audit(task, "ClaimVoucher", .needsUserAction, "Phát hiện trang \(p.rawValue) — cần bạn tự xác minh.")
            }
            _ = await claimVisibleVouchers()
        }

        onProgress(.running, "Đang mở sản phẩm & chọn phân loại...")
        await load(urlString: task.productURL)
        let pState = await classifyPage()
        if pState == .botCheck || pState == .login {
            return audit(task, "Product", .needsUserAction, "Cần xác minh (\(pState.rawValue)) trên trình duyệt.")
        }

        let buyRes = await runJS(Self.selectVariantsAndBuyScript, arguments: ["variants": task.selectedVariants])
        guard (buyRes?["ok"] as? Bool) == true else {
            return audit(task, "PickVariant", .failed, "Không tìm thấy nút Mua ngay / Mua với voucher.")
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        let cState = await classifyPage()
        if cState == .botCheck || cState == .login {
            return audit(task, "Checkout", .needsUserAction, "Shopee yêu cầu xác minh (\(cState.rawValue)) ở bước thanh toán.")
        }

        onProgress(.running, "Đang tối ưu tổ hợp 3 tầng mã giảm giá...")
        let initial = await readCheckoutSnapshot()
        let plan = MultiSlotVoucherOptimizer.bestCombination(
            from: vault,
            subtotal: initial.subtotal ?? task.rules.maxTotal,
            shippingFee: initial.shippingFee ?? 30_000,
            shopID: task.shopID,
            shopName: task.shopName,
            allowedPayments: task.rules.allowedPaymentMethods,
            webOnly: true,
            at: PrecisionClock.shared.now()
        )
        let code = plan.platformVoucher?.code.isEmpty == false ? (plan.platformVoucher?.code ?? "") : (plan.shopVoucher?.code ?? "")
        _ = await runJS(Self.applyVoucherScript, arguments: ["voucherCode": code])
        try? await Task.sleep(nanoseconds: 600_000_000)

        onProgress(.running, "Đang kiểm tra Checkout Rule Engine...")
        let finalSnap = await readCheckoutSnapshot()
        let report = CheckoutRuleEngine.evaluate(
            snapshot: finalSnap,
            rules: task.rules,
            expectedVariants: task.selectedVariants,
            cancelled: Task.isCancelled
        )

        if !report.passed {
            return audit(task, "RuleGuard", .blockedByRule, "Đã chặn đặt hàng vì vi phạm \(report.violations.count) quy tắc.", finalSnap.finalTotal, plan.selectedVouchers.map(\.title), report.violationMessages)
        }
        if !report.permitsFinalOrder {
            return audit(task, "DryRun", .dryRunPassed, "Chạy thử ĐẠT tất cả Rule! Đã dừng an toàn ngay trước nút Đặt hàng.", finalSnap.finalTotal, plan.selectedVouchers.map(\.title))
        }

        let orderRes = await runJS(Self.clickPlaceOrderScript)
        if (orderRes?["clicked"] as? Bool) == true {
            return audit(task, "PlaceOrder", .done, "Đã bấm Đặt hàng thành công sau khi đạt đủ Rule.", finalSnap.finalTotal, plan.selectedVouchers.map(\.title))
        }
        return audit(task, "PlaceOrder", .failed, "Đạt Rule nhưng không tìm thấy nút Đặt hàng khả dụng.", finalSnap.finalTotal, plan.selectedVouchers.map(\.title))
    }

    private func audit(
        _ task: HuntTaskItem,
        _ phase: String,
        _ outcome: HuntRunStatus,
        _ message: String,
        _ total: Int? = nil,
        _ vouchers: [String] = [],
        _ violations: [String] = []
    ) -> HuntAuditEntry {
        HuntAuditEntry(
            taskID: task.id,
            taskTitle: task.title.isEmpty ? task.productURL : task.title,
            phase: phase,
            outcome: outcome,
            message: message,
            observedTotal: total,
            appliedVouchers: vouchers,
            ruleViolations: violations
        )
    }
}

struct ShopeeMacWebViewRepresentable: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

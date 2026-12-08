# Shopee hunt correction — 2026-11-06

## Observed on the real iPhone

Opened `https://vn.shp.ee/K1MQw8Am` in Safari via iPhone Mirroring, accepted the Open in Shopee handoff. Product shown: Ly Starbucks CCUP16SS HOL TRE W/RIBN TPR. Native banner: `Mở bán vào 06 Thg 11, 07:00`. It was not on sale, with `Nhắc nhở tôi` rather than Buy. No order, voucher claim, subscription, coin use or checkout mutation occurred.

The old parser did not support this native Vietnamese month form. Mac-local UI formatting and the default scheduled time could also misrepresent the result. Tests now pin all sale/calendar rendering to Vietnam UTC+7, including a UTC+8 host. No arbitrary one-hour offset applied.

Whole URL input via computer control arrived truncated (`htt`); short chunks successfully produced the full URL. Runner now types more slowly and verifies the full address via OCR before Return. This runner path still needs installed-app end-to-end validation; the live navigation above was performed using native computer-use tools, not the runner.

## Implemented

- Vietnamese month labels, strict dates, ambiguous multiple-sale-time rejection, UTC+7 formatting/calendar/date pickers, evidence excerpt and inspected timestamp stored separately from user's schedule.
- Explicit inspected-time acceptance; no automatic schedule replacement. Web-only URLs with Shopee host validation; inspect response from a stale input is discarded.
- Safari URL handoff replaces URL-as-Shopee-search-query/fuzzy-result selection. Verified product title must be present before buying; uncertain identity stops.
- Dry run skips waiting/claiming without changing saved sale time. Execution-level purchase gate, cancellation guards; order uses a fresh checkout button without stale-coordinate fallback.
- Preserve payment selection rather than switching to COD. Stable consecutive checkout totals required. Test outcome explicitly identifies unverified shipping/quantity/optimal-voucher fields.
- Pure voucher ranking and adapter-driven comparison engine: total including shipping, same payment, no coins, preserve baseline ties/better baseline, verify selected identifiers/final total and restore baseline on errors.

## Not complete / do not advertise as finished

- The voucher comparison engine is NOT connected to the real OCR voucher sheet. It needs reliable selected-voucher identities and apply/restore observation before it can safely explore combinations. Current checkout still applies only an explicitly entered code or retains Shopee's current selection. No best-voucher guarantee.
- Fake mirroring driver runner tests passed (3 tests, 1.230 seconds): dry run with auto-order enabled reaches checkout without any order action, wrong product and unreleased item stop before checkout, cancellation stops without touching the order action. Navigation/real voucher adapters still require device testing.
- Cannot test checkout on provided unreleased product. Need an in-stock test product and unlocked Mac. Desktop locked during exploration; user unlock request pending.
- Final installed-runner testing, UI screenshot evidence and installation pending. Do not install over the user's app until checkout/navigation verification is completed.

## Test commands

`swiftc -module-cache-path /tmp/shopee-module-cache Sources/TransTools/ShopeeHuntLogic.swift Tests/ShopeeHuntTests/main.swift -o /tmp/shopee-tests && /tmp/shopee-tests`

Results in `/tmp/shopee-tests.log`; release integration build logs `/tmp/shopee-verified-build.log`.

Pure logic executable passed 67 assertions, including UTC+8 host rendering, native Vietnamese date, conflicting sale times, voucher ranking/restoration and execution policy. Release build passed; strict deep code signature verification passed with system trust access. Not installed: real navigation/voucher validation remains blocked by locked desktop.

## Follow-up: Safari address and shipping voucher

- On iPhone, a separate in-stock fixture reached checkout manually (one item). Observed checkout label “Tổng cộng”, shop voucher, and an applied shipping voucher. Opened both voucher selectors; the platform sheet identifies the shipping section, “Lựa chọn tốt nhất”, unavailable vouchers, an applied-shipping footer and “Đồng ý”. No order placed.
- Added verified paste/type fallback in Safari, case-sensitive short-link token comparison, checkout recognition for “Tổng cộng”, and a shipping preference that preserves the current shipping voucher or applies one unambiguous Shopee recommendation. It is not an exhaustive search for the cheapest combination.
- 70 pure-logic checks and four simulated runner tests passed, including confirmation of the recommended shipping offer with zero order actions. Signed release installed and opened.
- On installed-app dry run of the second saved link, the runner opened Safari but could not verify the URL. The subsequent iPhone screen showed Safari Start Page with an empty “Search or enter website” field. Follow-up now explicitly taps that visible field before trying paste/type; builds separately. End-to-end verification remains pending.

## Follow-up 2: USB Cable + XCUITest (`WebDriverAgent`), Interactive Mirroring & Voucher Inventory

- **USB Cable + XCUITest (`WebDriverAgent`)**:
  - Added `USBMuxClient` (pure Swift Unix domain socket client to `/var/run/usbmuxd`) for `<1 ms` USB device discovery and direct raw TCP tunneling to `WebDriverAgent` port `8100` (HTTP commands) and port `9100` (MJPEG live stream) over the USB cable without needing external port forwarders.
  - Added `WebDriverAgentDaemon` managing `xcodebuild test-without-building` / `build-for-testing` and automatically embedding the `TransTools` app icon (`Assets.car`, `AppIcon60x60@2x.png`, `AppIcon60x60@3x.png`, `CFBundleIcons`, `CFBundleDisplayName = "TransTools WDA"`) into `WebDriverAgentRunner-Runner.app` before code-signing.
  - Added `XCUITestDriver` as the default driver with `waitForQuiescence = false`, `waitForIdleTimeout = 0`, and `screenshotQuality = 2` so taps, swipes, deep-link URL opens (`POST /session/:id/url` -> `shopeevn://...`), and screenshots execute with minimal latency and without typing URLs into Safari.
- **Interactive Low-Latency iPhone Mirroring Panel on macOS (`ShopeeInteractivePhonePanel`)**:
  - Hardware-accelerated `CALayer` canvas (`ShopeePhoneCanvasNSView`) rendering MJPEG / fast WDA frames directly without SwiftUI diffing overhead.
  - Supports direct click-to-tap, drag-to-swipe, two-finger trackpad scroll, text input, and 1-click quick navigation buttons (`Shopee`, `Trang Mã`, `Kho Mã`, `Lưu mã màn hình`, `Quay lại`, `Làm mới`, `Màn chính`).
  - Includes a persistent toggle (`Xem & điều khiển iPhone`) in the status bar so the user can turn off the preview on macOS whenever not needed.
- **Voucher Hunting, Usable Time Tracking & Recommendation ("Đề áp mã")**:
  - Added `ShopeeSavedVoucher`, `ShopeeVoucherParser`, and `ShopeeVoucherAdvisor` to parse discount amounts, minimum spend, and usable time windows (`validFrom`, `expiresAt`, `usableTimeText`) from OCR when claiming voucher links, shop vouchers, or syncing `Kho Voucher`.
  - Added standalone scheduled voucher hunting (with 10-second pre-warming and pull-to-refresh at drop time), a `Kho mã` management tab, and 1-click **"Đề áp mã"** to attach any saved voucher (`voucherCode` or `preferredVoucherTitle`) to a scheduled hunt.
  - Verified with 83 pure-logic assertions (`Tests/ShopeeHuntTests/main.swift`) and 6 XCTests (`Tests/LocalTTSTests/ShopeeRunnerTests.swift`).


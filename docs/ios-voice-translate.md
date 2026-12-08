# Trans Tools for iPhone — face-to-face voice translation

The other person speaks **English, Japanese or Chinese (Mandarin)**; the iPhone shows the
**Vietnamese** translation while they talk and can read it aloud. In **two-way mode** (default)
you answer in Vietnamese after the same single mic tap: the app works out who is speaking and
translates your lines into their language. Everything runs on the phone: once the language
packs are downloaded it works in airplane mode.

| Piece | Engine (on device) |
|---|---|
| Speech → text (guest) | Apple `SpeechAnalyzer` + `SpeechTranscriber` (en_US, ja_JP, zh_CN) |
| Speech → text (you) | `SpeechAnalyzer` + `DictationTranscriber` (vi_VN) |
| Who is speaking | both recognisers run at once; per utterance the app keeps the one with the better confidence × "is this Vietnamese?" score (`NLLanguageRecognizer`) |
| Text → Vietnamese | Apple Translation framework, `TranslationSession(installedSource:target:)` (never goes online) |
| Read aloud | `AVSpeechSynthesizer`, voice of the target language |

Requires **iOS 26 or later** (SpeechAnalyzer) on a real iPhone. The Simulator runs the UI but
has no offline speech or translation models.

## Install on your iPhone

1. On the iPhone: **Settings › Privacy & Security › Developer Mode** → on (restart when asked).
2. Connect the iPhone to the Mac (cable, or same Wi-Fi after the first pairing) and tap **Trust**.
3. Open `ShopeeHuntiOS.xcodeproj` in Xcode (the iOS project in this repo; it now holds two apps).
4. Pick the scheme **TransToolsiOS** and your iPhone as the destination, then press **Run (⌘R)**.
   - Signing is automatic with the same team as Săn Remote; bundle id `com.duynk.transtools.ios`.
     If Xcode says the id is taken, change `PRODUCT_BUNDLE_IDENTIFIER` in the target's
     *Signing & Capabilities* to anything unique.
   - With a free Apple ID the install expires after 7 days; just run again from Xcode.
5. If iOS says "Untrusted Developer": **Settings › General › VPN & Device Management** → your
   Apple ID → **Trust**.

Command line instead of Xcode's Run button:

```bash
xcodebuild -project ShopeeHuntiOS.xcodeproj -scheme TransToolsiOS -destination 'generic/platform=iOS' -allowProvisioningUpdates -derivedDataPath build.noindex/TransToolsiOS-DD build
```

```bash
xcrun devicectl list devices
```

```bash
xcrun devicectl device install app --device <device id from the list> build.noindex/TransToolsiOS-DD/Build/Products/Debug-iphoneos/TransToolsiOS.app
```

## Download the language packs (once, with Wi-Fi)

1. Open **Trans Tools** → tap the **↓** button at the top right (**Gói ngôn ngữ**).
2. Tap **Tải tất cả gói còn thiếu**:
   - **Nhận dạng giọng nói** (speech model) for Anh / Nhật / Trung, and under
     **🇻🇳 Bạn nói tiếng Việt (hai chiều)** the Vietnamese one, download inside the app with a
     progress bar.
   - **Dịch Anh → Việt / Nhật → Việt / Trung → Việt** and, for two-way mode,
     **Dịch Việt → Anh / Nhật / Trung** open Apple's download sheet — tap **Tải về** (Download)
     for each row that still shows **Tải**.
3. Every row should end with a green ✓. The header chip on the main screen turns into
   **✈︎ Ngoại tuyến · sẵn sàng** for the selected language (and mode).
4. Better read-aloud voices (optional): **Settings › Accessibility › Spoken Content › Voices** →
   Vietnamese (and English/Japanese/Chinese for two-way) → download an *Enhanced* voice.
5. Check offline: turn on **airplane mode**, pick EN/JA/ZH, tap the mic. If anything is missing
   the app says exactly which pack (e.g. "Thiếu gói giọng nói Tiếng Nhật") and offers
   **Mở Gói ngôn ngữ**.

Downloaded translation packs can also be managed in **Settings › Apps › Translate**.

## Using it

- **Người đối diện nói**: pick what the other person speaks — **🇺🇸 Anh · 🇯🇵 Nhật · 🇨🇳 Trung**.
- Bottom dock: **Hai chiều** | big mic | **Đọc to**.
  - **Hai chiều on** (default): tap the mic once and both of you just talk, taking turns.
    Their lines → Vietnamese (white cards, 👤 Khách); your Vietnamese lines → their language
    (mint cards indented to the right, 🙋 Bạn). Pause briefly (~0.7 s) between turns.
  - **Hai chiều off**: only the other person is heard (one-way, slightly faster and lighter).
  - Mic: **tap** to start and tap again to stop, or **hold** while talking and release.
    Listening starts on touch-down, so the first word is kept.
- While someone speaks, the live card shows their words and a provisional translation that
  firms up sentence by sentence.
- Each finished turn becomes a card: **translation large, original underneath**. Long-press a
  card to copy the translation / the original / both, replay it or delete it. **⋯** copies the
  whole conversation or clears the history (kept on the phone only).
- **Đọc to** reads each translation aloud in the listener's language. While the phone speaks
  the mic is muted, so it does not translate its own voice; listening resumes right after.
- **⋯ › Màn hình cho khách (lật ngược)**: for a phone lying on the table between you. An
  upside-down panel shows the guest, in their language, what they are saying (so they see they
  were heard) and your answers translated. While listening it replaces the language picker.
- Without the Vietnamese packs, two-way mode still starts and translates the guest one way,
  with a note saying which packs to download.
- Listening stops by itself after 3 minutes with nobody speaking (screen and both speech
  models would otherwise keep running). Each new line gives a light haptic tap.

## Mascot, floating window and widget

- **Mascot:** the same characters as the Mac app (Chip Chip and 12 drawn ones) sit in the header, or big on the empty screen. They change pose with the state: waiting, listening, someone speaking, translating, reading aloud, a short cheer after each new line, and asleep after the 3-minute auto-stop. Tap for a hop; choose or hide it in **⋯ › Linh vật**. The drawn characters come from the Mac app's `Sources/TransTools/CritterMascots.swift`, which the iPhone app and widget also compile, so keep that file free of AppKit.
- **Widget (Home Screen small/medium, Lock Screen):** shows the mascot and the newest translated line; tapping it opens the app. App Groups need a paid developer account, so the app passes the line to the widget through a keychain item in the shared group `<team>.com.duynk.transtools.shared` (`TransToolsiOS.entitlements`, used by both targets). The widget target is `TransToolsWidget` (`Sources/TransToolsWidget`), embedded in the app.

## Checks done

- `xcodebuild … -scheme TransToolsiOS` builds cleanly for the Simulator and (signed) for the
  iPhone; installed and opened on an iPhone 14 Plus.
- `scripts/ios-voice-pipeline-check/run.sh` compiles the app's `Core/` sources (+ `AudioIO`) for
  macOS, makes speech with `say`, and feeds each file through the same `LiveTranslationPipeline`
  at real-time pace in 4096-frame chunks like the mic tap. Latest run (macOS 27, M3): 11/11 PASS
  (the last three are one-word-reply conversations: EN g,m,g,m,g,m · JA g,m,g,m · ZH g,m,g,m).

  | Test | Result | Mic stop → all translated |
  |---|---|---|
  | EN one-way, 3 sentences | "Xin lỗi, ga tàu gần nhất ở đâu? / Tôi muốn mua 2 vé đi Tokyo. / Xin vui lòng." | 0.4 s |
  | JA one-way | "Xin lỗi, ga ở đâu vậy? Tôi muốn mua 2 vé đến Tokyo." | 0.75 s |
  | ZH one-way | "Xin chào, bạn có nhà hàng nào ngon gần đây không? Chúng tôi muốn ăn phở Việt Nam." | 0.7 s |
  | EN, 3 sentences with read-aloud between them | all three heard and translated (mic resumes after speaking) | — |
  | Two-way EN ⇄ VI | speakers khách, tôi, khách, tôi — "Anh đi thẳng khoảng 5 phút là tới" → "You'll be there in about 5 minutes if you go straight." | 0.15 s* |
  | Two-way JA ⇄ VI | khách, tôi, khách — VI line → 「約5分ほどまっすぐ行けば着きます。」 | 0.15 s* |
  | Two-way ZH ⇄ VI | khách, tôi, khách — "100.000 đồng" → 「100,000越南盾」 | 0.15 s* |
  | Two-way, audio that crashes Apple's vi model | recogniser restarts itself, speakers still right | 0.15 s* |

  \* two-way lines are translated at each pause, so on stop little is left to do.

- Who-is-speaking scoring: the Vietnamese side is scored by its recogniser's confidence ×
  max(language-model guess, Vietnamese spelling evidence: valid syllables with Vietnamese
  diacritics), so one-word replies ("vâng", "cảm ơn", "được") are recognised; a Japanese/
  Chinese guest's score counts only CJK text; in close calls the person who did not speak last
  gets a 10 % edge (people take turns). If the English model misses a short word ("OK") that the
  Vietnamese model wrote down in English, the line still goes to the English guest. Mic audio is
  resampled to 16 kHz once for both recognisers; levels use vDSP.
- Known limits: a very short English reply that is also a Vietnamese syllable may still go to the wrong side; the first
  word of a turn is sometimes lost when the two speakers leave no pause. Apple's Vietnamese
  model occasionally fails on some audio (`RecogFailed`); the app restarts it within the same
  session.

## Code layout (`Sources/TransToolsiOS`)

- `Core/` — no UIKit; also compiled by the macOS pipeline check.
  - `ConversationLanguage.swift` — languages, `LanguagePair`, `ConversationSpeaker`,
    `ConversationSide` (`.guest(lang)` / `.me(answering:)`).
  - `SpeechRecognizers.swift` — `SpeechRecognizing`, `ListeningMode` (`.oneWay` / `.twoWay`),
    `AnalyzerChannel` (one SpeechAnalyzer + module, auto-restart after a model failure),
    `SingleLanguageRecognizer`, `TwoWayRecognizer` (energy VAD → finalize both channels at each
    pause → pick the speaker), `RecognizerPrewarm`.
  - `OfflinePacks.swift` — pack status/download (`AssetInventory`, `LanguageAvailability`),
    voices, `OfflineTranslator` (installed packs only, cached sessions).
  - `LiveTranslationPipeline.swift` — speech events → committed segments (with speaker) →
    in-order translation, plus live preview of the words still being spoken.
- `App/` — store (history, turns per speaker, read-aloud), mic capture + mute while speaking,
  packs model, colours (Trans Tools mint/teal).
- `Views/` — conversation screen (picker, cards, dock with Hai chiều / mic / Đọc to) and
  **Gói ngôn ngữ**.

Debug launch arguments (Debug builds only): `-demoConversation YES` fills sample history,
`-demoLive YES` adds a live two-way card, `-autoStartListening YES` starts the mic on launch.

---

description: "Task list for realtime EN↔VI two-stream translation and professional Meeting UI"
---

# Tasks: Tối ưu dịch realtime Anh – Việt và giao diện chuẩn chuyên nghiệp

**Input**: Design documents from `specs/001-realtime-en-vi-translation/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Included. Constitution III requires tests for non-UI logic and a failing regression
test for every bug fix. XCTest files go in `Tests/LocalTTSTests/`; standalone checks run via
`scripts/test-*.sh`.

**Organization**: Tasks are grouped by user story so each story can be implemented and tested
on its own.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: US1–US4 from spec.md
- Field constraints are cited as `data-model.md Entity.field`; data-model.md is canonical.

## Path Conventions

Swift package at repository root: app code in `Sources/TransTools/`, new pure meeting logic in
`Sources/TransTools/Meeting/`, shared UI tokens in `Sources/SharedCore/`, XCTest in
`Tests/LocalTTSTests/`, scripts in `scripts/`, docs in `docs/`.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Folder layout and baseline numbers needed to prove later improvements.

- [X] T001 Create `Sources/TransTools/Meeting/` with a short `README.md` stating it holds UI-free meeting logic (stream, coordinator, echo, latency, glossary) per plan.md Structure Decision — *done as a header comment in `MeetingStream.swift`: a `.md` file inside the target triggers a SwiftPM unhandled-file warning*
- [X] T002 [P] Document the standard EN and VI test-audio set (location outside the repo, voices, pauses/noise, reference transcript format, no personal recordings) in `docs/validation/realtime-en-vi-audio-set.md`
- [ ] T003 [P] Build the v1.4.6 baseline with `./scripts/build-app.sh`, run the EN test audio through it with recognition trace on, and record WER/CER and CPU/RSS (via `scripts/measure-macos-cpu.py`) in `docs/validation/realtime-en-vi-baseline.md`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Shared data types, persistence compatibility and the single-stream pipeline
extraction that every story builds on. Behavior for the user must stay identical to v1.4.6.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

### Tests for Foundational ⚠️ (write first, confirm they fail)

- [X] T004 [P] Backward-compatibility tests in `Tests/LocalTTSTests/MeetingRecordCompatibilityTests.swift`: decode a v1.4.6 `meeting_sessions.json` fixture without new fields (new fields nil/false), and round-trip a record carrying data-model.md `CaptionRecord.streamRole`, `CaptionRecord.echoSuspected`, `CaptionRecord.latency` and `MeetingSession.streams` per contracts/session-record.md
- [X] T005 [P] Extend `Tests/LocalTTSTests/MeetingCheckpointTests.swift`: journal events carry data-model.md `Caption.streamRole` and `Caption.echoSuspected`; recovery restores them; existing recovery rules unchanged
- [X] T006 [P] State-machine tests in `Tests/LocalTTSTests/MeetingStreamStateTests.swift` for data-model.md `MeetingStreamState` transitions (off → preparing → listening ↔ paused, blocked/degraded with reason and action, any → off)

### Implementation for Foundational

- [X] T007 [P] Define data-model.md `MeetingStreamRole`; `MeetingStreamConfig` with data-model.md `MeetingStreamConfig.role`, `MeetingStreamConfig.audioSource`, `MeetingStreamConfig.sourceLanguage`, `MeetingStreamConfig.targetLanguage`, `MeetingStreamConfig.provider`, `MeetingStreamConfig.enabled` and their validation rules; and data-model.md `MeetingStreamState` with reason/action payloads in `Sources/TransTools/Meeting/MeetingStream.swift`; persist one config per role in UserDefaults
- [X] T008 [P] Define data-model.md `CaptionLatency` (fields `speechStartAt`, `firstPartialShownAt`, `speechEndAt`, `finalizedAt`, `translationShownAt`) and its derived `translationDelay` in `Sources/TransTools/Meeting/CaptionLatency.swift`
- [X] T009 Add data-model.md `Caption.streamRole`, `Caption.state`, `Caption.echoSuspected`, `Caption.latency` to `Caption` in `Sources/TransTools/App.swift` and map them in `Caption.record` (depends on T007, T008)
- [X] T010 Add optional data-model.md `CaptionRecord.streamRole`, `CaptionRecord.echoSuspected`, `CaptionRecord.latency` and `MeetingSession.streams` in `Sources/TransTools/MeetingRecords.swift`, keeping `audioSource` written as described in contracts/session-record.md (depends on T007, T008)
- [X] T011 Write the new record fields through checkpoint/backup/journal in `Sources/TransTools/MeetingCheckpointStore.swift` (depends on T010)
- [X] T012 Extract per-stream state and flow from `MeetingModel` (capture, `LiveSpeech`, reconciler state such as rotation tail/continuation/current ID, translation queue and workers) into `MeetingStreamPipeline` in `Sources/TransTools/Meeting/MeetingStreamPipeline.swift`, emitting the events in contracts/stream-pipeline.md; one pipeline instance per stream
- [X] T013 Create `MeetingStreamCoordinator` in `Sources/TransTools/Meeting/MeetingStreamCoordinator.swift` that owns the merged caption list, stream states and generation filtering per contracts/stream-pipeline.md, initially with only the `partner` stream (depends on T012)
- [X] T014 Rewire `MeetingModel.start()`, `stop()`, `receive`, `scheduleTranslation` and checkpoint calls in `Sources/TransTools/App.swift` to go through the coordinator with one `partner` pipeline built from the current `source`/language settings (depends on T013)
- [X] T015 Expose whether recognition is on-device from `LiveSpeech` in `Sources/TransTools/Services.swift`; when `supportsOnDeviceRecognition` is false, the pipeline enters `blocked(serverRecognitionNeedsConsent)` instead of silently using Apple servers, and stores the user's one-time consent (research.md R3, Constitution I)
- [ ] T016 Run `swift build`, `swift test` and `zsh scripts/test-meeting-stream.sh`, then do one live single-stream meeting to confirm captions, translation, pin and recovery behave as in v1.4.6

**Checkpoint**: Single-stream meeting works through the new pipeline/coordinator; stories can start

> Implementation note (T012–T014): the merged `captions` list stays on `MeetingModel` because the existing views read it directly; `MeetingStreamCoordinator` is a set of pure ordering/locking/filtering rules, and each `MeetingStreamPipeline` edits only its own rows through the `MeetingStreamHost` protocol.

---

## Phase 3: User Story 1 - Phụ đề Anh → Việt nhanh, ổn định (Priority: P1) 🎯 MVP

**Goal**: Fast, stable EN→VI captions with measured latency (SC-001, SC-002, SC-003, SC-005).

**Independent Test**: Play the standard EN audio through system audio with only the Đối tác
stream on; measure translation delay p50/p95, count rewrites of locked captions, compare WER with
the T003 baseline (quickstart.md §3 row 1, §4).

### Tests for User Story 1 ⚠️

- [X] T017 [P] [US1] Latency tests in `Tests/LocalTTSTests/CaptionLatencyTrackerTests.swift`: p50/p95 per role and per 10-caption window from fixed timestamps; tracker holds no caption text
- [X] T018 [P] [US1] Locking tests in `Tests/LocalTTSTests/MeetingStreamCoordinatorTests.swift`: once the final translation is shown, data-model.md `Caption.state` becomes `locked` and later `partial`/`finalized` events for that ID are rejected; state only moves forward
- [X] T019 [P] [US1] Segmentation tests in `Tests/SpeechTextReconcilerTests/main.swift`: long sentences split at punctuation/pauses so a caption fits ≤ 3 subtitle lines at the default font, without dropping or duplicating words
- [X] T020 [P] [US1] Script tests in `Tests/test_meeting_stream_metrics.py` for latency p50/p95 and stream-attribution accuracy computed from trace data

### Implementation for User Story 1

- [X] T021 [P] [US1] Implement `CaptionLatencyTracker` in `Sources/TransTools/Meeting/CaptionLatencyTracker.swift`, filling data-model.md `CaptionLatency` fields from pipeline events and UI display callbacks
- [X] T022 [US1] Record latency milestones in `Sources/TransTools/MeetingRecognitionTrace.swift` (timestamps only, no audio) and set data-model.md `Caption.latency` from the tracker in the coordinator (depends on T021)
- [X] T023 [US1] Add latency p50/p95 and stream-attribution reporting to `scripts/evaluate-meeting-stream.py` (depends on T020, T022)
- [X] T024 [US1] Implement caption locking (data-model.md `Caption.state` partial → finalized → locked) in `Sources/TransTools/Meeting/MeetingStreamCoordinator.swift` (depends on T018)
- [X] T025 [US1] Change `CaptionSegmenter` in `Sources/TransTools/SpeechTextReconciler.swift` to split by displayed characters at natural boundaries (≤ 3 lines at default font) instead of word counts (depends on T019)
- [X] T026 [US1] Apply the 3-caption display backlog over the merged list using `CaptionPresentationPolicy` in `Sources/TransTools/CaptionPresentationPolicy.swift` and the coordinator; extend `Tests/LocalTTSTests/CaptionPresentationPolicyTests.swift` for merged lists
- [X] T027 [US1] Gate partial translation (`publishPartialTranslation`) behind data-model.md `SubtitleDisplayPreferences.earlyTranslation` (default off) in `Sources/TransTools/Meeting/MeetingStreamPipeline.swift`; the final translation replaces the partial one
- [X] T028 [US1] Provider errors for the `partner` stream in `Sources/TransTools/Meeting/MeetingStreamPipeline.swift`: network/key/quota/missing language pack → `degraded`/`blocked` with an actionable message, captions keep flowing, no automatic switch to an online provider (FR-012, FR-013)
- [ ] T029 [US1] Suppress empty/garbage captions during long silence or music-only audio in `Sources/TransTools/Meeting/MeetingStreamPipeline.swift`, keeping the listening indicator active; add a regression case to `Tests/SpeechAudioPolicyTests/main.swift`
- [X] T030 [US1] Render only the recent caption window in the live meeting list in `Sources/TransTools/App.swift` (lazy list), keeping the full list in the model for review/export
- [ ] T031 [US1] Run the EN test audio, then tune `LiveTranslationPacing` thresholds in `Sources/TransTools/LiveTranslationPacing.swift` only where measurements show a gain; update `Tests/LiveTranslationPacingTests/main.swift` for any changed threshold
- [ ] T032 [US1] Measure SC-001, SC-002, SC-003 and a 2-hour run for SC-005 against the T003 baseline and record the results in `docs/validation/realtime-en-vi-us1.md`

> Implementation note: latency is measured in-app from the last recognized update of a caption
> (`Caption.end`) to its final translation on screen, so recognizer lag is not included; SC-001 and
> SC-002 still need the stopwatch/recording measurement in T032. `firstPartialShownAt` is not filled
> in-app (no reliable speech-onset time yet). T029 is open: its regression case belongs in
> `Tests/SpeechAudioPolicyTests/main.swift`, which currently stops at an existing pacing check.

**Checkpoint**: EN→VI captions meet the measured targets with a single stream (MVP)

---

## Phase 4: User Story 2 - Hai luồng song song (Priority: P2)

**Goal**: System audio (Đối tác, EN→VI) and microphone (Tôi, VI→EN) in one session, ordered,
labeled, with no echo duplicates (FR-008, FR-009a, FR-009b, SC-010).

**Independent Test**: Play EN audio through system audio and VI audio through the mic at the
same time; check labels, ordering, VI→EN translations, no duplicates with speakers instead of
headphones (quickstart.md §3 rows 2–4).

### Tests for User Story 2 ⚠️

- [X] T033 [P] [US2] Merge tests in `Tests/LocalTTSTests/MeetingStreamCoordinatorTests.swift`: two streams ordered by `start`, ties put `partner` first, each caption keeps data-model.md `Caption.streamRole`; a `blocked` mic stream does not stop `partner`
- [X] T034 [P] [US2] Echo policy tests in `Tests/LocalTTSTests/EchoSuppressionPolicyTests.swift`: ≥ 70% overlap with partner speech and mic energy within 6 dB → suppress; no partner activity → keep; low Vietnamese-confidence text during partner speech → suppress with reason (contracts/stream-pipeline.md)
- [X] T035 [P] [US2] Config validation tests in `Tests/LocalTTSTests/MeetingStreamStateTests.swift` for data-model.md `MeetingStreamConfig.audioSource` (`me` only microphone, `partner` never microphone) and `MeetingStreamConfig.targetLanguage` differing from `sourceLanguage`

### Implementation for User Story 2

- [X] T036 [P] [US2] Implement `EchoSuppressionPolicy` in `Sources/TransTools/Meeting/EchoSuppressionPolicy.swift` with default thresholds recorded to the trace (depends on T034)
- [X] T037 [P] [US2] Allow two `AudioCapture` instances at once and enable voice processing on the microphone input node when the partner stream is active in `Sources/TransTools/Capture.swift`; emit `audioActivity` energy events at ≤ 10 Hz
- [X] T038 [US2] Add the `me` pipeline (vi-VN on-device `SFSpeechRecognizer`, its own Apple `TranslationSession` vi→en with warm-up) and run both pipelines from the coordinator in `Sources/TransTools/Meeting/MeetingStreamCoordinator.swift` (depends on T036, T037)
- [X] T039 [US2] Check the vi→en Apple language pack at session preparation and show the install action when missing in `Sources/TransTools/Meeting/MeetingStreamPipeline.swift` (research.md R4)
- [X] T040 [US2] Apply `EchoSuppressionPolicy` when a `me` caption is finalized and set data-model.md `Caption.echoSuspected`; suppressed captions stay in the record but not in live subtitles (depends on T038)
- [X] T041 [US2] Microphone permission handling per stream in `Sources/TransTools/App.swift` and the pipeline: missing mic or system-audio permission blocks only that stream with a "Cấp quyền" action
- [X] T042 [US2] Persist both stream configs and write data-model.md `MeetingSession.streams` plus legacy `audioSource` when saving sessions in `Sources/TransTools/App.swift` (`saveCurrentSession`)
- [X] T043 [US2] Add "Đối tác:"/"Tôi:" prefixes from data-model.md `CaptionRecord.streamRole` in Word/TXT/SRT export in `Sources/TransTools/App.swift` and `Sources/TransTools/NotebookSubtitleExport.swift`; extend `Tests/LocalTTSTests/NotebookSubtitleExportTests.swift`
- [X] T044 [US2] Per-caption copy actions (original, translation, both) for both streams in the meeting list in `Sources/TransTools/App.swift` (FR-020)
- [ ] T045 [US2] Calibrate echo thresholds with the test-audio set on speakers and headphones; record SC-010 results and CPU for two streams vs the T003 baseline in `docs/validation/realtime-en-vi-us2.md`

> Implementation note: `audioActivity` comes from each stream's existing level meter (≤ 10 Hz)
> rather than a new event in `Capture.swift`; the two streams are started from `MeetingModel`,
> with the pure rules (`roles`, `runningRoles`, translation limits) in `MeetingStreamCoordinator`.
> The Tôi stream translates the meeting pair in reverse (target → source). Echo is judged when a
> Tôi caption is finalized, so its partial text can show briefly before it is hidden. Auto-speak is
> off while the Tôi microphone runs. Exports skip echo-suspected rows; the notebook keeps them.
> Not verified without live audio: voice processing with the speech recognizer (input format),
> echo thresholds (T045), the vi→en pack check on a Mac without the pack.

**Checkpoint**: Two-stream meetings work; US1 still passes with the mic stream off

---

## Phase 5: User Story 3 - Giao diện chuẩn chuyên nghiệp (Priority: P3)

**Goal**: Shared UI guideline plus a redesigned Meeting screen and floating subtitles (FR-014–
FR-019, FR-021, FR-022, FR-017a, SC-006, SC-007, SC-009).

**Independent Test**: Contrast/typography tests pass; 5 test users complete the 5 US3 tasks; VoiceOver
and keyboard-only run of quickstart.md §3 rows 6–8 and 10.

### Tests for User Story 3 ⚠️

- [X] T046 [P] [US3] Extend `Tests/LocalTTSTests/DesignSystemTests.swift`: `ContrastChecker` computes WCAG ratios; every Meeting/subtitle text/background pair reaches 4.5:1 in light and dark, including subtitle backgrounds at the minimum of data-model.md `SubtitleDisplayPreferences.backgroundOpacity`
- [X] T047 [P] [US3] Preference tests in `Tests/LocalTTSTests/SubtitlePreferencesTests.swift`: data-model.md `SubtitleDisplayPreferences.fontStep`, `.backgroundOpacity` and `.contextSentences` clamp to their ranges; existing keys (`SubtitleFontSize`, `SubtitleDisplayMode`, `SubtitleHUDContext`) migrate without losing values

### Implementation for User Story 3

- [X] T048 [P] [US3] Add `TransToolsTypography` (text-style based scale), semantic status colors (listening, paused, on-device, online, warning, error), two stream label colors and `ContrastChecker` in `Sources/SharedCore/Theme.swift` (research.md R9)
- [X] T049 [P] [US3] Write the shared UI guideline (type scale, light/dark palette, spacing 4/8/12/16/24, controls 28/32/36 pt, control states, Vietnamese label wording) in `docs/design/ui-guidelines.md` (FR-017a)
- [X] T050 [US3] Implement data-model.md `SubtitleDisplayPreferences` (fields `fontStep`, `backgroundOpacity`, `mode`, `position`, `contextSentences`, `hideFromScreenSharing`, `earlyTranslation`) with migration from existing keys in `Sources/TransTools/Meeting/SubtitleDisplayPreferences.swift` (depends on T047)
- [X] T051 [US3] Rebuild the pre-start Meeting screen in `Sources/TransTools/App.swift`: one primary Start action, Đối tác and Tôi stream cards, readiness checks with actions, headphone hint (contracts/meeting-ui.md §1) (depends on T048)
- [X] T052 [US3] Rebuild the running Meeting screen in `Sources/TransTools/App.swift`: labeled captions with text + color, per-stream status bar with latest delay, review filter for suppressed captions (contracts/meeting-ui.md §2) (depends on T048)
- [X] T053 [US3] Restyle `Sources/TransTools/FloatingSubtitleView.swift` with the guideline tokens: stream labels, compact status row, latency warning (> 3 s show, < 2 s hide), settings for all `SubtitleDisplayPreferences` fields, pin and "Về trực tiếp" (contracts/meeting-ui.md §3) (depends on T048, T050)
- [X] T054 [US3] Apply `NSWindow.sharingType = .none` to the subtitle panel when data-model.md `SubtitleDisplayPreferences.hideFromScreenSharing` is on, in the overlay code of `Sources/TransTools/App.swift` (`showOverlay`) (FR-021)
- [X] T055 [US3] Add the "Cuộc họp" menu with ⌘⇧R, ⌘⇧T, ⌘⇧M, ⌘⇧L and tooltips in `Sources/TransTools/App.swift`, avoiding existing shortcuts (contracts/meeting-ui.md §4)
- [ ] T056 [US3] Accessibility pass on the Meeting screen and subtitles in `Sources/TransTools/App.swift` and `Sources/TransTools/FloatingSubtitleView.swift`: Vietnamese labels and values, reading order (label, original, translation), full Tab navigation with visible focus (contracts/meeting-ui.md §5)
- [X] T057 [US3] Unify error messages to "[Luồng] · what happened · [action]" in `Sources/TransTools/Meeting/MeetingStreamPipeline.swift` and the views (contracts/meeting-ui.md §6)
- [ ] T058 [US3] Verify `sharingType` with Zoom, Google Meet (Chrome), Microsoft Teams and the system screenshot tool; note any app that still captures the panel next to the option and in `docs/validation/realtime-en-vi-us3.md` (research.md R10)
- [ ] T059 [US3] Audit the Meeting screen and subtitles for values outside the guideline (SC-009), run the 5-task test with 5 users (SC-006), and record results in `docs/validation/realtime-en-vi-us3.md`

> Implementation note: the new Meeting parts live in `Sources/TransTools/Meeting/MeetingStreamViews.swift`
> and `MeetingReadiness.swift`, placed into `MeetingView`; the existing control bar stays above them.
> At background opacity below 100% subtitle text gets a white outline: a 40% board cannot keep
> 4.5:1 over every desktop, so data-model.md's "≥ 0.4 keeps contrast" holds only with the outline.
> T056 is open: Vietnamese labels, values and reading order are done, but full Tab navigation
> with visible focus has not been checked. Nothing here was looked at in the running app yet.
> Lần 2: T051, T052 and T055 described the Meeting screen and the "Cuộc họp" app menu inside the
> main window. Phase 5b moves those parts into the menu bar panel and the right-click menu
> (T079, T080, T086); the work stays checked because its views are reused there.

**Checkpoint**: Meeting UI follows the shared guideline and passes accessibility checks

---

## Phase 5b: User Story 3 (lần 2) - Vỏ ứng dụng thanh menu, panel công cụ, kính mờ (Priority: P3)

**Goal**: No main window. Meeting runs in the menu bar panel; the 5 tools open as compact or
expanded floating panels from the menu bar or the mascot wheel; Settings is the only window; all
panels use frosted glass with a contrast tint (FR-017, FR-017b, FR-022, FR-022a–d; Clarifications
2026-12-07, lần 2; research.md R12–R18; contracts/shell-ui.md).

**Independent Test**: Panel-destination and glass-contrast tests pass; quickstart.md §3 rows
12–18 pass; glass cost and panel open time measured (quickstart.md §4 step 4).

> This phase replaces the native main-window shell built earlier on 2026-12-07 (sidebar,
> unified toolbar, flat Meeting screen; not in this task list). Its parts `MeetingStreamSetupView`,
> `MeetingWarningBar`, `CaptionCardView`, `MeetingToolbarControls` menus and the
> `primaryActionFill`/`stopActionFill` tokens are reused in the menu bar panel.

### Tests for User Story 3 (lần 2) ⚠️

- [X] T071 [P] [US3] Destination tests in `Tests/LocalTTSTests/PanelDestinationTests.swift`: every legacy tab index 0–6 maps to the destination in data-model.md `PanelDestination`, unknown indexes map to `meeting`, and no destination opens a main window (FR-022a)
- [X] T072 [P] [US3] Glass contrast tests in `Tests/LocalTTSTests/DesignSystemTests.swift`: primary and secondary text over `TransToolsSurface.glassTint` composited on pure white and on pure black reach 4.5:1 in light and dark (FR-017b, contracts/shell-ui.md §6)
- [X] T073 [P] [US3] Panel state tests in `Tests/LocalTTSTests/ToolPanelStateTests.swift`: data-model.md `ToolPanelState.size` defaults to `compact`, `ToolPanelState.expandedFrame` is at least 720 × 560, saved per `ToolPanelState.tool` and clamped to the visible frame; data-model.md `MenuBarPanelPreferences.pinned` defaults to false

### Spike

- [ ] T074 [US3] Build `TranslationHostPanel` in `Sources/TransTools/Shell/TranslationHostPanel.swift`: an always-alive, transparent, click-through, non-activating panel hosting `AppleTranslationContainer` and the bidirectional warm-up; confirm Quick translate gets an Apple session with no other window open; if not, use the fallback in research.md R18 and record the result there
  > Built; the Apple-session check with no other window open (quickstart row 17) is not run yet, so this stays open.

### Implementation for User Story 3 (lần 2)

- [X] T075 [P] [US3] Add `glassTint` tokens to `Sources/SharedCore/Theme.swift` and `GlassPanelBackground` (`NSVisualEffectView` `.popover`, behind-window blending, tint layer, 14 pt radius, `separator` hairline) in `Sources/SharedCore/GlassPanelBackground.swift` (depends on T072)
- [X] T076 [P] [US3] Implement data-model.md `PanelDestination` and `PanelRouter.open(_:)` in `Sources/TransTools/Shell/PanelDestination.swift` (depends on T071)
- [X] T077 [US3] Generalize `MascotMiniToolsController` into `ToolPanelController` in `Sources/TransTools/Shell/ToolPanelController.swift`: one shared panel; compact size shows the existing mini views; "Mở rộng" shows `QuickTranslateView`, `MeetingNotebookView`, `LearningStudioView`, `AIConversationView` or `TextReaderView`; data-model.md `ToolPanelState.size`, `ToolPanelState.expandedFrame` and `ToolPanelState.anchor`; release the hosted view on close; replaces `openFull` (depends on T073, T075, T076)
- [X] T078 [US3] Check each full view at 720 × 560 in the expanded panel and switch to a one-column layout where split views, toolbars or sheets break, in `Sources/TransTools/App.swift` (`QuickTranslateView`), `Notebook.swift`, `LearningStudio.swift`, `AIConversation.swift` and `TextReader.swift` (research.md R14) (depends on T077)
- [X] T079 [US3] Build `MenuBarMeetingPanelView` in `Sources/TransTools/Shell/MenuBarMeetingPanelView.swift` to replace `TransToolsMenuBarPopoverView`: header with status, pair, engine and pin; the two streams with Start/Stop; `MeetingWarningBar`; transcript limited by data-model.md `MenuBarPanelPreferences.transcriptRowLimit` with auto-scroll unless scrolled up; footer (export, save, clear); tool strip with badges (contracts/meeting-ui.md §1–2, contracts/shell-ui.md §2) (depends on T075, T076)
- [X] T080 [US3] Update `MenuBarManager` in `Sources/TransTools/App.swift`: 420 pt panel up to 70% of the visible frame, data-model.md `MenuBarPanelPreferences.pinned` turns off outside-click dismissal, status dot while running, right-click menu with the items and shortcuts in contracts/shell-ui.md §5 (depends on T079)
- [X] T081 [US3] Build `SettingsWindowView` in `Sources/TransTools/Shell/SettingsWindowView.swift` (section list, `SettingsDashboardView`, About, Update) and add the SwiftUI `Settings` scene in `Sources/TransTools/App.swift`; open it with `openSettings` and switch to `.regular` only while it is open (research.md R12)
  > Done with a change: an AppKit `SettingsWindowController` window, since `openSettings` cannot be called from AppKit; the SwiftUI `Settings` scene only carries the commands and closes itself at launch (research.md R12).
- [X] T082 [US3] Route every `showMainWindow()` and `selectedDashboardTab` call through `PanelRouter` in `App.swift`, `CommandPaletteView.swift`, `FloatingSubtitleView.swift`, `LearningStudio.swift`, `MascotFeatureWheel.swift`, `MascotMiniTools.swift`, `MeetingMinutesSheetView.swift`, `Notebook.swift`, `NotebookAssistant.swift`, `SubtitleQuickComposer.swift` and `TextReader.swift` under `Sources/TransTools/` (depends on T076, T077, T080, T081)
- [X] T083 [US3] Remove the main window from `Sources/TransTools/App.swift`: `WindowGroup`, `MainDashboardView`, the sidebar and settings column, `attachMainWindow` and window-fit code; move the storage error and the quit-with-unsaved-notebook error into the menu bar panel; keep `--mascot-preview` reachable; delete `TransToolsMenuBarPopoverView.swift` (research.md R12 table) (depends on T074, T082)
- [X] T084 [US3] Show the command palette in its own glass panel opened from the right-click menu and ⌘K, in `Sources/TransTools/CommandPaletteView.swift` and `Sources/TransTools/App.swift` (depends on T075, T083)
- [X] T085 [US3] Update `Sources/TransTools/MascotFeatureWheel.swift`: remove the main-window item, add "Bảng cuộc họp" and "Cài đặt", show the running dot; wire mascot show/hide from the tool strip and right-click menu using data-model.md `MenuBarPanelPreferences.mascotVisible` (contracts/shell-ui.md §4) (depends on T076)
- [X] T086 [US3] Make ⌘⇧R, ⌘⇧T, ⌘⇧M, ⌘⇧L, ⌘K and ⌘, work while any Trans Tools panel is key, without registering them globally; add the global ⌥M "Mở bảng Cuộc họp" in `GlobalHotkeyManager` in `Sources/TransTools/Vocabulary.swift`, controlled by data-model.md `MenuBarPanelPreferences.openPanelHotkeyEnabled` with a switch in Settings (research.md R17) (depends on T080)
  > The global key is ⌥M (⌥T was already taken). The ⌘⇧ keys come from the app's command menus; pressing them for real is quickstart row 18, still open under T090.
- [X] T087 [US3] Apply `GlassPanelBackground` to the tool panel, mascot wheel and command palette; below 100% opacity the subtitle background uses the material plus dark tint and the existing outline, in `Sources/TransTools/MascotMiniTools.swift`, `MascotFeatureWheel.swift`, `CommandPaletteView.swift` and `FloatingSubtitleView.swift` (depends on T075, T077)
  > The subtitle board stays light paper with dark ink, so below 100% it fades over a light material instead of a dark tint; the outline stays at full strength.
- [X] T088 [US3] Accessibility for the menu bar panel, tool panel and mascot wheel: Tab and arrow navigation, Esc closes, panel name announced on open, Vietnamese labels on icon-only buttons (contracts/shell-ui.md §7), in the `Sources/TransTools/Shell/` views and `MascotFeatureWheel.swift`
- [X] T089 [P] [US3] Rewrite §3 of `docs/design/ui-guidelines.md` for the menu bar shell, tool panel sizes and the glass style with its tint rule (FR-017a, FR-017b)
- [ ] T090 [US3] Run quickstart.md §3 rows 12–18, measure the glass cost (quickstart.md §4 step 4) and the menu bar panel open time with 3,000 captions (target ≤ 300 ms), and record results in `docs/validation/realtime-en-vi-us3.md`
  > Partly done in `docs/validation/realtime-en-vi-us3.md`: glass cost measured, rows 12 and 15 checked. Still open: rows 13, 14, 16–18 and the 3,000-caption open time.

**Checkpoint**: The app runs with no main window; every former tab opens as a panel; T056 and
T059 now cover the menu bar panel, tool panel and mascot wheel as well

---

## Phase 6: User Story 4 - Thuật ngữ và tên riêng nhất quán (Priority: P4)

**Goal**: Structured glossary applied to recognition, display and both translation paths
(FR-023, FR-024, SC-008).

**Independent Test**: Add 10 terms, play audio containing them, check renderings in captions and
translations (quickstart.md §3 row 9).

### Tests for User Story 4 ⚠️

- [X] T060 [P] [US4] Glossary tests in `Tests/LocalTTSTests/MeetingGlossaryTests.swift`: legacy string migration (lines with `=`, extra spaces, multiple `=`, Vietnamese diacritics, blank lines); validation of data-model.md `GlossaryEntry.sourceTerm` (non-empty, unique case-insensitively per `appliesTo`) and `GlossaryEntry.rendering` (`translate` needs non-empty text); token protect/restore; lost token falls back to plain translation

### Implementation for User Story 4

- [X] T061 [US4] Implement data-model.md `GlossaryEntry` (fields `id`, `sourceTerm`, `rendering`, `appliesTo`, `enabled`) and `MeetingGlossary` (storage key, one-time migration that keeps the legacy key, legacy text write-back) in `Sources/TransTools/Meeting/MeetingGlossary.swift` (depends on T060)
- [X] T062 [US4] Feed enabled source terms (max 100, filtered by data-model.md `GlossaryEntry.appliesTo`) into each stream recognizer's `contextualStrings` in `Sources/TransTools/Services.swift` (`LiveSpeech.start`)
- [X] T063 [US4] Protect glossary terms with placeholder tokens around Apple translation and normalize matched source spellings for display in `Sources/TransTools/Meeting/MeetingStreamPipeline.swift`; AI providers keep using `AITranslator.glossaryRules` in `Sources/TransTools/Services.swift`
- [X] T064 [US4] Replace the glossary `TextEditor` with an editable table (term, rendering, applies to, enabled; add, inline edit, delete with undo, paste-import of legacy lines) in `Sources/TransTools/SettingsDashboardView.swift` (contracts/glossary.md)
- [ ] T065 [US4] Measure SC-008 with the 10-term audio and record results in `docs/validation/realtime-en-vi-us4.md`

> Implementation note: the glossary lives in `Sources/TransTools/Meeting/MeetingGlossary.swift`
> and the table in `Sources/TransTools/Meeting/GlossaryEditorView.swift`. Recognition hints are
> set per stream when `MeetingStreamPipeline` starts recognition (`LiveSpeech.contextualStrings`).
> Spelling is normalized for display when a caption is finalized, not on every partial update.
> For Apple translation, terms are swapped for made-up tokens (`Zqx0q`) and put back afterwards;
> if the translator drops or changes a token, the caption is translated again without the
> glossary and the fallback is written to the recognition trace. That token approach has only
> been tested in unit tests, not against real Apple Translation output; T065 will show how often
> it falls back. AI providers keep receiving the glossary as text through `glossaryRules`.

**Checkpoint**: All user stories independently functional

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Documentation, parity notes and the final validation run.

- [X] T066 [P] Update the Meeting feature section, privacy section (two streams, online-recognition consent) and docs index in `README.md`
- [X] T067 [P] Record the Windows parity gap (two streams, structured glossary, UI guideline) in `docs/windows-build-guide.md`
- [X] T068 [P] Update `docs/local-meeting-translation.md` and `docs/meeting-reliability-2026-10-07.md` references to the new pipeline, or add a dated follow-up doc linking them
- [X] T069 Remove code made dead by the pipeline extraction from `Sources/TransTools/App.swift` and confirm `MeetingModel` only holds UI state and coordinator calls
- [ ] T091 [P] Describe the menu bar app (no main window, tool panels, ⌥M) in `README.md` and the "Giao diện" paragraph of `docs/realtime-en-vi-meeting.md`
- [ ] T092 [P] Add the menu bar shell and glass style to "Chưa có trên Windows" in `docs/windows-build-guide.md`
- [ ] T070 Run every quickstart.md step (automated, manual table, measurements) and write `docs/validation/realtime-en-vi-YYYY-MM-DD.md` with what was verified and what was not

> Implementation note: the new overview is `docs/realtime-en-vi-meeting.md`; the two older meeting
> docs link to it. T069: nothing became unused through the pipeline extraction (checked against
> HEAD and the pre-change copy). The declarations that lost their last caller since HEAD
> (`hasKeyForProvider`, `saveCoPilotSettings`, `setCoPilotProvider`, `freeViToEn` and others)
> come from separate uncommitted work and were left alone. Caption recognition and translation run
> only in `MeetingStreamPipeline`; `MeetingModel` still handles permissions, suggestions, overlay
> windows, the mascot and model lists, which are outside this feature. T070 is open:
> `docs/validation/realtime-en-vi-2026-12-07.md` records the automated checks and the release
> build; the 11 manual scenarios and the measurements have not been run.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: none; T003 baseline must finish before any tuning (T031) or comparison (T032, T045)
- **Foundational (Phase 2)**: depends on Setup; blocks all stories
- **US1 (Phase 3)**: after Foundational
- **US2 (Phase 4)**: after Foundational; uses US1's locking/latency if present but is testable alone
- **US3 (Phase 5)**: after Foundational; stream cards and labels (T051–T053) show real data only once US2 exists, otherwise they show the single `partner` stream
- **US3 lần 2 (Phase 5b)**: after Phase 5; T074 (spike) must pass or fall back before T083 removes the main window; T082 must route every caller before T083
- **US4 (Phase 6)**: after Foundational; independent of US1–US3
- **Polish (Phase 7)**: after the stories you ship

### User Story Dependencies

- **US1 (P1)**: none beyond Foundational
- **US2 (P2)**: none beyond Foundational (shares coordinator file with US1 — sequence T024 before T038 if both are in flight)
- **US3 (P3)**: none beyond Foundational; best after US2 for the two-stream UI
- **US4 (P4)**: none beyond Foundational

### Within Each User Story

- Tests first and failing, then types, then pipeline/coordinator, then UI, then measurement
- Measurement tasks (T032, T045, T058, T059, T065, T090) close each story

### Parallel Opportunities

- Setup: T002, T003
- Foundational: T004–T006 tests together; T007, T008 together
- US1: T017–T020 tests together; T021 alongside T025
- US2: T033–T035 tests together; T036, T037 together
- US3: T046, T047 tests together; T048, T049 together
- US3 lần 2: T071–T073 tests together; T074 spike alongside T075 and T076; T085 and T089 alongside T077–T081
- US4 can run fully in parallel with US1–US3 after Foundational (different files except `MeetingStreamPipeline.swift` in T063 — coordinate with T027/T028)

---

## Parallel Example: User Story 1

```bash
Task: "Latency tests in Tests/LocalTTSTests/CaptionLatencyTrackerTests.swift"
Task: "Locking tests in Tests/LocalTTSTests/MeetingStreamCoordinatorTests.swift"
Task: "Segmentation tests in Tests/SpeechTextReconcilerTests/main.swift"
Task: "Script tests in Tests/test_meeting_stream_metrics.py"
```

## Parallel Example: User Story 2

```bash
Task: "Implement EchoSuppressionPolicy in Sources/TransTools/Meeting/EchoSuppressionPolicy.swift"
Task: "Two AudioCapture instances + mic voice processing in Sources/TransTools/Capture.swift"
```

## Parallel Example: User Story 3 (lần 2)

```bash
Task: "Destination tests in Tests/LocalTTSTests/PanelDestinationTests.swift"
Task: "Glass contrast tests in Tests/LocalTTSTests/DesignSystemTests.swift"
Task: "Panel state tests in Tests/LocalTTSTests/ToolPanelStateTests.swift"
Task: "TranslationHostPanel spike in Sources/TransTools/Shell/TranslationHostPanel.swift"
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Phase 1 Setup (baseline numbers)
2. Phase 2 Foundational (pipeline extraction, no user-visible change)
3. Phase 3 US1
4. **STOP and VALIDATE**: SC-001/002/003/005 against the baseline
5. Ship as a release if the targets are met

### Incremental Delivery

1. Setup + Foundational → same app, new internals
2. + US1 → faster, stable EN→VI (MVP)
3. + US2 → two-stream meetings
4. + US3 → professional UI + shared guideline
5. + US3 lần 2 → menu bar app with tool panels and glass (spike T074 first, remove the main window last)
6. + US4 → glossary

---

## Notes

- [P] tasks = different files, no dependencies on incomplete tasks
- `Sources/TransTools/App.swift` and `MeetingStreamCoordinator.swift` are touched by several stories: never run two of those tasks at the same time (in Phase 5b: T080, T081, T082, T083, T084 all edit `App.swift`)
- Commit after each task or logical group; never commit test audio or personal transcripts
- Each validation doc states what was not verified (Constitution III)

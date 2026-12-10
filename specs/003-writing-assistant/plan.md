# Implementation Plan: Trợ lý viết tiếng Anh kiểu Grammarly

**Branch**: `003-writing-assistant` (spec folder; work continues on `main`, no branch created)
| **Date**: 2026-12-09 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/003-writing-assistant/spec.md`

## Summary

Trans Tools on the Mac gains a writing assistant on a new shortcut, **Option + G**. The user
selects English text in any app and presses it. Mistakes are underlined on the original
text and a popover with an arrow opens right at the selection, like Grammarly's card. Each
card shows the wrong words, the fix and a short Vietnamese explanation. The user accepts or
skips each one and puts the result back with one button. Nothing watches the user's typing
in this round (clarification 2026-12-09).

Checking runs in three layers (see [research.md](research.md) R1, R2):

1. **Spelling on the Mac**: the system spell checker. Instant, always available.
2. **Grammar on the Mac**: the Apple Intelligence on-device model, where available.
   Probes showed it finds real mistakes but also makes wrong ones, so every suggestion goes
   through a strict filter.
3. **Deeper check**: the user's own AI connection for "Dịch & trả lời nhanh". It adds
   word-choice and clarity suggestions, the tone label and four rewrite styles.

Accepted fixes feed a local mistake history: stats in Cài đặt, and the most frequent
mistakes go into the existing daily review. Option + F stays as it is.

Work comes in four slices matching the user stories:

1. **Check and popover (P1)**: selection and position through Accessibility, suggestion
   model and filter, popover and underline windows, paste-back.
2. **Offline (P1)**: spelling and on-device grammar layers, mode chip, AI error handling.
3. **Tone and rewrite (P2)**: tone label, four rewrite targets, word diff.
4. **Learning (P3)**: personal dictionary, excluded apps, mistake history, stats, daily
   review lessons.

## Technical Context

**Language/Version**: Swift 6 toolchain in Swift 5 language mode (matches the package),
SwiftUI and AppKit.

**Primary Dependencies**: Apple frameworks only:
- AppKit (`NSSpellChecker`, `NSPanel`) and ApplicationServices (Accessibility `AXUIElement`,
  `AXObserver`);
- FoundationModels (Apple Intelligence on-device model), behind
  `#if canImport(FoundationModels)` and `@available` checks;
- NaturalLanguage (sentence splitting, Vietnamese detection).

The online layer reuses `AITranslator.executePrompt` / `AIRouter`. No new third-party
dependencies.

**Storage**: Two JSON files in `Application Support/TransTools/Writing/`:
`writing-v1.json` (dictionary, excluded apps) and `mistakes-v1.json` (mistake patterns);
three UserDefaults flags; review lessons in the existing `Learning/adaptive-v1.json`.
See [contracts/storage-files.md](contracts/storage-files.md).

**Testing**: XCTest in `Tests/LocalTTSTests/` (`Writing*Tests.swift`), with an opt-in
accuracy eval over a fixture of 120 sentences. Run with
`swift build --build-tests && swift test --skip-build`. Manual checks in
[quickstart.md](quickstart.md).

**Target Platform**: macOS 14+ on Apple Silicon. On-device grammar needs macOS 26+ with
Apple Intelligence on; elsewhere the offline layer is spelling only.

**Project Type**: Desktop app (menu bar app in the existing Swift package).

**Performance Goals**: On-device results ≤ 1 s and AI results ≤ 5 s for text under 500
characters, 9 of 10 runs (SC-001). No idle cost: nothing runs until the shortcut.

**Constraints**:
- Needs the Accessibility permission (already requested for Option + D/F).
- Never reads secure fields or excluded apps.
- Never stores the checked text.
- Idle CPU must not rise by more than 1 percentage point (SC-006).

**Scale/Scope**:
- about 10 new source files, 1 SharedCore addition, about 8 test files and 1 fixture;
- 1 new Settings group, 1 new shortcut, palette and mascot entries.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-checked after Phase 1 design: still passes.*

| Principle | Status | How this plan meets it |
|-----------|--------|------------------------|
| I. Privacy & Local-First | Pass | Spelling and Apple Intelligence checks run on the Mac and work offline. Text goes online only through the AI connection the user picked, and the popover says when (FR-015). Secure fields and excluded apps are never read. Checked text is never stored. README privacy section gets one paragraph (R11). No new network destinations or keys. |
| II. Native, Resource-Bounded | Pass | macOS 14 baseline; FoundationModels behind availability checks with a spelling-only fallback. No background work: AX observers and overlay windows exist only while the popover is open. Stored data is bounded (2,000 words, 200 patterns × 3 examples, 90-day pruning). The change touches no audio or model-loading path, but SC-006 still calls for a before/after `scripts/measure-macos-cpu.py` run, listed in the quickstart. |
| III. Verified Behavior | Pass | The filter, `SuggestionSet`, placement, JSON parsing, diff, storage and lesson mapping are pure code with unit tests. Accuracy is measured with the eval fixture, and popover behaviour with the quickstart app matrix. Validation reports state the Apple Intelligence case and the connection used. |
| IV. Graceful Degradation & Data Safety | Pass | AI errors never hide on-device results and always show a fix. Paste-back falls back to the clipboard. Unreadable files are kept as `.broken-*` copies. "Xóa lịch sử lỗi" moves the file to the Trash. The `Writing` folder joins backups. |
| V. Shared Core & Parity | Pass | Only TransTools uses the feature, so it lives in the TransTools target. The one reusable piece, anchored popup placement, goes into SharedCore's `PopupPlacementResolver`. Platforms: macOS only; the Windows gap is recorded in `docs/windows-parity-status.md`. No shared formats change. |

Technology constraints: no new dependency and no new entitlement. Accessibility is already
requested. FoundationModels is a system framework and is already used by MacTools.

## Project Structure

### Documentation (this feature)

```text
specs/003-writing-assistant/
├── plan.md              # This file
├── research.md          # Phase 0: decisions R1–R11
├── data-model.md        # Phase 1: entities and persisted files
├── quickstart.md        # Phase 1: validation guide
├── contracts/
│   ├── ai-check-response.md   # check and rewrite reply format
│   ├── storage-files.md       # writing-v1.json, mistakes-v1.json
│   └── ui-entry-points.md     # shortcut, menus, popover layout, messages
├── checklists/requirements.md
└── tasks.md             # Phase 2 (/speckit-tasks, not created here)
```

### Source Code (repository root)

```text
Sources/SharedCore/
└── PopupPlacement.swift              # + anchored(to:size:in:) → frame + arrow edge

Sources/TransTools/Writing/           # new folder
├── WritingModels.swift               # CheckSession, Suggestion, SuggestionSet, kinds
├── WritingSuggestionFilter.swift     # R5 filter, protected spans, Vietnamese detection
├── WritingTextSplitter.swift         # sentence split, 1,500-char chunks (R8)
├── SpellingChecker.swift             # NSSpellChecker layer
├── OnDeviceGrammarChecker.swift      # FoundationModels layer, availability-gated
├── AIWritingChecker.swift            # AIRouter check + rewrite, JSON parsing
├── WordDiff.swift                    # word-level diff for rewrites
├── TextAnchorLocator.swift           # AX selection, bounds, secure-field check, paste-back
├── WritingStore.swift                # dictionary, excluded apps, mistake patterns, review lessons
├── WritingAssistantCoordinator.swift # Option + G flow, layers, cancellation, AX observer
├── WritingPopoverController.swift    # popover NSPanel + underline overlay panel
├── WritingPopoverView.swift          # SwiftUI popover content (cards, rewrite view)
└── WritingSettingsSection.swift      # Cài đặt → Trợ lý viết, stats view

Sources/TransTools/  (edits)
├── Vocabulary.swift                  # GlobalHotkeyKind.writing, Option + G, unregister fix
├── SettingsDashboardView.swift       # shortcut row + Trợ lý viết group
├── CommandPaletteView.swift          # palette action
├── App.swift                         # mascot menu items
├── AdaptiveLearning.swift            # include goal "writing" lessons in plan()
└── Backup/BackupEngine.swift         # add "Writing" to items

Tests/LocalTTSTests/
├── WritingSuggestionFilterTests.swift
├── WritingSuggestionSetTests.swift
├── WritingTextSplitterTests.swift
├── WritingAIResponseTests.swift
├── WordDiffTests.swift
├── WritingStoreTests.swift
├── WritingPopupPlacementTests.swift
├── WritingEvalTests.swift            # opt-in accuracy eval (env var)
└── Fixtures/writing-samples.json

docs/windows-parity-status.md          # + Trợ lý viết: not started
README.md                              # privacy paragraph
```

**Structure Decision**: A new `Sources/TransTools/Writing/` folder keeps the feature in one
place inside the existing TransTools target. Pure logic (models, filter, splitter, diff,
parsing, store) is separate from AppKit and AX code, so it can be unit-tested. Only the
placement math goes to SharedCore, because MacTools and other panels can reuse it. Tests
join the existing `LocalTTSTests` target, as other TransTools tests do.

## Risks

- **On-device grammar quality** (R1): it may miss SC-002's 60 % offline target, and Macs
  without Apple Intelligence get spelling only. The eval reports both cases. If the target
  is missed, offer a local grammar model in a later round rather than lowering the filter.
- **Accessibility coverage** (R3, SC-008): some apps (canvas-based web editors, some
  Electron apps) give no text bounds. The mouse-position fallback with preview underlines
  covers them; SC-008 needs 8 of 10 common apps to give bounds.
- **Click-through overlay** (R4): toggling `ignoresMouseEvents` must never block clicks in
  the user's app. If it proves fragile, underlines become display-only and clicks go
  through the popover cards only.

## Complexity Tracking

No constitution violations; nothing to justify.

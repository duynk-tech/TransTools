---

description: "Task list for the Grammarly-style writing assistant (TransTools macOS)"
---

# Tasks: Trợ lý viết tiếng Anh kiểu Grammarly

**Input**: Design documents in `specs/003-writing-assistant/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md),
[data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: The spec does not ask for TDD, but constitution III requires tests for non-UI
logic. Pure logic (models, filter, splitter, parsing, diff, placement, store) gets XCTest
tests in `Tests/LocalTTSTests/`. AppKit, Accessibility and popover behaviour is checked
with [quickstart.md](quickstart.md).

**Organization**: Tasks are grouped by user story so that each story can be built, tested
and shipped on its own.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency on unfinished tasks).
- **[Story]**: The user story the task belongs to (US1–US4).
- All paths are relative to the repository root.

## Shared rules for every task

- Build and test check:

  ```bash
  swift build --build-tests && swift test --skip-build
  ```

  Only the two known failures may remain: `VideoSubtitleTests.testSRTFollowsTrimCutsAndSpeed`
  and `SystemIdleImpactTests.testTabsToRetainShrinksToActiveInEcoMode`.
- UI strings are Vietnamese and must match
  [contracts/ui-entry-points.md](contracts/ui-entry-points.md) exactly.
- Do not commit, create branches, or revert unrelated uncommitted changes in the working
  tree; other sessions edit this repository too.
- Option + F (`triggerGrammarFixAndPolish`) must keep working unchanged (spec FR-025).
- Checked text is never written to disk or logs (spec FR-024).

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Folder, fixture and package wiring used by every story.

- [X] T001 Create the folder `Sources/TransTools/Writing/` with an empty `WritingModels.swift` so the target picks it up, and add `Fixtures/writing-samples.json` to the `exclude` list of the `LocalTTSTests` target in `Package.swift`
- [X] T002 [P] Create `Tests/LocalTTSTests/Fixtures/writing-samples.json` with 50 sentences containing typical Vietnamese-writer mistakes (each with its expected `original` → `replacement` pairs and kinds), 50 correct sentences and 20 sentences with URLs, emails, numbers, code, @mentions and names, as described in [quickstart.md](quickstart.md) step 2

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Pure models and helpers that every story uses.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [X] T003 Implement `Suggestion`, `SuggestionKind`, `SuggestionSource`, `SuggestionStatus` and `SuggestionSet` in `Sources/TransTools/Writing/WritingModels.swift`: fields per `data-model.md` `Suggestion.id`, `Suggestion.range`, `Suggestion.original`, `Suggestion.replacement`, `Suggestion.kind`, `Suggestion.ruleId`, `Suggestion.explanation`, `Suggestion.source`, `Suggestion.status`; `SuggestionSet` per `data-model.md` `SuggestionSet` (sorted, non-overlapping, `accept`, `ignore`, `acceptAll`, `result` applied from the last range to the first, `pendingCount`)
- [X] T004 [P] Implement `WritingSuggestionFilter` in `Sources/TransTools/Writing/WritingSuggestionFilter.swift` per [research.md](research.md) R5: locate `original` from the previous issue's end, drop unknown kinds and `replacement == original`, protected spans (URL, email, @mention, `#tag`, numbers, backtick code, identifiers), Vietnamese spans (`NLLanguageRecognizer` or diacritics), oversized edits for non-clarity kinds, overlaps, and words passed in as the personal dictionary; enforce `data-model.md` `Suggestion.explanation` (≤ 2 sentences, ≤ 240 characters, else truncated at the sentence end)
- [X] T005 [P] Implement `WritingTextSplitter` in `Sources/TransTools/Writing/WritingTextSplitter.swift` per research R8: `NLTokenizer(.sentence)` split, skip sentences recognised as Vietnamese, chunks of ≤ 1,500 characters that keep each chunk's UTF-16 offset into the full text
- [X] T006 [P] Add `PopupPlacementResolver.anchored(to:size:in:)` in `Sources/SharedCore/PopupPlacement.swift` returning the frame plus arrow edge and arrow offset: try below, above, right, left; stay inside the visible frame; never cover the anchor rect (spec FR-008)
- [X] T007 [P] Add `Tests/LocalTTSTests/WritingSuggestionSetTests.swift`: accepting one suggestion keeps every other range valid, `acceptAll` equals applying in order, ignoring changes nothing, `pendingCount`
- [X] T008 [P] Add `Tests/LocalTTSTests/WritingSuggestionFilterTests.swift`: each drop rule from T004 with a failing and a passing case, plus the probe outputs from research R1 ("agree → in agree" kept only if it matches; kind "none" dropped)
- [X] T009 [P] Add `Tests/LocalTTSTests/WritingTextSplitterTests.swift`: offsets map back to the full text, mixed EN/VI paragraphs skip the VI sentences, a 6,000-character text yields chunks ≤ 1,500
- [X] T010 [P] Add `Tests/LocalTTSTests/WritingPopupPlacementTests.swift`: anchor near each screen edge and corner, on a display with a negative origin, and a popover taller than the space below (flips above)

**Checkpoint**: Pure building blocks compile and their tests pass.

---

## Phase 3: User Story 1 - Kiểm tra đoạn văn và nhận từng gợi ý (Priority: P1) 🎯 MVP

**Goal**: Option + G on selected English text shows a popover with an arrow at the
selection, underlines on the original, one card per mistake with a Vietnamese explanation,
and puts the accepted fixes back into the app. Suggestions in this story come from the
user's AI connection; Story 2 adds the on-device layers.

**Independent Test**: [quickstart.md](quickstart.md) step 3 in Notes and Mail with an AI
connection ready: the 5 known mistakes are listed, 3 accepted and 2 ignored, and only those
3 places change in the app.

### Tests for User Story 1

- [X] T011 [P] [US1] Add `Tests/LocalTTSTests/WritingAIResponseTests.swift`: parse the check reply of [contracts/ai-check-response.md](contracts/ai-check-response.md) with and without a code fence, missing `rule` → `<kind>-other`, unknown kind dropped, malformed JSON → empty result plus notice, offsets resolved by search

### Implementation for User Story 1

- [X] T012 [US1] Implement the check request and reply parsing in `Sources/TransTools/Writing/AIWritingChecker.swift` per [contracts/ai-check-response.md](contracts/ai-check-response.md) and research R2: `AITranslator.executePrompt(task: .quick)`, JSON-escaped input, temperature ≤ 0.2, 20 s timeout, output mapped to `Suggestion` with `data-model.md` `Suggestion.source` = `ai`, then passed through `WritingSuggestionFilter`; return the tone label separately for Story 3
- [X] T013 [P] [US1] Implement `TextAnchorLocator` in `Sources/TransTools/Writing/TextAnchorLocator.swift` per research R3: read `AXFocusedUIElement`, `AXSelectedText`, `AXSelectedTextRange` and `AXBoundsForRange` (selection and per-issue ranges, one rect per line), convert to AppKit global coordinates, fill `data-model.md` `TextAnchor.selectionBounds`, `TextAnchor.issueBounds`, `TextAnchor.fallbackPoint`, `TextAnchor.screen`, `TextAnchor.element`, `TextAnchor.selectedRange`; detect `AXSecureTextField`; fall back to the existing ⌘C capture with the mouse point when AX gives no text
- [X] T014 [US1] Add paste-back to `Sources/TransTools/Writing/TextAnchorLocator.swift` per research R6: verify the element still has the same selected text, try `kAXSelectedTextAttribute`, else call the existing `GlobalHotkeyManager.pasteReplacementText` path, else copy to the clipboard; return which path ran so the popover can show the matching message
- [X] T015 [US1] Make `pasteReplacementText` in `Sources/TransTools/Vocabulary.swift` callable for the writing assistant without the mascot bubble's `bubbleCanReplace` flag (add a parameter or a small internal variant), keeping Option + D/E/F behaviour identical
- [X] T016 [US1] Implement `CheckSession` and `WritingAssistantCoordinator` in `Sources/TransTools/Writing/WritingAssistantCoordinator.swift`: `data-model.md` `CheckSession.id` (a new press cancels the running session's `Task`), `CheckSession.text` kept in memory only, `CheckSession.sourceApp`, `data-model.md` `CheckSession.anchor` (from `TextAnchorLocator`) and `CheckSession.suggestions` (a `SuggestionSet`), the state flow `capturing → checkingAI → ready → applied | dismissed`, chunked checking with `CheckSession.progress` and a stop action, "no selection" and Accessibility messages from [contracts/ui-entry-points.md](contracts/ui-entry-points.md)
- [X] T017 [P] [US1] Build the popover content in `Sources/TransTools/Writing/WritingPopoverView.swift` per [contracts/ui-entry-points.md](contracts/ui-entry-points.md) "Popover layout": header with count, notice line, fallback preview with underlines, cards (kind colour, ~~original~~ → **replacement**, explanation, source label, Nhận / Bỏ qua), footer with "Nhận tất cả" and "Thay vào văn bản", "Không thấy lỗi" state; width 360 pt, max height 420 pt with scrolling cards; keyboard map from the contract (↑/↓, Return, Delete, ⌘Return, ⌘A, Esc)
- [X] T018 [US1] Implement `WritingPopoverController` in `Sources/TransTools/Writing/WritingPopoverController.swift` per research R4: non-activating borderless `NSPanel` at `.popUpMenu` level that can become key and joins all Spaces and full-screen apps, placed with `PopupPlacementResolver.anchored` and drawing the arrow on the returned edge; a transparent overlay panel drawing underlines in the colours of the contract with click areas that focus the matching card; hover on a card highlights its word; the "no mistakes" state closes after 2 s
- [X] T019 [US1] Add dismissal in `Sources/TransTools/Writing/WritingPopoverController.swift`: an `AXObserver` on the source element and window (`kAXValueChanged`, `kAXSelectedTextChanged`, moved and resized), app deactivation, Esc and clicks outside close the popover and overlay; the observer and both panels are released on close (spec FR-011, SC-006)
- [X] T020 [US1] Register Option + G in `Sources/TransTools/Vocabulary.swift`: add `GlobalHotkeyKind.writing` (`data-model.md` Settings `HotkeyEnabled_Writing`, default on), hotkey id 7 calling `WritingAssistantCoordinator`, and make `unregisterHotkeys()` release every registered hotkey (E, S, M and G too) per research R7
- [X] T021 [P] [US1] Add the entry points: the Option + G row in the "Phím tắt toàn cục" group of `Sources/TransTools/SettingsDashboardView.swift`, the palette action in `Sources/TransTools/CommandPaletteView.swift`, and "Kiểm tra bài viết · Option + G" next to each "Sửa ngữ pháp · Option + F" menu item in `Sources/TransTools/App.swift`, all with the exact labels of [contracts/ui-entry-points.md](contracts/ui-entry-points.md)
- [ ] T022 [US1] Build, install and run [quickstart.md](quickstart.md) step 3 in at least Notes, Mail, TextEdit, Safari and Slack; record per app whether underlines were drawn on the original or in the preview
  - 2026-12-09 run (Apple Intelligence on-device connection): TextEdit, Safari and Microsoft Edge (Chromium, same engine as Slack) all drew underlines on the original (overlay shown), accepted cards with Return, replaced the text in place with ⌘Return; Esc, app switch, text edit and outside click each closed the popover and overlay. Not yet run: Notes, Mail, Slack (would write into the user's accounts), and no screenshot check of underline positions (no screen-recording permission in the test shell).

**Checkpoint**: With an AI connection, the Grammarly-style popover works end to end in
common apps.

---

## Phase 4: User Story 2 - Kiểm tra ngay cả khi không có mạng (Priority: P1)

**Goal**: Spelling and, where Apple Intelligence is available, grammar are checked on the
Mac with no network or AI connection; AI errors never hide those results.

**Independent Test**: [quickstart.md](quickstart.md) step 4: Wi-Fi off, spelling mistakes
appear within 1 s with the chip "Trên máy".

### Tests for User Story 2

- [X] T023 [P] [US2] Add `Tests/LocalTTSTests/WritingEvalTests.swift`: reads `Fixtures/writing-samples.json`, runs the on-device or AI checker selected by `TRANS_TOOLS_WRITING_EVAL` (skipped when unset), prints found/expected per sentence and asserts the SC-002, SC-003 and SC-004 targets for the chosen mode

### Implementation for User Story 2

- [X] T024 [P] [US2] Implement `SpellingChecker` in `Sources/TransTools/Writing/SpellingChecker.swift` per research R1: `NSSpellChecker.check(_:range:types:…)` with `.spelling`, language `en`, first guess as replacement, fixed Vietnamese explanation, `data-model.md` `Suggestion.ruleId` = `spelling` and `Suggestion.source` = `spellChecker`; skip words in the personal dictionary
- [X] T025 [P] [US2] Implement `OnDeviceGrammarChecker` in `Sources/TransTools/Writing/OnDeviceGrammarChecker.swift` per research R1: `#if canImport(FoundationModels)` plus `@available`, `SystemLanguageModel.default.availability` gate, a `@Generable` issue list matching [contracts/ai-check-response.md](contracts/ai-check-response.md) (no tone), temperature 0, `prewarm()` when the shortcut is pressed, output through `WritingSuggestionFilter` with `data-model.md` `Suggestion.source` = `onDeviceModel`; returns nothing when unavailable
  - Implemented as `OnDeviceWritingChecker` in `AIWritingChecker.swift` (shared with the on-device rewrite) rather than a separate file; temperature 0, `prewarm()` on Option + G. Added `keepClearErrors`: word choice / clarity only as small edits, no contraction expansions or whole-sentence rewrites (false alarms were 50% without it), plus six general example mistakes in the instructions.
- [X] T026 [US2] Wire the layers in `Sources/TransTools/Writing/WritingAssistantCoordinator.swift`: spelling first (shown at once), then on-device grammar, then the AI check only when `data-model.md` Settings `Writing_UseAI` is on and `AIRouter` reports a ready connection; merge results into one `SuggestionSet` (later layers never replace an earlier overlapping suggestion); set `data-model.md` `CheckSession.mode` and `CheckSession.notice` (lock reason or AI error with "Mở Kết nối AI"), state `capturing → checkingOnDevice → checkingAI? → ready`
  - `SuggestionSet.merge` exception: a model grammar fix replaces still-pending spell-checker suggestions it fully covers ("dont respond → doesn't respond" over "dont → don't"). `Writing_UseAI` is read (default on) but has no Settings toggle yet.
- [X] T027 [US2] Show the mode chip ("Trên máy" or "Trực tuyến · <connection>") and the "Kiểm tra sâu hơn" button in `Sources/TransTools/Writing/WritingPopoverView.swift`; the button re-runs only the AI layer on the same session text (spec FR-015, FR-016)
- [ ] T028 [US2] Run [quickstart.md](quickstart.md) steps 2 (on-device mode) and 4, and record whether Apple Intelligence was available and the measured accuracy
  - 2026-12-09, Apple Intelligence available. `TRANS_TOOLS_WRITING_EVAL=onDevice`: recall 68% (34/50 overlap; about 29/50 with a correct fix), false alarms 8% (4/50), protected spans touched 0. `spelling` only: recall 20%, false alarms 0%. Live in TextEdit: spelling cards shown within ~1 s with "Trên máy · Apple Intelligence" while the model ran. Not run: Wi-Fi off and an invalid AI key (quickstart 4.1–4.3), which would change the user's network and AI settings; AI-mode eval not run (routing is Apple on-device).

**Checkpoint**: Stories 1 and 2 together form the full P1 release.

---

## Phase 5: User Story 3 - Chỉnh giọng văn và viết lại (Priority: P2)

**Goal**: Tone label and four rewrite styles with a word diff, keeping protected spans.

**Independent Test**: [quickstart.md](quickstart.md) step 5.

### Tests for User Story 3

- [X] T029 [P] [US3] Add `Tests/LocalTTSTests/WordDiffTests.swift`: identical texts, insertion, deletion, replacement in the middle, punctuation attached to words
- [X] T030 [P] [US3] Extend `Tests/LocalTTSTests/WritingAIResponseTests.swift` with rewrite replies: valid reply, missing URL or number → rejected with notice (`data-model.md` `RewriteResult.text`)

### Implementation for User Story 3

- [X] T031 [P] [US3] Implement `WordDiff` in `Sources/TransTools/Writing/WordDiff.swift`: word tokens with `CollectionDifference`, producing `data-model.md` `RewriteResult.diff` tokens `same`, `removed`, `inserted`
- [X] T032 [US3] Add the rewrite request to `Sources/TransTools/Writing/AIWritingChecker.swift` per [contracts/ai-check-response.md](contracts/ai-check-response.md): targets `data-model.md` `RewriteResult.target` (`formal`, `friendly`, `concise`, `clearer`), protected-span check from `WritingSuggestionFilter` on the reply
- [X] T033 [US3] Add the tone label (`data-model.md` `CheckSession.tone`) to the header and the "Viết lại…" menu plus rewrite view ("Dùng bản này", "Quay lại", diff highlighting) to `Sources/TransTools/Writing/WritingPopoverView.swift`; without a ready AI connection the menu shows the lock reason and "Mở Kết nối AI" (spec FR-017, FR-018); "Dùng bản này" uses the T014 paste-back
- [X] T034 [US3] Run [quickstart.md](quickstart.md) step 5
  - 2026-12-09 run in TextEdit (Apple Intelligence on-device): "send me the report now. link: https://example.com/r/42 thx" → Trang trọng gave "Please send me the report now. Link: https://example.com/r/42. Thank you." with the diff shown; URL and 42 kept; Return ("Dùng bản này") replaced the text. The no-AI lock card was checked in a rendered preview only (not by turning off the user's AI connection).

**Checkpoint**: Tone and rewrite work on top of Stories 1 and 2.

---

## Phase 6: User Story 4 - Học từ lỗi của chính mình (Priority: P3)

**Goal**: Personal dictionary, excluded apps, mistake history with stats, and daily review
lessons.

**Independent Test**: [quickstart.md](quickstart.md) step 6.

### Tests for User Story 4

- [ ] T035 [P] [US4] Add `Tests/LocalTTSTests/WritingStoreTests.swift` using a temporary folder: round-trip both files, unreadable file kept as `.broken-<timestamp>.json`, `version` ≠ 1 not overwritten, dictionary bound and case-insensitive uniqueness, pattern bound and 90-day pruning, 3-example limit, recording off writes nothing, clearing moves `mistakes-v1.json` to the Trash and leaves `writing-v1.json`, pattern with `count ≥ 2` maps to one lesson with goal `writing`

### Implementation for User Story 4

- [ ] T036 [US4] Implement `WritingStore` in `Sources/TransTools/Writing/WritingStore.swift` per [contracts/storage-files.md](contracts/storage-files.md) with an injectable folder: `data-model.md` `PersonalDictionary.words` (trimmed, case-insensitive unique, ≤ 2,000), `ExcludedApp.bundleId` (unique) and `ExcludedApp.name` with the default list, `MistakePattern.ruleId`, `MistakePattern.kind`, `MistakePattern.title` (Vietnamese), `MistakePattern.explanation`, `MistakePattern.count`, `MistakePattern.examples` (≤ 3, ≤ 200 characters, newest first), `MistakePattern.lastSeen` (pruned after 90 days), ≤ 200 patterns; atomic writes; `.broken-*` handling; `clearHistory()` with `FileManager.trashItem`
- [ ] T037 [US4] Record accepted suggestions in `Sources/TransTools/Writing/WritingAssistantCoordinator.swift` when `data-model.md` Settings `Writing_RecordMistakes` is on: one `MistakePattern` update per accepted suggestion with the corrected sentence as the example; pass the dictionary to the filter and the spelling checker; block excluded apps before any text is read with the "đã tắt" message
- [ ] T038 [US4] Add "Bỏ qua mãi" to the card ⋯ menu in `Sources/TransTools/Writing/WritingPopoverView.swift`; it adds the word to the dictionary and removes every card with that word
- [ ] T039 [US4] Turn patterns with `count ≥ 2` into `AdaptiveLesson`s (language `en`, goal `writing`, context "Lỗi viết của bạn") from `WritingStore`, and change `AdaptiveLearningStore.plan` in `Sources/TransTools/AdaptiveLearning.swift` to include goal `writing` lessons whatever goal is selected, at most 2 per day (research R9)
- [ ] T040 [US4] Build the "Trợ lý viết" Settings group and stats view in `Sources/TransTools/Writing/WritingSettingsSection.swift` and add it to `Sources/TransTools/SettingsDashboardView.swift`: toggles for `Writing_RecordMistakes` and `Writing_UseAI`, dictionary list with remove, excluded apps with add (app picker) and remove, stats of patterns seen in the last 30 days with one example each, "Xóa lịch sử lỗi…" with a confirmation that says the file goes to the Trash
- [ ] T041 [P] [US4] Add `"Writing"` to `BackupEngine.items` in `Sources/TransTools/Backup/BackupEngine.swift` and extend `Tests/LocalTTSTests/BackupTests.swift` to check the folder is included
- [ ] T042 [US4] Run [quickstart.md](quickstart.md) step 6

**Checkpoint**: All four stories work.

---

## Phase 7: Polish & Cross-Cutting Concerns

- [ ] T043 [P] Add the privacy paragraph from research R11 to the "Quyền riêng tư" section of `README.md`
- [ ] T044 [P] Add a "Trợ lý viết (Option + G)" row marked not started to `docs/windows-parity-status.md`
- [ ] T045 Run [quickstart.md](quickstart.md) step 7 (password field, excluded app, no stored text, Option + F unchanged)
- [ ] T046 Run [quickstart.md](quickstart.md) step 8: timing for SC-001 (cold Apple Intelligence run reported apart) and `scripts/measure-macos-cpu.py` before and after for SC-006
- [ ] T047 Run [quickstart.md](quickstart.md) step 3 across all 10 apps for SC-008 and write the validation report in `docs/validation/writing-assistant-2026-12.md`, stating what was and was not verified

---

## Dependencies & Execution Order

### Phase dependencies

- **Setup (Phase 1)**: none.
- **Foundational (Phase 2)**: after Setup; blocks every story.
- **US1 (Phase 3)**: after Foundational. MVP.
- **US2 (Phase 4)**: after Foundational. Its checkers (T024, T025) can be built alongside
  US1. T026–T027 edit files created in US1 (T016, T017), so they come after those.
- **US3 (Phase 5)**: after US1 (needs the popover and `AIWritingChecker`).
- **US4 (Phase 6)**: `WritingStore` (T035, T036) can start after Foundational; T037–T040
  need US1's coordinator and popover.
- **Polish (Phase 7)**: after the stories it validates.

### Within each story

- Tests marked [P] first, then models and services, then UI, then the quickstart run.
- `WritingAssistantCoordinator.swift`, `WritingPopoverView.swift` and
  `AIWritingChecker.swift` are edited by several stories; tasks on the same file run in ID
  order.

### Parallel opportunities

- Phase 2: T004, T005, T006 together, then T007–T010 together.
- US1: T011 and T013 and T017 together after T012 is started; T021 any time after T020.
- US2: T023, T024, T025 together.
- US3: T029, T030, T031 together.
- US4: T035 and T041 together; T036 alongside US1.
- Polish: T043, T044 together.

## Parallel Example: User Story 1

```text
Task: "T011 [US1] AI reply parsing tests in Tests/LocalTTSTests/WritingAIResponseTests.swift"
Task: "T013 [US1] TextAnchorLocator in Sources/TransTools/Writing/TextAnchorLocator.swift"
Task: "T017 [US1] Popover content in Sources/TransTools/Writing/WritingPopoverView.swift"
```

## Implementation Strategy

### MVP first (User Story 1)

1. Phase 1 and Phase 2.
2. Phase 3 (US1): Option + G, popover at the text, cards, paste-back, with the AI connection.
3. Stop and validate with [quickstart.md](quickstart.md) step 3.

### Incremental delivery

1. MVP (US1).
2. Add US2 (offline layers): this completes the P1 release.
3. Add US3 (tone and rewrite).
4. Add US4 (dictionary, exclusions, history, review).
5. Polish and the full validation report.

### Risks to watch

- If [quickstart.md](quickstart.md) step 2 shows on-device grammar below 60 %, report it
  and keep the filter strict; do not loosen it to raise recall (research R1).
- If the click-through overlay ever blocks clicks in the user's app (T018), make underlines
  display-only and keep focusing through the cards (plan Risks).

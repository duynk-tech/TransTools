# Research: Grammarly-style writing assistant (macOS)

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-12-09

Each entry records a decision, why it was chosen, and what else was considered. All
technical unknowns from the plan's Technical Context are resolved here. Measurements were
taken on this Mac (Apple Silicon, macOS 27) on 2026-12-09 with throwaway `swiftc` probes.

## R1. Offline checking engine (FR-013, FR-016, SC-001, SC-002)

- **Decision**: Two on-device layers, run in this order:
  1. **Spelling** from `NSSpellChecker` (`check(_:range:types:…)` with `.spelling`, then
     `guesses(forWordRange:…)` for the replacement). Always available on macOS 14+.
  2. **Grammar and word choice** from the Apple Intelligence on-device model
     (FoundationModels `LanguageModelSession` with a `@Generable` issue list), only when
     `SystemLanguageModel.default.availability == .available`. Its output always passes
     through the suggestion filter (R5).
- **Rationale**: Probes showed:
  - `NSSpellChecker` grammar checking (`.grammar` type and `checkGrammar(of:…)`, with
    `en` and `en_US`) returned no result for "She don't knows…", "I has went…", "He go
    to school…" and "I am agree…". Only spelling ("tomorow → tomorrow") was found. It takes
    1–10 ms per sentence (143 ms the first time).
  - The on-device model found "don't knows → doesn't know" and "I has → I have". The first
    call took 7.5 s, then about 1 s per sentence. Quality is uneven: it missed "yesterday"
    and "since two days", proposed "agree → in agree", gave a wrong explanation (ngôi thứ
    nhất instead of thứ ba) and returned an issue of kind "none" for a correct sentence.
  So spelling is shown at once, on-device grammar arrives next and is filtered hard, and
  the configured AI connection (R2) is the "deeper" check.
- **Consequences**:
  - SC-002's offline target (60 %) is at risk on Macs without Apple Intelligence: there
    the offline layer is spelling only. The quickstart measures both cases and the
    validation report must state which one it ran.
  - The popover labels on-device grammar suggestions "Trên máy" and shows the model's
    explanation only after the filter has checked that the wording matches the change.
  - The session is pre-warmed (`prewarm()`) when the shortcut is pressed so the cold start
    overlaps text capture; SC-001 is measured warm and the cold start is reported apart.
- **Alternatives considered**: Bundling LanguageTool (Java, ~200 MB, a server process)
  breaks principle II. A local ONNX grammar model (e.g. a T5 corrector) adds a large
  download and returns a whole rewritten sentence, not issues with explanations. Both
  are left for a later round if the on-device layer proves too weak.

## R2. Deeper check through the user's AI connection (FR-014, FR-015, FR-017, FR-018)

- **Decision**: Use `AITranslator.executePrompt(task: .quick, …)` so the request follows the
  user's routing in Cài đặt → Kết nối AI. The prompt sends the text as a JSON string and
  asks for the JSON in [contracts/ai-check-response.md](contracts/ai-check-response.md):
  issues (original, replacement, kind, explanation in Vietnamese), a tone label, and
  nothing else. Rewrites are a second request, made only when the user picks a tone.
- **Rationale**: Option + F already uses this path, so keys, quotas and provider choice
  are handled once. Splitting check and rewrite keeps the first answer small and fast
  (SC-001: AI suggestions within 5 s).
- **Online or not**: The popover shows "Trực tuyến · <connection name>" when the resolved
  connection is not local (`AIConnection.isLocal == false`) and "Trên máy" otherwise
  (FR-015). If no connection is ready (`AIAvailability.locked`), the deeper check is not
  run and the popover shows the lock reason with a button to the AI settings (FR-016).
- **Alternatives considered**: A dedicated provider setting for writing was rejected:
  the spec says no new providers, and the per-task routing already exists.

## R3. Getting the selection, its position and its offsets (FR-001, FR-009, FR-010)

- **Decision**: New `TextAnchorLocator` reads from the frontmost app with Accessibility:
  `AXFocusedUIElement` → `AXSelectedText`, `AXSelectedTextRange`, and
  `AXBoundsForRange` for the whole selection and for each issue range
  (`selection.location + issue offset`, UTF-16). If the element does not answer, the text
  comes from the existing ⌘C capture and the anchor is the mouse position (spec FR-009
  fallback). Coordinates are converted from AX (top-left origin) to AppKit global.
- **Rationale**: Text read through `AXSelectedText` keeps the exact characters, so issue
  offsets line up with the app's own ranges. The ⌘C path trims whitespace, which would
  shift offsets; it is used only when AX gives no text, and then underlines are drawn in
  the popover preview rather than on the original.
- **Secure fields**: if the focused element's subrole is `AXSecureTextField`, nothing is
  read and the popover says the field is protected (FR-023).
- **Alternatives considered**: Screen OCR to find the text was rejected (slow, and needs
  screen-recording permission for a text task).

## R4. Popover and underline windows (FR-007–FR-012)

- **Decision**:
  - The popover is a borderless `NSPanel` with `.nonactivatingPanel`, level
    `.popUpMenu`, `canBecomeKey == true`, joining all Spaces and full-screen apps. The
    source app stays active, so its selection survives, while the popover takes keys for
    FR-012.
  - Underlines live in one transparent, click-through overlay panel the size of the
    selection's screen. Each underline is also a small hit area that sends "focus this
    card" to the popover; the overlay sets `ignoresMouseEvents` back on outside those
    areas by toggling on mouse-moved events.
  - Placement uses a new pure function `PopupPlacementResolver.anchored(to:size:in:)`
    in SharedCore. It tries below the selection, then above, then right, then left, keeps
    the panel inside the visible frame of the screen holding the anchor, and returns the
    arrow edge and offset (FR-008).
  - An `AXObserver` on the source element and app watches `kAXValueChanged`,
    `kAXSelectedTextChanged`, `kAXMoved`/`kAXResized` and window moves. Any of these, app
    deactivation, Esc or a click outside closes the popover and the overlay (FR-011). The
    observer exists only while the popover is open.
- **Rationale**: This matches how Grammarly's card behaves without watching the user's
  typing, which the clarification put off. Using non-activating panels is the pattern
  `TranslationHostPanel` already uses.
- **Alternatives considered**: `NSPopover` needs a view to anchor to inside our own app,
  so it cannot point at another app's text. Following the text as it scrolls (instead of
  closing) was left out; FR-011 allows closing.

## R5. Suggestion filter (FR-005, FR-006, SC-003, SC-004)

- **Decision**: A pure `WritingSuggestionFilter` drops a suggestion when any of these is
  true:
  - its `original` is not found in the checked text at or after the reported offset;
  - `replacement == original`, or the kind is unknown ("none");
  - it touches a protected span: URL, email, @mention, `#tag`, number, code in backticks
    or anything that looks like an identifier (camelCase, snake_case, `a.b()`);
  - it touches a span that `NLLanguageRecognizer` labels Vietnamese, or contains
    Vietnamese diacritics;
  - its edit is larger than the sentence around it (length change over 60 %) for kinds
    other than clarity;
  - it overlaps an earlier kept suggestion, or the word is in the personal dictionary.
  On-device suggestions are also dropped when their explanation contradicts the edit in an
  obvious way (for example says "ngôi thứ nhất" when the subject is he/she/it); this list
  of checks grows from the quickstart's sample set.
- **Rationale**: Both probes produced wrong suggestions; the spec requires that a wrong
  change is never shown. The filter is pure code, so it is fully unit-tested (principle III).

## R6. Applying suggestions and pasting back (FR-003, FR-004, edge cases)

- **Decision**: A pure `SuggestionSet` keeps the original text and the list; accepting
  one applies all accepted edits from the end of the text backwards, so the other
  suggestions keep their original offsets (FR-003). "Thay vào văn bản" then:
  1. checks with AX that the element still has the same selected text; if it changed, the
     result goes to the clipboard with a notice;
  2. tries `AXUIElementSetAttributeValue(kAXSelectedTextAttribute)`;
  3. otherwise falls back to the existing `pasteReplacementText` ⌘V path, which restores
     the user's clipboard;
  4. if neither works (read-only field), copies the text to the clipboard and says so.
- **Rationale**: Setting the selected text through AX keeps the user's clipboard
  untouched and works in native text views; the ⌘V path covers Electron and web apps,
  as it does for Option + F today.

## R7. Shortcut and entry points (FR-001, FR-025)

- **Decision**: New global shortcut **Option + G** ("Kiểm tra bài viết"), a new
  `GlobalHotkeyKind.writing` that can be turned off in Cài đặt like the others, plus a
  command palette action and a mascot menu item. Option + F keeps its current behaviour.
- **Rationale**: Option + D, T, F, E, S and M are taken. G is next to F and easy to recall
  ("Grammar").
- **Note**: `unregisterHotkeys()` today releases only the D/T/F hotkeys; the new one is
  released there too, and the existing gap for E/S/M is fixed in the same change because
  toggling the new hotkey reuses that path.

## R8. Long and mixed-language text (edge cases)

- **Decision**: Split the text into sentences with `NLTokenizer(.sentence)`, skip
  sentences recognised as Vietnamese, and send chunks of up to 1,500 characters. Chunks
  run one at a time with a progress label and a Dừng button; results are shown as each
  chunk returns. A new check cancels the previous one (`Task` cancellation).
- **Rationale**: Keeps every request well under model limits and lets the first results
  appear quickly for long emails.

## R9. Storage, history and review (FR-019–FR-022)

- **Decision**:
  - Two files in `Application Support/TransTools/Writing/`: `writing-v1.json` holds the
    personal dictionary and excluded apps, `mistakes-v1.json` the mistake patterns (format in
    [contracts/storage-files.md](contracts/storage-files.md)). "Ghi lại lỗi để ôn tập" is
    a UserDefaults flag, default on.
  - Each accepted suggestion updates a `MistakePattern` keyed by a normalised rule id
    (e.g. `subject-verb-agreement`) with the latest example sentence (corrected). At most
    200 patterns and 3 examples each; patterns older than 90 days are pruned on load.
  - "Xóa lịch sử lỗi" moves `mistakes-v1.json` to the Trash with `FileManager.trashItem`
    and starts an empty one; the dictionary file is untouched (FR-022, principle IV).
  - The `Writing` folder is added to `BackupEngine.items` so backups include it.
  - Daily review: patterns seen 2+ times become `AdaptiveLesson`s (language `en`, goal
    `writing`, original = corrected example, meaning = the Vietnamese explanation,
    context "Lỗi viết của bạn"). `AdaptiveLearningStore.plan` includes goal `writing`
    lessons whatever goal is selected, capped at 2 per day.
- **Rationale**: Reuses the existing review loop instead of a second one. Checked text
  itself is never stored (FR-024); only the short corrected example of an accepted fix.

## R10. Tone and rewrite diff (FR-017, FR-018)

- **Decision**: Tone label comes with the AI check (R2). Rewrites use a second prompt per
  target (Trang trọng, Thân thiện, Ngắn gọn, Rõ ràng hơn) and pass through the protected
  span check of R5 (a rewrite that drops a protected span is rejected and the user is told).
  The diff is word-level `CollectionDifference` over tokens, pure and tested.

## R11. Platforms and documentation

- **Decision**: macOS only. A "Trợ lý viết" row is added to
  `docs/windows-parity-status.md` as not started. The README privacy section gains one
  paragraph: checked text goes only to the AI connection the user chose for "Dịch & trả
  lời nhanh"; spelling and Apple Intelligence checks stay on the Mac; checked text is not
  stored.

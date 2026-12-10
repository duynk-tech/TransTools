# Data Model: Grammarly-style writing assistant

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md) | **Date**: 2026-12-09

Offsets are UTF-16 code units into the checked text (`NSString` / AX ranges). In-memory
types live only while a popover is open; persisted types are stored in two files in
`Application Support/TransTools/Writing/` ([contracts/storage-files.md](contracts/storage-files.md)):
`writing-v1.json` (dictionary and excluded apps) and `mistakes-v1.json` (mistake
patterns), so clearing the history never touches the dictionary.

## In memory

### CheckSession

One run of the checker on one piece of text.

| Field | Type | Rules |
|-------|------|-------|
| `id` | UUID | New for every shortcut press; a newer session cancels the older one. |
| `text` | String | The exact selected text. Never written to disk (FR-024). |
| `sourceApp` | bundle id + pid | Used for exclusions, re-activation and paste-back. |
| `anchor` | TextAnchor | Where the popover and underlines go. |
| `mode` | `onDevice` / `online(connectionName)` | Shown in the popover (FR-015). |
| `suggestions` | SuggestionSet | See below. |
| `tone` | String? | Short Vietnamese label from the AI check (FR-017); nil offline. |
| `progress` | `(done, total)` chunks | For texts split into chunks (R8). |
| `notice` | String? | AI error, protected field, fallback paste, etc. (FR-016). |

**State**: `capturing → checkingOnDevice → checkingAI? → ready → applied | dismissed`.
`checkingAI` is skipped when no AI connection is ready. Any AX change event, Esc, click
outside or app switch moves to `dismissed` (FR-011).

### Suggestion

| Field | Type | Rules |
|-------|------|-------|
| `id` | UUID | |
| `range` | NSRange | Inside `text`; must match `original` exactly. |
| `original` | String | Non-empty. |
| `replacement` | String | Differs from `original`; may be empty (a deletion) for every kind except `spelling`, and never adds accented letters the original lacks. |
| `kind` | `spelling` / `grammar` / `punctuation` / `wordChoice` / `clarity` | Unknown kinds are dropped. Drives underline colour. |
| `ruleId` | String | Normalised rule key (e.g. `subject-verb-agreement`), used for MistakePattern. Spelling uses `spelling`. |
| `explanation` | String | Vietnamese, at most 2 sentences (FR-002). Spelling uses a fixed sentence. |
| `source` | `spellChecker` / `onDeviceModel` / `ai` | Shown as a small label. |
| `status` | `pending` / `accepted` / `ignored` | |

### SuggestionSet

Holds `text` and `[Suggestion]` sorted by `range.location`, with no overlaps (the filter
removes overlapping later ones).

- `accept(id)`, `ignore(id)`, `acceptAll()` change status only.
- `result` = `text` with accepted edits applied from the last range to the first, so the
  offsets of every other suggestion stay valid (FR-003).
- `pendingCount` drives the "Không thấy lỗi" state when 0 after all checks.

### TextAnchor

| Field | Type | Rules |
|-------|------|-------|
| `selectionBounds` | CGRect? | AppKit global; nil when the app gives no bounds. |
| `issueBounds` | [Suggestion.id: [CGRect]] | One rect per line the issue spans; empty when unknown. |
| `fallbackPoint` | CGPoint | Mouse position at shortcut time (FR-009 fallback). |
| `screen` | display id | The screen that holds the anchor (edge case: several screens). |
| `element` | AXUIElement? | Watched by the AXObserver; also used for paste-back. |
| `selectedRange` | NSRange? | The app's own range of the selection. |

### RewriteResult

| Field | Type | Rules |
|-------|------|-------|
| `target` | `formal` / `friendly` / `concise` / `clearer` | FR-018. |
| `text` | String | Rejected if a protected span is missing (R10). |
| `diff` | [DiffToken] | Word tokens marked `same`, `removed`, `inserted`. |

## Persisted

### PersonalDictionary (`writing-v1.json`)

`words: [String]` — case-insensitive, trimmed, unique, at most 2,000 entries. Words here
are never flagged (FR-019). Added with "Bỏ qua mãi"; listed and removable in Cài đặt.

### ExcludedApp (`writing-v1.json`)

| Field | Type | Rules |
|-------|------|-------|
| `bundleId` | String | Unique. |
| `name` | String | Display only. |

The shortcut in an excluded app shows "Trợ lý viết đã tắt cho <name>" and reads nothing
(FR-023). Default list: Keychain Access, 1Password, Bitwarden, Terminal, iTerm.

### MistakePattern (`mistakes-v1.json`)

| Field | Type | Rules |
|-------|------|-------|
| `ruleId` | String | Key. |
| `kind` | Suggestion kind | |
| `title` | String | Vietnamese name of the mistake, e.g. "Chia động từ ngôi thứ ba". |
| `count` | Int | Accepted fixes of this rule. |
| `examples` | [String] | Up to 3 corrected sentences, newest first, each ≤ 200 characters. |
| `explanation` | String | Latest Vietnamese explanation. |
| `lastSeen` | Date | Patterns not seen for 90 days are pruned on load. |

Bounded to 200 patterns (least recently seen dropped first). Only written when "Ghi lại
lỗi để ôn tập" is on (FR-020). Stats show patterns seen in the last 30 days (FR-021).

### Settings (UserDefaults)

| Key | Default | Meaning |
|-----|---------|---------|
| `HotkeyEnabled_Writing` | true | Option + G on/off (`GlobalHotkeyKind.writing`). |
| `Writing_RecordMistakes` | true | FR-020. |
| `Writing_UseAI` | true | Run the deeper AI check when a connection is ready. |

## Relationship to existing data

- A `MistakePattern` with `count ≥ 2` produces one `AdaptiveLesson`
  (language `en`, goal `writing`, original = newest example, meaning = explanation,
  context "Lỗi viết của bạn") in the existing `Learning/adaptive-v1.json`. Its id is the
  existing hash of language + goal + original, so re-adding is a no-op.
- Clearing the mistake history (FR-022) moves `mistakes-v1.json` to the Trash and starts an
  empty one; lessons already added to review stay, as other review items do.

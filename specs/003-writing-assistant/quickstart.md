# Quickstart: Validating the writing assistant

**Feature**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md)

How to prove the feature works end to end. The validation report must say which steps ran,
on which Mac, with or without Apple Intelligence and with which AI connection, and list
anything not checked.

## Prerequisites

- Apple Silicon Mac, macOS 14+ (Apple Intelligence on-device grammar needs macOS 26+ with
  Apple Intelligence turned on; run the offline steps once with it and once without, or
  report which case was covered).
- Trans Tools built and installed:
  1. `zsh scripts/build-trans-tools.sh`
  2. quit the running app, replace `/Applications/Trans Tools.app` with
     `build.noindex/Trans Tools.app`, then open it.
- Accessibility permission granted to Trans Tools.
- For online steps: one AI connection ready for "Dịch & trả lời nhanh".

## 1. Automated tests

```bash
swift build --build-tests && swift test --skip-build --filter Writing
```

Expected: all `Writing*` tests pass. They cover the suggestion filter (protected spans,
Vietnamese text, overlaps, unknown kinds), `SuggestionSet` applying edits back to front,
popover placement on every screen edge, JSON parsing of the AI reply, word diff, storage
round-trips (broken file kept, version mismatch, bounds, 90-day pruning) and the review
lesson mapping. The full suite must show no new failures beyond the two known ones.

## 2. Sample set accuracy (SC-002, SC-003, SC-004)

The fixture `Tests/LocalTTSTests/Fixtures/writing-samples.json` holds 50 sentences with
known mistakes typical of Vietnamese writers (each with its expected fixes), 50 correct
sentences, and 20 sentences containing URLs, emails, numbers, code and names.

```bash
TRANS_TOOLS_WRITING_EVAL=onDevice swift test --skip-build --filter WritingEvalTests
TRANS_TOOLS_WRITING_EVAL=ai swift test --skip-build --filter WritingEvalTests
```

The eval tests are skipped unless the variable is set. They print found/expected per
sentence and the totals. Pass when: AI finds ≥ 85 % of mistakes, on-device ≥ 60 % of
spelling and basic grammar mistakes, < 10 % of correct sentences get any suggestion, and
0 protected spans are changed.

## 3. Popover at the text (User Story 1, FR-007–FR-012, SC-008)

In each of Mail, Notes, Messages, Safari (a text area), Chrome (a text area), Slack, Teams,
Pages, TextEdit and VS Code:

1. Type `She don't knows the answer yesterday. Their going too the meeting tomorow.`
2. Select it, press Option + G.
3. Expected:
   - popover with an arrow appears next to the selection (≤ 24 pt away), fully on screen;
   - mistakes underlined on the original text, or in the popover preview where the app
     gives no positions (record which);
   - hovering a card highlights its word; clicking an underline focuses its card;
   - ↑/↓, Return, Delete, ⌘Return and Esc work.
4. Accept two cards, ignore the rest, press "Thay vào văn bản": only those two places
   change and the app comes back to the front. Undo in the app restores the original.

Also check: selection near the bottom edge (popover flips above), a second display, a
full-screen app, scrolling the app while the popover is open (popover and underlines
close), and a correct sentence ("Không thấy lỗi", closes after 2 s).

## 4. Offline (User Story 2, FR-013, FR-016)

1. Turn Wi-Fi off. Check the sample paragraph: spelling appears within 1 s, chip says
   "Trên máy".
2. With Wi-Fi on, set an invalid key on the active connection: on-device results still
   show, plus the AI error notice with "Mở Kết nối AI".
3. Fix the key and press "Kiểm tra sâu hơn": AI suggestions are added without reselecting.

## 5. Tone and rewrite (User Story 3, FR-017, FR-018)

Select `send me the report now. link: https://example.com/r/42 thx` and pick "Trang trọng".
Expected: rewrite beside the original with the diff highlighted, URL and "42" unchanged,
"Dùng bản này" puts it into the text. Without an AI connection the tone menu says it needs
one and offers "Mở Kết nối AI".

## 6. Learning from mistakes (User Story 4, FR-019–FR-022)

1. Accept a subject-verb fix in three different texts; open Cài đặt → Trợ lý viết →
   Thống kê lỗi viết: that pattern is first, with your example.
2. Next day (or with the clock moved forward), the daily review contains the lesson
   "Lỗi viết của bạn".
3. "Bỏ qua mãi" on `kubectl`: checking it again shows nothing.
4. Turn off "Ghi lại lỗi để ôn tập", accept a fix: `mistakes-v1.json` is unchanged.
5. "Xóa lịch sử lỗi": the old file is in the Trash, stats are empty, the dictionary still
   has `kubectl`.

## 7. Privacy and safety (FR-023, FR-024, FR-025)

- Option + G in a password field (e.g. Safari login form): protected message, nothing read.
- Option + G in Terminal (excluded by default): the "đã tắt" message.
- After closing the popover, search `~/Library/Application Support/TransTools` for the
  checked sentence: no match.
- Option + F still shows the old single rewrite bubble.

## 8. Resources (SC-001, SC-006, principle II)

- Time 10 runs of a 400-character paragraph: on-device result ≤ 1 s and AI result ≤ 5 s
  in 9 of 10 (report the first cold Apple Intelligence run apart).
- `python3 scripts/measure-macos-cpu.py` with Trans Tools idle, before and after the
  change: idle CPU rises by no more than 1 percentage point; no AX observer or overlay
  window exists while the popover is closed.

# Mascot mini tools — 2026-10-20

## Intended behavior

The mascot launches a shared mini window for Quick Translate, Text Reader and Conversation. Compact subtitles remain anchored above the mascot. Full dashboard is explicit through “Mở đầy đủ”. Notebook, vocabulary review and frequent settings also have lightweight entry points.

- Switching tools retains independent translation, reading and conversation drafts in memory.
- The full reader shares both text and language; full Quick Translate shares input.
- Opening the full dashboard hides mini tools and both subtitle presentations.
- Closing mini tools hides the panel and cancels its translation request; it does not terminate a meeting or clear drafts.
- Microphone conversation starts only after an explicit Start action, and is disabled during a meeting.

## Evidence and remaining gates

- Debug build succeeded.
- Existing suite: 105 tests, 7 skipped, 0 failures.
- Focused state/route tests in `MascotMiniToolsTests.swift`: 2 passed, 0 failures.
- Release packaging succeeded. Direct GUI confirmed mascot → Quick Translate opens the mini window, without the dashboard. Screenshot exposed excessive empty height, so the initial panel height was reduced from 470 to 350 pt afterward. AX text entry initially returned AXError.failure; subsequent AX setValue and tool switching verified draft retention as recorded below. No installation or publication claimed.
- Verify core four tools at minimum width, text entry, draft retention, full transition, red-close and reopen, and subtitle exclusivity on the built app.
- State/route tests do not establish visual correctness, smooth animation, microphone behavior or CPU performance.

## Follow-up runtime evidence

- Reader text entered through AX, counter updated to 30 characters.
- Switching away and back retained that reader text and a separate translation draft.
- Reader “Mở đầy đủ” visibly selected the full Text Reader tab with the same text and language; mini window disappeared.
- Initial height reduced to 350 pt and translation composer moved directly below its introduction.
- Shared reader playback ownership and a shared conversation text input were added afterward; release compilation succeeded; runtime verification of those last changes remains pending.

## Latest build check

- Release packaging after session reset change: success (`/tmp/mini-tools-release-verified.log`, 77.80 seconds).
- Launched latest built app: only mascot visible initially.
- Mascot Conversation icon opened unified mini, with Start button and inactive state; no automatic microphone start.
- Entered conversation draft through AX; “Mở đầy đủ” opened selected Conversation tab and the same draft was visible in its text input.
- Still to verify: actual reply/audio, shared playback Stop, compact subtitle switching, native close/reopen, minimum-size visual review and smooth expansion. Not installed over Applications.

## Reader and compact subtitle verification

- Latest built mini reader: inserted 114-character synthetic text, Read enabled Stop; Stop returned it to disabled. Text remained intact.
- Screenshot confirmed reader layout at initial compact window size.
- Native red-close hid mini and mascot remained visible in screenshot. CUA then reported noWindowsAvailable on the accessory window, so reopening through mascot in the same process is still unverified.
- After clean restart, mascot Subtitles icon visibly opened `mascot-quick-subtitle`, a dark mint rectangle with downward arrow; no full dashboard opened.
- Compact controls were entirely conditional on hover. Changed them to remain present at reduced opacity, with a stable hit shape and accessibility container. This last change needs rebuild/runtime verification.

## Compact controls final build

- `/tmp/mini-tools-controls-build.log`: release packaging successful, 61.86 seconds.
- `/tmp/mini-tools-final-tests.log`: 2 focused tests passed, 0 failures.
- Latest app restart → mascot → compact subtitles: AX now exposes Start, Open Full and Hide without hover.
- Open Full action returned an AX error, but re-query authoritatively showed `meeting-subtitle-hud` with its complete toolbar and composer; transition itself succeeded.
- Goal remains open pending remaining runtime checks (close/reopen in same process, actual chat response under available AI service, minimum-size layout and animation observation). No installation or publication performed.

## Same-process reopening and translation

- Both custom X and native red-close → mascot → Quick Translate succeeded in the same process; draft `Bản nháp kiểm tra đóng mở` remained visible. Earlier CUA failure did not recur.
- Mini translation of synthetic `Could you review this PR before deployment?` returned `Bạn có thể review PR này trước khi deploy không?`, visible bilingual result with copy/listen/note controls.
- Open Full selected Quick Translate and preserved source, but initially left result blank. Added guarded adoption of latest translate result (matching input and target language; ignores already adopted IDs). Rebuild/runtime check of this fix pending.
- Automated edge drags did not resize the panel; asked user to distinguish tooling limitation from resize bug. No resize success claimed.

## User-reported follow issue

User reported that clicking Subtitles opens a popup that does not follow the mascot. Compact subtitles previously positioned themselves using move notifications only. Changed the compact panel into a native child window of the mascot, so AppKit carries it with the parent without polling. Move, resize and screen-change observers recompute the screen clamp and arrow location. Hiding the compact panel detaches it from the parent to prevent unintended reappearance. Build/runtime verification pending.

Full suite before this follow fix: 107 tests, 7 skipped, 0 failures (`/tmp/mascot-mini-suite-final.log`).

## Follow issue confirmed by user

User tested dragging the latest built mascot and explicitly confirmed: “Đã đi theo đúng”. The native child-window approach resolves the reported following issue. Placement math has additionally been extracted into `MascotSubtitlePlacement` for regression checks (translation, screen clamping and below-mascot fallback).

## Current audit — final source pass

| Requirement | Evidence | Status |
| --- | --- | --- |
| Startup uses mascot, full dashboard explicit | Repeated fresh launches showed only mascot; full button selected corresponding tab | Verified |
| Quick Translate mini works | Synthetic Developer translation succeeded, bilingual result visible | Verified |
| Quick Translate full transition keeps result | Latest built app showed source and `Vui lòng review PR này trước khi deploy.` in full Quick Translate | Verified |
| Reader mini and full continuity | AX text entry, Read/Stop state transition, full reader preserved text/language | Verified |
| Conversation mini and full continuity | Opens inactive; typed draft appears in full Conversation | Verified for UI; live reply not retested |
| Compact subtitles default and full explicit | Compact screenshot; expand opened meeting-subtitle-hud | Verified |
| Compact subtitles follow mascot | User explicitly confirmed correct following after native child attachment | Verified |
| Closing and reopening retains draft | Custom X and native close tested in same process | Verified |
| Small window avoids translation overflow | Translation body is now vertically scrollable; final build screenshot verified initial size | Minimum edge resize remains unverified |
| No request per typed character | Store only submits through explicit action; entry alone left send available | Verified by source and UI |
| Latest packaging | `/tmp/mascot-mini-delivery-build.log`, 78.17 seconds, successful | Verified |

Latest source adds a vertical scroll container around mini translation content. No claim of measured animation FPS/CPU gain, live chat quality, actual multi-monitor hardware validation or completed minimum-size edge dragging. No installation over Applications or publication in this task.

Final full suite: `/tmp/mascot-mini-delivery-tests.log` — 108 tests, 7 skipped, 0 failures. Reported main-actor wake-delay microbenchmark 1 ms is a test result only, not a runtime UI/CPU benchmark.

## Idle state correction

User noted that the compact panel said “Đang chờ lời nói…” before starting. Changed the empty state to “Bấm Bắt đầu để hiện phụ đề” while idle; waiting for speech is reserved for a running meeting. Full and compact status labels now distinguish not started from stopped. The recording control says “Dừng” (stop icon), matching its existing stop-and-save action rather than implying a resumable pause. A stopped caption with no translation says “Chưa có bản dịch”. Release packaging and runtime check pending in `/tmp/mini-subtitle-status-release.log`.

Status-label release build completed successfully (`/tmp/mini-subtitle-status-release.log`, 64.54 seconds). Fresh launch and mascot → compact subtitle succeeded. The inspection tool captured the mascot parent window and cropped the child popup, so complete idle-label visual verification was limited; source conditions and successful compilation establish the implemented states, not a full UI assertion. Applications installation remains unchanged.

## Text-first mini conversation

Audit found that typed chat was disabled until microphone Start. Added explicit text-session startup through Send (no microphone/speech authorization, no automatic greeting, no automatic TTS). Speech callbacks are gated to microphone sessions. Text sessions avoid stopping shared TTS when started/stopped. Failed setup preserves the input; accepted sends retain the user turn in conversation history. Voice Start remains an explicit separate action. Debug build passed; release/runtime validation pending (`/tmp/mini-text-chat-release.log`).

Text-first conversation runtime verified on built app: Send enabled after entering a synthetic English greeting request while still inactive; sending started a text session without microphone authorization. AI replied in English with Vietnamese translation, and status became `Nhắn tin · micro đang tắt`. End returned to inactive while retaining both turns. Updated initial guidance to mention typing or microphone. This supersedes the earlier live-reply verification gap. Final suite in `/tmp/mini-text-chat-tests.log` pending.

Text-first release build succeeded (74.99 seconds); full suite after final guidance change: 108 tests, 7 skipped, 0 failures (`/tmp/mini-text-chat-tests.log`). Packaged release predates only the last guidance-string edit; executable source/debug tests include it. No installation or publication performed.

## Compact mascot sizing

Reduced only the floating mascot avatar size by 12% (80 → 70.4 pt; pixel 64 → 56.32 pt). Launcher button sizes, overall hit region and orbit dimensions remain unchanged. Head bounds are measured from the resized avatar, so compact subtitles reuse the current head location rather than a fixed offset. Release build in `/tmp/mascot-compact-size-build.log` pending visual check.

Compact-size release completed successfully (70.57 seconds). Fresh launch screenshot showed the smaller avatar; clicking its visible body opened the unchanged nine-button orbit. Subtitles action reopened the child popup above it. The screenshot captured the parent region only and cropped most popup text; no complete-popup content assertion is made from it. Build includes latest text-first chat and guidance changes. Applications app remains unchanged.

## Final acceptance audit

This section supersedes earlier pending entries for the mascot/mini-tool redesign.

- User confirmed small-window resizing works and content remains usable: “Kéo được, nội dung vẫn ổn”.
- User confirmed compact subtitle follows the mascot correctly.
- Runtime verified all launcher destinations: Quick Translate, Reader, Conversation, compact Subtitles, Notebook, Review and Quick Settings. Notebook showed search/list/preview; review handled no due words; settings displayed its controls without changing preferences during inspection.
- Runtime verified explicit full transitions for translation (input and result), reading (text/language), conversation (draft) and subtitles. Source audit confirms `showMainWindow` hides both subtitle presentations and mini tools; `show` hides the dashboard and conflicting panels.
- Runtime verified same-process close/reopen with draft preservation, Reader Read/Stop, Developer translation and text-only bilingual chat response. Microphone voice startup remains an explicit separate action using the existing speech pipeline.
- Latest release build: `/tmp/mascot-compact-size-build.log`, success. It includes final guidance, truthful subtitle state labels, text-first chat and 12% smaller floating avatar. Latest full suite before the size-only adjustment: 108 tests, 7 environment-dependent skips, 0 failures. The size-only adjustment was visually checked on the release build; no new tests added for it.
- Source checks confirm the idle subtitle says “Bấm Bắt đầu để hiện phụ đề”, waiting text is conditional on running, and stopped captions do not claim active translation. Full status distinguishes not-started/stopped and stop control matches its stop-and-save behavior.

The implemented and checked deliverable is the local macOS build and source redesign. No Applications replacement or remote publication was performed. No quantified CPU/FPS improvement or multi-monitor hardware certification is claimed; those are not acceptance claims for this UI routing delivery.

## Border and placement polish — 2026-10-20

- Mini tool panel now uses a higher-contrast mint gradient outline with a restrained inset highlight, scaled below the thicker Learning Board frame so it stays proportional at the 400 × 300 pt quick-tool size. Light-mode colors were strengthened after visual review showed the previous outline blended into white. The native floating-window shadow remains disabled.
- The single-path bubble keeps its arrow shoulders joined to the panel outline without a crossing seam. Arrow Y is based on the stable mascot window centerline while X remains aligned to the measured artwork; a delayed settled refresh handles the orbit's collapse animation.
- Runtime visual review on the installed release covered dark and light themes plus Reader, Quick Translate, Conversation, Notebook, Review, and Quick Settings. The light preference was restored to its original off state after inspection. The mascot → quick-tool route opened the floating mini panel and did not open the main dashboard.
- Focused tests after the final border adjustment: `MascotMiniToolsTests`, 12 passed, 0 failures. Placement and single-path tail geometry are covered at all four edges and near display bounds.
- Release executable linked, but SwiftPM returned a packaging-stage `GenerateDSYMFile` `Operation not permitted` error from `dsymutil`. The linked binary was copied into the app bundle, ad-hoc signed, verified with `codesign --verify --deep --strict`, installed to `/Applications/Trans Tools.app`, and launched for the visual check.
- Remaining certification limits: this review used the current desktop and did not certify multiple physical displays or quantify animation performance. The requested alignment, border contrast, shadow removal, mini-panel routing, and per-tool shared chrome were checked on this machine.

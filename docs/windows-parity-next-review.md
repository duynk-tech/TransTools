# Windows UI parity — 09/10/2026

Changes prepared against the current macOS layout:
- Main window: 1280 × 820, minimum 1200 × 640; compact navigation.
- Quick Translate: grammar, translate, capture and context actions share the top header. Language selection and domain share one row. Two text panels fill the remaining space.
- Text Reader: language row and options button; engine, speed and normalization are in an on-demand popup. Text remains the main content area.
- Settings: 280 px sidebar and consistent content margins; save actions align right.
- UI smoke suite: 1200, 1280 and 1440 px layouts, plus reading-options popup opening and overlap checks.

Validation here: all XAML is valid XML and declared event handlers exist.
Still required on Windows: WPF compilation, smoke execution, screenshots compared to macOS, keyboard/popup interaction and real Windows 10/11 audio tests. No installer was built or published in this update. Website remains Coming soon.


## Current-state audit, 10 October 2026

The current macOS registry actually contains two TTS models (Supertonic 3 and VieNeu v3 Turbo), a shared ONNX native runtime, and one Vietnamese speech pack containing both models. STT/translation/language-model filters exist in the Mac UI but the current registry has no entries in those categories. Do not invent unsupported models to populate Windows tabs. Sources: Sources/TransTools/Models/ModelRegistry.swift and ModelStoreView.swift.

Windows now has compatible GitHub metadata refresh, both installers, installation/action visibility and actual per-model storage presentation. Native runs 38053541683 and 38054514910 passed build, contracts, three-size render/layout checks. Filters, per-language default selection, model storage presentation and settings visual refinements are implemented; installed-default audible routing still needs end-to-end verification.

Remaining real model-manager work: a cancellable Vietnamese pack installer that skips already verified components, data-driven details and voice-profile/recording workflows. PersonalVoiceManager/PersonalVoiceModel/PersonalVoiceRecorderView/PersonalVoiceSettingsView implement the Mac flow; no corresponding Windows personal-voice service was found in current Services/Speech or ViewModels/Views. Existing VieNeu synthesis is not proof of voice-cloning parity. Do not add CUDA training (the user removed that scope). Physical Windows 10/11 audio/DPI verification and offline translation remain broader app gaps.

Conversation source audit: main bubbles now align with Mac speaker/translation presentation (fa22b3a/e73b72a, native run 38056550259 passed; 1200px screenshot inspected). Editable learner name and persisted 1–30s numeric pause controls now pass native run 38057764794 with inspected PNGs. Remaining differences include reply suggestions, unified start/end lifecycle controls and compact-window presentation.

Live conversation pause configuration now updates the existing endpoint under the PCM lock, preserving silence/speech history; native run 38061895731 passed. Remaining conversation scope: reply suggestions, start/end/microphone lifecycle parity and compact-window UI.

Conversation control update (c26721e–9da23d5): unified start/end/resume action and automatic microphone entry after opening/successful replies are implemented; typed drafts prevent automatic capture, and main/mini inputs are protected during capture/processing. Native 38062718887 passed base fixtures; pending-start stop fixture passed under 38063065096; 1200px controls screenshot inspected. Remaining validation: recognition result generation guard after stop, live provider/playback/capture cancellation and Windows 10/11 devices. Reply suggestions and mini-window visual parity are still incomplete.

Latest conversation state, 10 October: native runs 38065134734 and 38065751617 passed mini six-turn projection, independent translation preference, draft/footer reflow and reply speech interruption fixtures. Native 38066679165 passed late recognition End/Cancel/Dispose and late opening reply disposal guards, including a current-result acceptance control. These supersede the earlier missing-control/mini-layout/late-result audit items above. Remaining conversation gaps include reply suggestions, topic/profile detail parity, partial recognition and physical provider/playback/microphone testing. Broader model-manager/voice-recording/offline-translation and Windows 10/11 interactive gaps remain; the app has not achieved whole-product parity.

Latest audit continuation: reply suggestions now pass native 38067780514 with inspected 1200px sidebar render; the earlier missing-suggestions item is superseded. Settings/storage layout passes 38068157361 and inspected 1200-storage-cards.png. Current Mac CaptionCardView in App.swift:7434–7634 still exposes per-caption source/translation listening and copy actions plus language badges and translated-text emphasis; the Windows MeetingView currently lacks those actions/badges. These remain concrete UI/functionality parity gaps. Windows live-save/footer behavior is being corrected under 30385c6; native validation pending. Full Windows 10/11 interactive validation, personal voice and offline translation remain outstanding.

Caption actions/badges/text hierarchy now pass native 38069773315; inspected pending/ready PNGs supersede the earlier missing-caption-actions audit. Physical output/feedback prevention remains device-tested only by deterministic guards, not a live Windows machine. Main meeting scrolling needs final-line/end-position checks after variable-height translation reflow. Keep whole-product parity unproven.

Main meeting end scrolling after translation growth and mode reflow now passes native 38070429758 with inspected PNGs; this supersedes the final-line gap above for deterministic UI behavior. Next UI audits should cover the remaining notebook/learning/settings/mascot screen differences against current Mac, plus actual high-DPI/physical Windows behavior. Whole-product offline translation and personal voice remain outstanding.

Notebook source audit, 11 October: Mac Notebook.swift:81–83 and :227–230 groups sessions into Today/Yesterday/Earlier. Windows NotebookViewModel currently sorts CreatedAt descending and filters SessionsView but has no GroupDescriptions; date grouping is an explicit remaining UI gap. Sidebar joined filters and compact icon/title/date rows are under native validation in 2494696. Keep note/summary workflows and remaining notebook presentation differences in scope.

### Notebook notes/summary parity audit, 11 October

Current macOS Notebook.swift (650–725) exposes Notes for meetings and conversations, a separate Action Items sheet for meetings, and Word/text/SRT exports. Notes stay in a sheet to preserve reading space. Windows hides Notes for conversations, shows a 160px inline summary, and offers Word/SRT only. ConversationSession has no Notes field; routing conversation notes through SessionStore would incorrectly write meeting data. Add conversation notes persistence through the shared conversation owner before enabling Notes. Action items and text export require real functionality rather than renamed summary labels.

Mac MeetingNotesSheetView uses Markdown preview by default, toggle editing, AI append against latest notes, cancellation and autosave. Windows MeetingNotesWindow still defaults to editable tabs with explicit Save and optional summary replacement. This lifecycle remains a gap; conversation persistence alone is verified. Notebook bilingual translation now has a light mint inset in root source (pending native render) matching current Mac Notebook.swift around line 940.

Personal voice source audit: Mac VieNeuSpeakerEncoder accepts 16kHz mono 3–8s samples, uses 400/160 frames, FFT512, 80 mel bins, DC removal/preemphasis/Povey window and mean normalization. ONNX input [1,frames,80], output192. Pinned encoder revision61b85e3d937fbbacb387714180e8182823512523, size28303423, SHA256a6ac6a63997761ae2997373e2ee1c47040854b4b759ea41ec48e4e42df0f4d73. Mac writes speaker_emb-only voice.json. Windows currently consumes presets but has no personal-profile registry/recorder/encoder. Port needs numerical fixtures before claiming cloning. No CUDA training.


## Current authoritative status — 11 October 2026, after vocabulary updates

Earlier gap lists above are historical and are superseded where noted here. Notebook date groups, conversation notes persistence, TXT export, separate action items, Markdown preview/edit, AI append/cancellation, notes autosave/close recovery and single transcript outline have native Windows evidence in windows-ui-review-2026-10-10.md. Learning now opens a searchable vocabulary library before explicit flashcard review; due/phonetic filters, manual mastery persistence, context entry and successful-save popup dismissal have native fixtures.

Inspected run 38100912933 (5742db1) popup image 1200-notebook-add-word.png: four labeled fields, Cancel, disabled empty Save, consistent mint outlines. ui/result.txt passes seven routes at 1200/1280/1440 widths; bindings.txt is empty. Evidence: /Users/duynguyen/Documents/Codex/Windows UI Review 20261011-vocabulary-save-popup/Windows-contract-evidence. Progress base/menu passes 38100771985; percentage bars/icons under b295d9d still pending run 38101281250.

Whole-product parity remains unproven. Substantial remaining work includes personal-voice capture/profiles/speaker encoder and routing, combined Vietnamese pack installation, Windows offline translation, checklist/reminder export, partial recognition/topic/profile detail, and physical Windows 10/11 device/DPI/install/long-session validation. Current source audit confirms Mac speaker encoder front-end accepts 3–8 seconds of 16kHz mono samples and outputs 192 values through ONNX; Windows VieNeuEngine only loads presets. The next personal-voice implementation must compare its numerical front-end against current Mac Accelerate output before claiming cloning support. No CUDA training.


## Verified mint UI continuation, 11 October 2026

Native Windows run 38106193983 (6070d80) passed seven routes at 1200/1280/1440 widths with no WPF binding errors. Inspected 1200px Meeting, Notebook, Quick Translate, Text Reader and Conversation PNGs in `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-mint-layout/Windows-contract-evidence/ui`. These prove those rendered fixtures, not interactive Windows 10/11 audio or full feature parity.

Run 38107057840 (395746e) passed the basic mascot popup opening by right click, meeting event dispatch once, closing on hide and overlap validation. Inspected `mascot-action-popup.png` in `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-mascot-popup/Windows-contract-evidence/ui`: mint panel, identity header and four aligned actions. Later meeting state/start-stop changes (18d4835, 1aa48a0) and centered placement (f01991e) require their own completed native evidence. The popup still lacks macOS inline quick translation, activity selection, corresponding utilities and complete settings integration. Do not treat replacement of the native context menu as full mascot parity.


## Superseding audit — 11 October 2026, header and subtitle continuation

The objective remains whole-app macOS parity; a green render suite is not proof of that objective. Root macOS source is the reference, rather than the stale Swift checkout on the Windows branch.

Verified native runs: 38124522726 (98566d5, settings edge/sidebar layout), 38125099443 (83f97bb, shared action typography/padding), 38125191917 (5a509f0, navigation typography/icon/corners), 38125283610 (df693fd, subtitle header menu compilation and existing UI fixtures), 38125361853 (23b7a1d, top/bottom placement and hide/show preserve subtitle history). The menu integration is not yet covered by a full user-click fixture. Settings render evidence was inspected at `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-settings-layout/Windows-contract-evidence/ui/1200-6.png`; all seven routes/three sizes pass the result file.

The personal-voice gap has narrowed in source: bounded WASAPI sample capture, quality gates, local profile store, encoder artifact installer, numerically compared speaker features and ONNX encoder exist. This does not provide the Mac user flow: Windows still needs the recording/profile screens, profile selection, normal SpeakAsync routing, real encoder inference and audible verification. CUDA training remains excluded.

Mascot now has shared inline quick translation and six cached static activity poses, with recording pose priority and restored selection after stopping. Run 38124312231 passed these activity transitions and centered-placement fixture. Inspected artifact: `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-activity-check/Windows-contract-evidence/ui/mascot-action-popup.png`. Remaining Mac mascot scope includes full activities/animation behavior, activity persistence, utilities and complete interaction/settings parity.

Pending latest work: persisted subtitle top/bottom selection (d5e6aaa, run38125574674), LIVE badge binding fix (b4a12e5) and its recording-state/bounds fixture (24a1eef, run38125750087). Run38125664988 tests the older 888144b binding and cannot prove the subsequent fix.

Next substantive implementation should address the personal-voice user flow or the combined speech-pack installation rather than repeatedly adjusting already-verified header metrics. Other whole-app gaps remain Windows offline translation, adaptive-learning detail parity, task/reminder export, full garden/mascot parity, and physical Windows10/11 device, DPI, installation, recognition accuracy and long-session testing. Do not mark the objective complete or publish a Windows installer based on these narrow fixtures.


## Verified personal voice UI and LIVE — native run 38126722200

Commit8974d4e passed Windows build/contracts and seven routes at three window sizes with no binding errors. The LIVE badge now follows recording state through its visual ancestors (4aadbd8), stays within tab bounds and disappears when recording stops. The personal recorder empty/busy/processing guards are covered, with rendered `personal-voice-recorder.png` inspected alongside `1200-meeting-live-header.png` in `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-personal-voice/Windows-contract-evidence/ui`.

Windows now has the recording window, 3–8s bounded capture, quality check, owned sample playback/cancel, local profile creation, recording-only elapsed/word guide, advanced saved-profile selection, and chosen-profile routing through reading/device playback/export. This source and UI evidence does not prove microphone capture, speaker-encoder inference with actual weights, or audible cloning. Still missing from the Mac flow: AI sample generation, transcript matching, countdown, full profile rename/delete UI and dataset management. Small visual fixes after inspected render set the Close button to40px and avoid font-weight changes during word highlighting so line wrapping stays stable; pending next full render.


## Visual refinement — meeting reading hierarchy

User reports that Windows still looks poor compared with Mac. Inspected native screenshots at 1280px show dense always-visible caption actions and secondary gray source text. Commit53564b8 makes the source dark medium-weight, the translation mint normal-weight, and reveals caption tools on hover or keyboard focus using opacity only (no visibility, margin, border-width or font-weight changes). A native fixture focuses Copy and verifies tool opacity and unchanged card size. Run38127790781 passed native build/contracts and seven routes at three sizes. Inspected 1280-meeting-ready-card.png and 1280-meeting-card-focused.png under /Users/duynguyen/Documents/Codex/Windows UI Review 20261011-meeting-refinement/ui; the focused card reveals actions and retains its size. Physical Windows10/11 and audio/model testing remain separate.

Remaining visual review: exact header tab widths/icon rendering; conversation options currently crowded; notebook hierarchy and sidebar widths; shared dropdown/text-input proportions; compare current Mac screenshots at equivalent content dimensions and DPI. Garden and mint styling alone do not establish visual parity.


## Conversation fidelity — 11 October

Compared root Sources/TransTools/AIConversation.swift lines446–505: Mac keeps language/topic/options in a horizontal scroll row and disables language/topic after turns exist or while active. Windows previously wrapped controls, constrained bubbles to620px, and allowed changing topic during retained conversations. Commits87a848b and35e0821 replace wrapping with a named horizontal ScrollViewer, remove the fixed bubble-width cap and add CanConfigureTopic with state/collection notifications. Native fixtures exercise option-scroll end and bounds, wide-window bubble width, and disabled existing-conversation pickers. Superseded run38128354234 was explicitly cancelled after the state fix; latest run38128437002 passed native build/contracts and seven-route, three-size render validation. Inspected1440-5.png and1200-conversation-options-end.png in /Users/duynguyen/Documents/Codex/Windows UI Review 20261011-conversation-fidelity/ui: wider bubbles, one options row, and disabled topic/language on existing conversations. No physical-device/audio verification is claimed.

Header source comparison: Mac uses fixed natural-width tabs with3px gaps, hides an empty notebook badge and can show due-learning counts. Windows still distributes six tab widths proportionally and always shows notebook0. These remain concrete visual fidelity differences to address in the next header batch.


## Header fidelity — pending native render

Root Mac MainDashboardView/headerTabs and NavTabButton use13.5px labels,13px icons,15px horizontal padding,3px gaps, natural-width tabs, horizontal scroll with no indicator and nonempty badges. Commits2367877/b6dcbfa implement that layout on Windows, selected-tab BringIntoView, empty notebook badge suppression, selected-language due-word badge (matching Mac LanguageLearningManager.dueTodayCount),36px header actions,18x8 header padding and20%-white header for continuous garden. ComboBox corners now10px. Native run38129227810 is current; superseded38129146839 was explicitly cancelled after the backdrop/height completion. Added checks inspect badge counts/visibility, natural column widths and selected tab inside scroll viewport on all seven routes and three actual window sizes. Await rendered evidence; this is not whole-app parity completion.


## Render correction and real-model verification

Run38129227810 passed its then-current native checks, but inspecting1200-meeting-live-header.png under /Users/duynguyen/Documents/Codex/Windows UI Review 20261011-natural-header/ui contradicted full selected-tab visibility: existing selected Settings was partially clipped when LIVE expanded the header. Commit355a2d7 coalesces a Loaded-priority reveal of the currently selected tab after recording, notebook counts, due counts or viewport width change. Added an explicit selected-tab viewport assertion while LIVE is present. Latest targeted UI run38129816536 is pending.

Independent run38129877257 enables test_models=true on the same commit for real Supertonic4-language synthesis, VieNeu phoneme/BPE upstream goldens, real ONNX nonempty finite output and cancellation. This still does not verify audible quality, actual voice capture, personal encoder/clone, interactive Windows10/11 devices or installation. Both jobs validate only; no installer publication is authorized.


## Verified header correction and real model inference

Run38129816536 at355a2d7 passed native build/contracts and seven routes at three actual sizes. Inspected1200-meeting-live-header.png under /Users/duynguyen/Documents/Codex/Windows UI Review 20261011-header-badge-fix/ui: Settings now fully visible after LIVE expands the tabs; the tab strip scrolls left content as on Mac when space is insufficient.

Run38129877257 at the same commit completed successfully with -RequireModels. Native log confirms no SKIP and Supertonic vi/en/ja/ko generated1.72/1.53/1.52/1.51 seconds of finite non-silent audio; VieNeu phoneme/BPE matched6 upstream goldens, real ONNX produced1.84 seconds of finite nonempty audio and cancellation passed. Those durations are output-audio lengths, not inference timing. Filtered authoritative log saved as native-model-tests.txt beside the header evidence. This narrows the preset native inference gap; audible fidelity, personal speaker encoder/clone, mic/loopback and interactive Windows10/11 validation remain unproven. No installer or release was produced.


## Language selector fidelity — pending native validation

Commits42da96a/42f005c/5c27345 add six frozen shared vector images (US/Vietnam/Japan/China/Korea/automatic globe), apply a common language template in Meeting, Quick Translate, Reader, Conversation, Learning, Voice settings and library filtering, and avoid language styling on the unrelated mascot activity selector. Meeting follows root Mac LanguagePairSelectorMenu: short EN/VI labels in the closed selector, full language names in the dropdown,36px controls,32px swap button, and hidden target/swap in original-only mode. UI checks assert stable cached images, language labels clear of arrows and mode-specific target/swap visibility; caption badge tests now inspect caption rows rather than toolbar labels. Latest run38130948331 is pending; superseded38130696043/38130790290 were explicitly cancelled after scoping and compact-toolbar completion.

Functional difference found during source comparison: Windows TranslateAsync skips only when the session provider equals legacy Tiếng gốc, while Mac skips when subtitleMode is originalOnly and resumes pending caption translations after switching back. Windows currently changes display visibility without stopping provider work or backfilling skipped rows; this needs a full session-safe scheduling fix, rather than a one-line skip that would leave previous rows untranslated. Meeting AI translation also needs cancellation passed through its provider call. These remain whole-app parity work.


### Verified language toolbar — 2026-10-11

Native Windows validation 38130948331 succeeded at commit 5c27345. Downloaded evidence to `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-language-toolbar`. Visually inspected `ui/1280-0.png`: source/target selectors display cached vector flags and short EN/VI labels; toolbar controls align at 36 pixels. Original-only tests verify target/swap visibility. This validates the scoped UI change, not complete macOS parity or physical Windows 10/11 readiness. Original-only backend translation scheduling and backfill remain unresolved.


### Settings headings verified — 2026-10-11

Commit 7bd8881 validated by native Windows run 38131706492 (success). Evidence downloaded to `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-settings-headings`; inspected `ui/1280-6.png`. Header icon/title/description match authoritative Mac sizes 18/20/12.5 and spacing 8/4. Eight settings pages checked across three viewport sizes. This is scoped proof only; section-card icons and other full-app differences remain. Commit cbf2709 (session-linked AI cancellation and late-update guard) is being validated separately by run 38132125814.


### Meeting cancellation validation — 2026-10-11
Native run 38132125814 for cbf2709 completed successfully (build, contracts, UI render). This establishes compilation/regression checks; no real-provider in-flight cancellation scenario was run, so behavioral cancellation remains indirectly verified by token propagation and dispatcher guard inspection. Next pending visual batch is d334f69: five settings card headers use Mac icon14/title13.5/divider16.


### Settings card headers verified — 2026-10-11
Native run38132525170 for d334f69 succeeded. Downloaded `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-settings-cards`; visually inspected ui/1280-6.png. Three visible card headers show mint icons, Mac13.5 bold labels, and dividers; permission/shortcut headers use same structure. Footer original-only correction b50da78 is undergoing run38136006400. Actual original-only translation scheduling/backfill is still not implemented; footer change is UI-only.


### Original-only scheduling implemented, validation pending — 2026-10-11
Commits0d72054/b986cea/e90560a replace serial translation channel consumption with MeetingTranslationPump: coalesced wake channel, original-only deferred captions, ordered active-session backfill, no polling timer, and non-replaying HUD translation updates. Recognition writes and completion wake the pump; preference changes wake it too. Normal stop while original-only drains recognition/presentation without waiting for mode change. In-flight requests may finish; no subsequent translation starts while paused. Tests cover deferred order/no calls while paused/stop/cancel/in-flight switching; UI tests cover updating existing current/history translations without admitting unseen old rows. Pending native runs38136504988(base) and38136678216(full). Legacy providerTiếnggốc remains permanently untranslated; stopped-session backfill not added. Whole-app parity remains unproven.


### Backfill and HUD native validation — 2026-10-11
Run38136678216 (e90560a) completed success. Inspected native logs: contracts PASS original-only recognition, ordered backfill/no HUD replay, paused stop, idle cancellation; contract source also includes in-flight mode switch at b986cea. WPF HUD tests pass current/history translation refresh without admitting unseen old captions, plus retained history and final-line scrolling. Cloud credentials test29f6654 passed in preceding run38136212462. Artifact download to `/Users/duynguyen/Documents/Codex/Windows UI Review 20261011-mode-backfill` remains live (session79011); visual inspection pending. These are fixture proofs, not physical microphone/loopback or live-provider results.

Artifact download completed; inspected ui/subtitles-side.png (white mint HUD, aligned hover actions, retained prior context and original fallback). ui/result.txt confirms seven routes, three window sizes, no WPF binding errors. This screenshot shows fixture fallback/layout, not proof of real speech accuracy.

## Local UI fidelity batch — 2026-10-11

- Native runs 38137553000 (notebook metadata), 38137345295 (notes layout), and 38137461189 (notes retry) confirmed completed/success via gh run view. These results do not cover the newer unpushed edits.
- Local pending: notebook filtered row numbering, radius 10 and tighter header/text spacing; Quick Translate title and 40px language controls; reader language/library/options on one row matching current TextReader.swift; conversation switch controls and title typography; mini chat subtle mint bubble strokes and 30px header actions.
- XML parsing and scoped git diff --check pass. UiSmoke ordinal assertion added but not executed. No dotnet runtime found on current macOS host. Native render/build for this batch remains pending authorization to push after automatic approval review rejected remote source upload.
- No claim of full Windows/macOS parity or physical Windows 10/11 validation.

- Additional local library alignment: 17pt bold heading, search icon and inset, 40px language filter, 16px card padding/12px gaps/radius, 240px part selector and 150px preview. Six changed XAML files parse. Native preview/layout validation pending. Checklist artifact 38137234669 inspected at 600px: wrapped editable task, mint header/footer, compact controls; this evidence covers that prior committed batch only.

- Local learning toolbar alignment: edge-to-edge translucent strip with bottom mint border; single horizontal tab row (scrolls at narrow width); 13px tab text, medium inactive/bold active; 40px language selector. Review statistics moved into Today content; status retained for every section and hidden when empty. XML parse and scoped diff check passed; native Windows rendering pending. Daily goal remains word-based and still differs from macOS minute-based goal; this batch does not claim feature parity.

- Local storage alignment: fixed folder/remove-or-lock positions (42x36), protected-data lock, 18px card padding and 13px title/11px detail. Scoped diff check passed; eight edited XAML files parse with no duplicate names in the owning window/control scope (templates excluded as separate scopes). Native render pending explicit remote upload authorization.

- Local notebook text selection parity: borderless read-only TextBox content hosts with one-way MultiBindings replace non-selectable TextBlocks; card owns hover border, mint selection. UiSmoke assertions adapted for readonly text and added selected substring copy/layout invariant. XML and scoped diff validation pass; new UI assertions have not run on Windows.

- Local About alignment: 600px width, 50px icon, 18px name/10px version, 12px feature headings/11px descriptions and compact mint cards. Added update action closing About then routing Settings section 6 to CheckUpdateCommand; injected callback keeps visual tests network-free. UiSmoke callback/close test added but not executed. XAML parse and diff pass; native rendering pending.

## Local compilation evidence — 2026-10-11

A previously installed SDK was found at /private/tmp/trans-tools-dotnet/dotnet (9.0.318), superseding the earlier PATH-only observation that no SDK was available.

- dotnet build windows/TransTools/TransTools.csproj --no-restore -p:EnableWindowsTargeting=true -v:minimal: SUCCESS, 0 errors, 45.85s. Two reports of the existing CS4014 notes Dispatcher.BeginInvoke warning (temporary WPF assembly and final assembly).
- dotnet build windows/tests/UiSmoke/UiSmoke.csproj --no-restore -p:EnableWindowsTargeting=true -v:minimal: SUCCESS, 0 warnings/errors, 22.13s.
- All 16 changed source files match root and review worktree.
- This proves compilation, including WPF markup generation, but DOES NOT execute UiSmoke, validate visual bounds, take new screenshots, or prove Windows 10/11 runtime/device behavior. Native execution still pending remote push approval.

## Learning minute goal alignment — 2026-10-11

Windows now stores DailyMinutes separately (5/10/15, default 10), displays the minute goal in toolbar, and edits discrete durations in the goal popup, matching macOS daily commitment choices. Existing DailyGoal field retained for old data compatibility. App cross-target build succeeded (0 errors, same pre-existing notes warning). Local AudioContractTests exited 0 and cover old vocabulary defaults, minute-goal round trip, and existing learning JSON with DailyMinutes removed preserving review progress. Full contract log: /private/tmp/trans-tools-learning-minute-contracts.log. Real Supertonic/VieNeu inference skipped in this run; not part of minute-goal proof. Native UI render pending approval. This adds goal configuration, not active-time tracking.

- Model license UI aligned to macOS 640x550, 17px heading, 12px license text, white reading panel on mint, defer left/accept right. Blank license disables accept and handler independently guards it. Added native fixture screenshot and missing-license assertion. App + UiSmoke cross-target compilation succeeds (0 errors, existing CS4014 warning only, 67.95s); native fixture execution/render not yet run.

## Conversation selection and mint presentation — 2026-10-11

Restored macOS bubble radius 16/padding 13; added restrained mint stroke and white assistant reading surface. Conversation source and translation use borderless readonly one-way TextBox hosts to support partial selection/copy without changing source messages. UiSmoke translation visibility assertion now inspects the actual text controls; added substring clipboard and layout invariant assertions. Native Windows execution remains pending remote upload authorization. Cross-target compilation is being checked; it does not establish visual/runtime parity.

Conversation selection batch: app and UiSmoke cross-target compilation succeeded, exit 0. Existing CS4014 notes warning only; native selection/clipboard and screenshot assertions have not executed on macOS.

## Reader editor fidelity — 2026-10-11

Aligned reading card to macOS 20px padding / 18px radius. Added heading icon and empty-input guidance; 17px text with 10px inset, 220px minimum editor area; footer count left and usage hint right. The editor template keeps scrolling and transparent content inside the card, retaining original text binding, busy readonly state and 5,000-character contract. XAML parse and scoped whitespace validation pass. Native screenshot verification remains pending.

## Mint reading sliders — 2026-10-11

Replaced default Windows slider chrome for the four current horizontal reading controls with a 3px mint track, 18px white thumb, stable hover border, focus ring and disabled opacity. Uses PART_Track and Slider large-change commands; existing value/range/snap bindings remain on the Slider. No new animation/timer. Native drag, keyboard, high-DPI and screenshot validation remain pending; XML parse succeeds.

## Compact voice choices — 2026-10-11

Matched macOS choice-card padding 16/radius 12 and 16px selection indicator, 13px bold titles/11px wrapped supporting text. Advanced VieNeu install is shown only for Vietnamese when missing; uses CanInstallVieNeu gate and right-aligned management actions. Existing engine and voice selection bindings are retained. Native layout and installed-state rendering pending; XML and scoped whitespace checks pass.

## Root background fidelity correction — 2026-10-11

Authoritative root App.swift lines 6330–6383 has a 20% white header and DashboardBackground without a global body veil. Removed Windows 65% body veil that washed out scenery. DashboardBackground.swift uses 68% white over personal photos: PhotoVeil now matches that opacity; mint-simple now uses Mac background #F6F8F6 rather than a garden gradient. Restored reader title/subtitle because App.swift wraps TextReaderView in that heading even though TextReader.swift itself does not; supersedes earlier removal based on the child view alone. XML and scoped whitespace checks pass. Native render verification pending.

## Joined segmented controls — 2026-10-11

Voice default/advanced and vocabulary review filters use position tags in the shared SegmentedOption template: rounded outer ends, square middle joins and single dividing strokes. Added disabled/focus presentation without changing dimensions on hover. Model filters retain separate-button layout; NotebookMode uses a separate template and is not covered by this change. XML and scoped diff checks pass; native rendering pending.

## Notebook joined controls and stable focus — 2026-10-11

NotebookMode now reserves a transparent 1px border at rest, so keyboard focus changes color only. Source/translation mode and record-kind selectors round only outer ends, with square internal joins; existing fixed/equal segment sizes and radio bindings retained. Disabled state gets opacity feedback. XAML and scoped whitespace validation pass; native focus/hover and rendered geometry remain unverified.

## Settings sidebar geometry — 2026-10-11

Compared authoritative SettingsDashboardView.swift: sidebar 280px retained; heading 14px bold with settings icon, row text 13px, icon square 26px/glyph 12px, padding 10px and 6px row gap, radius 8. Right content inset is 28px with section titles aligned to the same top position; added sidebar divider. Previous Windows heading was 22px. Native visual/bounds validation pending.

## Personal voice recorder layout — 2026-10-11

Compared PersonalVoiceRecorderView.swift: Windows recorder now 720x660, white surface, 17px bold title, 27px reading board/37px line height with 130px minimum, guided-reading caveat and separated explanatory footer. Guide toggle is disabled during CanEdit=false, aligning recording lock. This does not implement macOS countdown, speech-word verification, or multi-clip training datasets; these remain gaps. Native screenshot/runtime validation pending.

## Native validation and outstanding parity — 2026-10-11

Remote upload/testing explicitly authorized by user. Managed branch codex/windows-parity-build; latest source 1dbdfc8 at this audit. UI job 38142845308 (123fb28) completed successfully: seven routes at 1200/1280/1440, no binding errors; artifacts viewed for conversation, voice settings and recording. This is UI fixture evidence, not actual audio devices, recognition accuracy, model inference or Windows 10/11 interactive certification.

Job 38143662680 (2b10e48) passed reading-board changes. Job 38143814973 (0af9427) passed cancelable three-second recording lead-in, cancellation and disposal before opening the microphone. Later jobs 38144251131 and 38144533969 failed the overlap validator because the newly grouped install action was inside a RadioButton. Commit 297b7a4 separates those hit targets as siblings within the same visual card; job 38144709535 is running, result pending. Job 38144910026 targets 1dbdfc8, including the resizable notebook sidebar and synthetic drag fixture; result pending. Do not reuse earlier green jobs as proof of these later changes.

Authoritative geometry comparisons: App.swift QuickTranslateView and reader wrapper use 24px insets; AIConversation.swift uses 20; MeetingView uses horizontal16/top10/bottom14. Windows now matches those route insets, with notebook full bleed and no negative root margin. NotebookSplitLayout.swift defines sidebar min260/ideal300/max350 and detail min440; Windows now includes a real GridSplitter with those bounds. Latest native geometry/drag proof still pending.

Remaining requirements are not met by screenshots or successful cross-compilation:
- Inspect latest rendered routes/popups and selected/missing/installed/loading/error states against current root Swift. Validate keyboard, copy, hover without layout movement, narrow/high-DPI layouts and scroll behavior.
- Personal voice: Mac saves raw recording before model conversion, supports speech-word checking; Windows SaveVoiceAsync currently requires encoder download/extraction to save and does not expose word verification. Dataset and training flows remain separate gaps.
- Windows offline translation has no verified equivalent to Apple's downloaded-language workflow. A compatibility probe is not a working translator.
- Learning personalization/progress and model catalog/routing require feature-by-feature comparison, not visual-only claims.
- Reminder export from meeting checklist is not equivalent to Windows clipboard export.
- Real Windows 10/11 microphone/loopback, lengthy streams, accuracy, CPU/RAM and installer checks have no physical test host yet.

Windows remains Coming soon. No Windows installer publishing, release or PR merge has been performed or authorized by this UI/testing work.

Native follow-up: job 38144709535 (297b7a4) completed SUCCESS. Downloaded evidence at /Users/duynguyen/Documents/Codex/Windows UI Review 20261011-voice-hit-targets; viewed 1440-voice-default.png. Selection and install action are separate hit targets in one card, with no overlap validator failure. This job also covers 24px editor route insets, 20px conversation, meeting-specific insets and full-bleed notebook from 11f78e8. It predates the resizable sidebar 1dbdfc8; job 38144910026 is still in progress and remains its pending native proof.

## Saved recording inventory follow-up — 2026-10-11

Native jobs 38144910026, 38145704274, 38145931976 and 38146464281 completed successfully. Downloaded and viewed personal-voice-ready-management.png from 38146464281: controls remain inside advanced voice settings rather than a standalone personal voice page, unlike current SettingsDashboardView.swift. This remains an explicit layout/routing gap. Windows now saves raw recording without an encoder and supports original playback, rename, trash, model creation/removal and testing a different sentence. Speech-word verification is still missing.

Commit 7a07fc4 adds recording name filtering, empty-result safe selection, duration/date metadata and native UI fixtures for clearing/restoring filtered inventory. Local app+UiSmoke cross-build passed with two pre-existing CS4014 warnings; XAML resource validation passed. Native evidence for this newest commit remains pending. No actual Windows device validation or installer publication.

## Personal voice page routing — 2026-10-11

Commit 913638b creates PersonalVoiceLibraryView as a separate settings section immediately after voice settings. Voice selection and personal inventory share one VoiceSettingsViewModel. Advanced settings now link to the page instead of embedding all recording controls. System/about route uses named tab after the added section, preserving its destination. Native fixtures now render the actual personal page and verify shared inventory routing. Local final app+UiSmoke build passed, 0 errors, 2 pre-existing CS4014 warnings; resource validation passed. Native CI remains pending for this commit. Library currently uses selected recording detail rather than Mac per-profile cards; per-profile card layout and speech-word verification remain incomplete.

## Personal recording cards — 2026-10-11

Commit 334d5dc replaces selected-recording dropdown/detail with one card per filtered recording. Cards show name, date, duration, reference text and model status. Raw and ready model actions match current Mac card grouping. Card handlers snapshot the clicked profile ID into the shared VM before running guarded actions, avoiding stale selected-recording routing. Model state is loaded during inventory refresh, not disk I/O from rendering. Native fixture asserts two independent raw/ready states and empty filtered card inventory. App+UiSmoke build succeeded and resource validation passed; rendered native evidence pending. Stop playback is still a shared page action, model size and selected-voice badge remain missing, and word verification is not implemented.

## Native personal-page evidence and empty state — 2026-10-11

Job 38147398140 completed SUCCESS. Downloaded and viewed personal-voice-settings-route.png from that job; page order and routing match Mac but empty controls looked cluttered. Job 38147634047 (334d5dc) also completed SUCCESS, covering per-recording cards and raw/ready states; its screenshots have not yet been downloaded/viewed. Commit 53788ed adds current voice label with refresh across language preferences and per-card stop playback; native job 38147833058 still pending. Commit 171de8a matches Mac empty-library invitation and hides search until recordings exist. Local app+UiSmoke build and resource validation passed; latest native empty state remains pending. Full parity remains unproven.

## Recording word-check parity — 2026-10-11

Viewed personal-voice-ready-management.png from successful native job 38147634047; per-recording cards and raw/ready action groups visible. Commit ef1ef98 adds recorder Check words using already-downloaded Whisper base, vi language, explicit no-download initialization, 15-second cancellation token and cancellation/disposal cleanup. Recognition returns a separate transcript and applies ordered 85% reference-word LCS comparison with accent/punctuation folding like Mac. Samples and WAV buffers are cleared, raw recording and reference text unchanged. Local app+UiSmoke compile and AudioContractTests passed (accent/punctuation, missing-word, empty and reordered cases); resource validation passed. Actual Vietnamese recognition quality, timeout responsiveness of native model initialization and microphone remain unverified on a Windows device. Latest CI renders controls but does not run speech inference because test_models=false.

## Personal voice metadata caching — 2026-10-11

Commit 05700b8 adds saved-byte size (own audio, profile JSON and supported VieNeu profile) to card metadata. Card snapshots are loaded on inventory refresh; filtering no longer reads every recording model file and name-search uses cached card data. Voice preference state is refreshed separately when vi selection changes across language settings. Local app+UiSmoke build and AudioContractTests passed including raw saved-byte count. Current full parity still unproven; native checks for empty-library and word-check controls pending.

## Learning scheduling parity — 2026-10-11

Viewed personal-voice-settings-route.png from successful job 38148118049: empty invitation matches Mac and no blank picker/buttons. Job 38148383962 (word-check controls/contracts) also SUCCESS; actual speech inference remains untested. Commit c3c6ad4 aligns AdaptiveLessons.Next with current Mac plan: only due lessons, lowest success ratio first (unseen=0.5), oldest last attempt then stable ID. LastAttempt optional field preserves decoding prior progress and new attempts persist it. AI generation stops at 500 lessons before request like Mac. Added native fixture for weaker lessons prioritized over unseen/strong and due-date gating; local app+UiSmoke build passed, native newest proof pending. Notebook-to-lesson import still missing on Windows and remains explicit feature gap.

## Notebook learning import — 2026-10-11

Native job 38148619728 completed SUCCESS for size/cache card changes. Commit c8113e6 adds Notebook Học từ bản ghi using current learning language/goal, max 20 pairs, deduplication and 500 lesson storage cap, no network request. NotebookLearningPolicy mirrors root Mac: source/target metadata may be nil for legacy records; known languages must match learning source and Vietnamese target, translation source must match complete original when present. New meeting captions and snapshots preserve language and translation provenance. Native fixture rejects mismatched translations/languages and retains legacy pairs; local app+UiSmoke build and resource validation passed. Native rendered button/layout and import integration proof remains pending. Conversation metadata and full integration flow still need audit.

## Conversation notebook learning metadata — 2026-10-12

Job 38149147185 completed SUCCESS (notebook import/button/policy). Commit 3b23cfa adds clean original text and actual source/vi target metadata to projected conversation captions, keeping visible speaker labels. Import hashes and stores clean text, policy length/emptiness checks clean text. Native fixture checks source/target metadata, original message preservation and rejection in another language. Local cross-build could not start: temporary SDK 9.0.318 missing dotnet.runtimeconfig.json (exit131); not a source compile result. XAML resource validation passed. Newest build and native fixture verification pending in GitHub; no actual Windows host or installer release.

## Notebook learning integration fixture — 2026-10-12

Commit 7f94f92 makes LearningViewModel accept an isolated storage root while preserving its public parameterless constructor and production default path. Native fixture imports 30 clean conversation pairs, verifies cap20, persisted clean originals, refreshed current lesson, repeat import deduplication and wrong-language rejection. Resource validation passed. Local SDK remains unavailable; actual build/integration result for this newest commit pending in Windows CI. This is targeted proof of import behavior, not proof of full learning or app parity.

## Notebook lesson preview — 2026-10-12

Root Mac AdaptiveLearning.swift presents candidate pairs and requires explicit language/translation confirmation before import. Commit 8769195 adds preview modal for Windows notebook shortcut, scrollable max20 pairs, readable language name, explicit confirmation gating and snapshot of previewed pairs for import. Native fixture checks disabled before confirmation and enabled after, renders notebook-learning-preview.png. Resource validation passed; native compile/render result pending. Local temporary SDK still unavailable. Learning-page session picker entry remains missing versus root Mac; do not claim whole import UX parity from notebook shortcut.


## 2026-10-12 — Notebook picker evidence

Native Windows run 38194454149 (a247699) succeeded, including contract and WPF layout checks. Downloaded and visually inspected notebook-learning-preview.png: language dropdown, scrollable pair cards, confirmation switch, close/import buttons fit in 720×560. Run 38194619029 (bb45551) also succeeded; includes the Learning application card and picker selection-reset checks. Subsequent a4de708/214c4e4/4257388 builds remain pending at observation. No audio/hardware inference or full Mac parity claim. Latest topic accents still require screenshot review; native glyphs differ from SF Symbols.


## 2026-10-12 — Narrow-window visual audit

Viewed successful bb45551 render artifacts at 1200px: conversation, quick translation, storage. Header/navigation, conversation language/topic/delay controls, translation toolbar and storage row actions fit without visible overlap. This covers those captured states only. Storage fixture shows inventory item sizes while total is 0 because fixture injection bypasses production aggregation; do not use it as proof of live storage totals. a4de708 and 214c4e4 native jobs succeeded. 4257388 initial topic accent job succeeded, but glyph shapes were corrected in a30b332 to actual leaf/bird/cat/sun vectors and edge flowers. 99c843b adds all-seven-topic picker/binding checks and screenshot of application card after scrolling. Those latest jobs remain pending at observation; full UI, offline translation and real Win10/11 audio/installer parity still unproven.


## 2026-10-12 — Practice modal and reading library evidence

Native runs dfc99d2/38195960415, b3ac638/38196219524, 27de599/38196365384 and 925cd69/38196565085 completed success. Downloaded/viewed learning-conversation-practice.png and learning-conversation-practice-minimum.png: the original horizontal scroll was replaced by grouped wrapping controls; at 800×650 language/topic occupy first row, delay/help/translation second row, chat/input/actions remain visible. Shared-state modal closing test preserves messages and stops active practice. Library search UI disables empty/busy search, only shows suggestions-return after online results, matches 760×650 Mac sheet dimensions. 63c15eb adds explicit busy/cancel search-state assertions and no-horizontal-scroll gate; native run 38204679023 pending. Full parity is not achieved: actual Win10/11 audio, speech inference/performance, offline translation, reminder integration and comprehensive state-by-state comparison remain unproven.


## 2026-10-12 — Headings and remaining mascot behavior

Native job 38204836390/d984884 succeeded. Downloaded and viewed 1200-2.png and reading-library-preview.png: shared page heading does not displace toolbar; 760×650 reading preview retains query/language/source controls, scrollable text, part selector and import button. 38204679023/63c15eb succeeded including pending/canceled search action state and narrow practice scroll gate. Translation availability job 38205115402/3af6d65 remains live at observation. Current ChipChipMascotWindow ActivityChanged/ApplyActivity changes a cached static image for strolling; no taskbar motion or idle walk setting is implemented. This is a real parity gap, not a proven platform impossibility. Source has bounded reminder timer and hover animation, not a perpetual mascot render loop. Full completion remains unproven.

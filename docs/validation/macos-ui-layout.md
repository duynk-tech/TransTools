# macOS layout review

## Shared behavior

- `PopupPlacementResolver`: AppKit global coordinates; visible-screen margins, menu anchor, Finder candidates, least-overlap placement for persistent panels.
- `PopupPresentation`: one action window, retained controller/draft when hidden, screen-change recovery, dismissal callbacks for overlay/mini state.
- `TransToolsFlowLayout`: wraps toolbar groups without shrinking labels into vertical text.
- `TransToolsSettingsRow`: description/action columns become stacked at compact widths.
- Shared spacing: page 20, card 16, mini 12; current controls compact 28, regular 32, primary 36 (updated 2026-11-02).

## Inventory and changes

| Surface | Review / change |
| --- | --- |
| Main workspace | Utility sections separated from title/action row; reopening preserves manually resized window. |
| Meeting | Capture controls wrap; recognition and translation pipelines unchanged. |
| Notebook | Existing responsive split/header retained; note modal bounded to current screen. |
| Quick translation | Shorter user-facing title, wrapping header actions, 20pt page margin. |
| Text reader | Wrapping language/action and playback rows, readable labels, screen-bounded settings/library. |
| Learning | Consistent page margin; existing scrolling lesson containers retained. |
| Conversation | Existing bottom composer retained; topic/history sheets bounded to source screen. |
| Settings | Narrower flexible navigation; card margin 16; permission rows adapt. |
| Models | Wrapping catalog actions/filter tabs; nontechnical supporting copy. |
| Storage | Common aligned action column; stacked row fallback. |
| Voice recorder | Screen-bounded sheet, consistent page margin, Close label. |
| Mac utilities | Consistent page margins; menu content scrolls on shorter displays. |
| Annotation | Separate title/tool rows, wrapping footer actions, screen-aware editor position. |
| Video | Wrapping studio header/source ribbon; editor state preserved when switching windows. |
| Mini tools | Common 12pt insets, shared geometry clamp, retained draft on window switch. |
| Full subtitles | Wrapping toolbar; coordinated visibility and background assistant state. |
| Finder toolbar | Enabled vs actually visible tracked separately; Finder-only visibility, titlebar-safe placement, negative-origin display conversion. |
| Sticky notes / drop tray | Reuse user placement, clamp and avoid other panels on show. |
| About / confirmations | Existing native close/confirm semantics retained; shared controls pick up new sizing. |

## Validation

- 44 targeted tests passed before final integration (popup geometry, mini tools, Mac utilities).
- New geometry tests cover negative display origins, small-screen clamp, menu at right edge, Finder above/maximized fallback, and avoiding existing panels.
- Visual verification and final integration results are recorded below as they are completed.
- No Windows/website changes or release publishing in this work.

### Visual review (2026-10-27)

- Reviewed current-screen screenshots for Mac utilities, Quick Translate, Text Reader, Learning, Conversation, Model Store, Storage and annotation.
- Visual findings corrected: Finder action labels clipped, redundant Quick Translate title/header, long lesson choices limited to one line, standalone toolbar dividers becoming stray marks after wrapping.
- Final targeted test rerun: 44 passed, zero failures (`/tmp/transtools-layout-continue-tests.log`).
- Actual secondary-display disconnect, OS accessibility appearance settings and narrow-window resize require additional physical/UI verification; geometry coverage is automated, not evidence of physical multi-display testing.
- Verified final trial: Finder toolbar available independently after hiding main; returning to main hides the toolbar while retaining enabled state. Quick Translate now has one compact action row with no duplicate title.
- Accessibility audit found inactive dashboard tabs exposed controls; added `accessibilityHidden` alongside existing hit-testing and opacity switches.
- Release build passed after wrapping Finder actions and lesson choice cards. Final packaging rebuild includes accessibility fix.

# Edge note hover cards

Reference: user video `Remote Desktop Manager · MacMini.mp4` (local, 41.3 seconds), plus written interaction requirements.

Changes:
- Fixed 160pt expanded tab slots; preview expands horizontally to 220pt without reflowing siblings.
- Dock panel has one shared top anchor and right/left edge across collapsed and preview states.
- Shared hovered note ID decides which preview is active. Exit grace retains the card while crossing its body.
- Preview keeps the rotated title strip on its outer left for right docking; body shows title plus checklist/text.
- Click uses existing full editor (Aa, pin, TextEditor); seven color choices in the flyout, without changing stored colors.
- Scroll container provides access to notes on short displays; editor gets bottom clearance.

Verification:
- `swift build` passed.
- 10 selected geometry tests passed (StickyDockGeometryTests and PopupPlacementTests).
- Release build passed and installed in `/Applications/Trans Tools.app`; signature verified.
- Live UI: four edge tabs visible, selected note opens full editor with pin, text entry and seven colors; closing returns to the tab strip.
- Live inspection caught footer labels wrapping vertically; changed detach/close to compact icons with tooltips, final release rebuild passed (103 seconds), reinstalled and launched from Applications.
- Exact pointer-only switching between hover previews still needs manual verification; automation exposes click/drag but no pointer-move operation.

## Follow-up: reference fidelity

The supplied screenshot showed the legacy multi-note drawer, not the edge shelf. The primary Notes `show`/`toggle` entry now closes that drawer and presents the edge tabs. Hover selection uses a short, one-shot animation; preview and full editor retain the shared edge anchor. The existing detached-note windows remain available.

Re-ran the 10 selected geometry tests successfully after routing changes. Release installation and pointer-only preview switching require verification for this follow-up.

## Compact reference pass
- Startup presents the enabled edge shelf without opening the legacy list or dashboard.
- Edge inset 4pt, expanded tab 22×86pt, collapsed marks 5×10pt.
- One fixed-height workspace keeps tab rows stationary between preview/editor states; the tab strip is centred independently of card height.
- Preview remains 220×160pt. Hover delay is at least 220ms, expansion/contraction uses 260ms easing.
- Added centre/frame invariant test for opening the full editor.
- Compact pass: 11 selected tests passed, zero failures (`/tmp/notes-centered-final-tests.log`).
- Launch QA caught a persisted-preference reentrancy crash: notesEdgeEnabled.didSet called showHandle while MacUtilitiesManager.shared was still initializing. Guarded note preference observers during restoration; startup presentation runs after initialization. Rebuilding to verify the actual launch with persisted enabled=true.
- Fixed release installed and signature verified. Live launch succeeded with persisted notes enabled: the edge marks appeared automatically. Live expanded tabs are compact and vertically centred; click editor and close verified without editing data. Pointer-only hover switching is pending user confirmation (CUA has no pointer-move API).
- Follow-up hover audit: ignore stale exit events from an older tab, and guard delayed dwell callbacks against the current candidate. Clip rotated long titles to their strip. Aa now offers actual persisted font-size choices rather than an empty action.
- Hover refinement release build passed; installed, signature verified and launched successfully. Shelf startup still verified. Exact hover-switching remains unproven until pointer-only interaction is confirmed; do not claim full reference fidelity from geometry tests alone.

## Pointer verification limit
Live follow-up tried a context-click/escape on an expanded tab and a drag from blank shelf space into a tab. The former left the narrow tab visible; the latter did not produce a reliable hover traversal (the cursor remained at the start in the returned screenshot). A drag beginning on the tab opened the editor, which verifies click only. These results do not establish that pointer-only hover works or fails. The pending user question is the remaining verification gate; further cosmetic edits should wait for that result.

## User feedback: card too large / covers other tabs
The user confirmed that card size/placement and covering neighbouring tabs are still wrong. Next pass: compact preview height 128pt, centre it on its 86pt tab row, and layer neighbouring narrow tabs above the preview. Keep the full editor distinct. Remove simultaneous NSPanel frame animation so the host width and hit regions update together.

## Additional user feedback
- Startup now shows named tabs rather than compact marks. Collapsed marks changed from dot-like 5×10pt to rectangular 4×18pt.
- Removed automatic pinning on editor open/edit. Only the explicit pin button retains a card; outside-click monitors collapse unpinned notes while preserving the external click.
- Use a consistent opaque pastel for the editor/typing surface and strip, removing the tinted strip overlay.
- Preview 220×128pt is centred on its tab; other tab rows layer above it. The host frame updates synchronously, avoiding simultaneous host/content resize animations.
- Standalone geometry smoke passed for all four states, negative screen coordinates, 4pt edge inset and centred compact marks.
- Latest release built in 98.45s, installed and signature verified. Runtime utility/notes entry showed named compact tabs. Opening the editor for final visual verification hit a CUA 30s timeout; outside-click and uniform editor colour remain unverified on this release. AXPress-style actions are not sufficient evidence for physical outside-mouse-event handling.

# Reel text, interactions and music validation

## Implementation
- Correct shared TextKit bitmap CTM and subtract the fitted usedRect origin for centred/trailing glyphs and wrapped background lines.
- Preview caches include the actual render width; preview/export share rotated bounding-box clamping and centre calculation.
- Canvas drag uses named canvas coordinates; rotation uses pointer angle, scale uses radius, both anchored at gesture start. Draft changes commit as one undo; Escape cancels without committing later drag events.
- Inspector starts at 340pt and can resize 300–440pt. Text-add grids adapt, alignment/background controls have separate rows, template/font grids adapt and ordinary studio buttons use 32pt height.
- CC0 library uses three individually verified source recordings; SHA-256/byte count validation, atomic cache writes and project-owned audio with provenance sidecars. Reel and regular Video Studio share the picker. Preview stops before video playback.

## Automated verification
`TRANS_TOOLS_TEST_MUSIC_NETWORK=1 swift test ... --filter 'ReelTests|ReelInteractionTests|StudioMusicNetworkTests'`: 19 tests passed, zero failures.

Tests cover upright glyph orientation, Vietnamese and emoji raster fixtures at 0/±45/±90/180 degrees, rotated edges, pointer angle wrap, radial scaling, one-step undo/cancel, old projects, real H.264/AAC MP4 export, exact timestamp preview/export pixel comparison, all three source downloads, cached reuse, duration, and project audio/provenance surviving cache removal.

Evidence files (local):
- `/tmp/reel-final-validation.log`
- `/tmp/trans-tools-reel-qa/text-0.png` and rotated fixtures
- `/tmp/trans-tools-reel-qa/preview-reference.png`
- `/tmp/trans-tools-reel-qa/export-frame.png`
- `/tmp/trans-tools-reel-qa/text-preview-export.mp4`

Initial export test fixture crashed on a missing pixel-buffer pool; its helper now allocates a checked standalone buffer if needed. A first parity comparison selected a nearby video frame during exit fade; the test now requests an exact timestamp and compares encoded sRGB pixels plus a separate glyph mask.

Release build and live inspector/music checks completed (details below).

## Live trial
- Release build completed in 167.30s and was launched from the build bundle.
- Captured live inspector views at 300, 340 and 440pt. Add controls switch between two/three columns; font/template layouts stay readable. Narrow horizontal callout chips remain deliberately scrollable.
- The trial reports that it cannot open source `IMG_4520.jpeg`; it was only inspected, not repaired or replaced. Follow-up filesystem checks confirm that the six files exist, but reads are denied in the validation environment, so this is an access limitation rather than evidence of missing files. Independent generated sources were used for render/export verification.
- Shared music sheet opened, all three records/source links were visible in AX. Emotional Piano downloaded and played; Stop and search `piano` worked, with the cached record offered as “Thêm vào video”. No music was added to the existing user project.
- Live QA caught a light sheet background inheriting light-on-dark foreground. Explicit matching studio background/foreground and presentation background added for the final build.
- Gesture teardown now cancels and releases the draft session so leaving/reopening the canvas cannot leave a cancelled gesture stuck.

## Final build and installation
- Final release build completed successfully; log: `/tmp/reel-studio-final-release.log`.
- Reopened the final build and visually confirmed the music sheet now has matching dark background/foreground, readable source/license labels, and all three tracks visible without clipped actions.
- The generated MP4 fixture imported successfully into Reel. Existing user photo sources were not modified.
- Quit the trial, copied the final bundle to `/Applications/Trans Tools.app`, and verified its signature with `codesign --verify --deep --strict` (exit 0).
- Launched the installed Applications bundle successfully; the note dock and application menu appeared.
- No GitHub release, Windows changes, or website deployment in this task.

Remaining manual coverage: extended pointer-gesture feel across multiple displays and cancellation during an actively slow download were not exhaustively exercised in live UI. Geometry, cancellation state, cache integrity, project-owned audio, and export rendering are covered by automated tests.

## Follow-up: shared imported music and control sizing
- Music sheet buttons now use the shared 32pt StudioToolbarButtonStyle; sheet width 720pt preserves space for titles and actions.
- “Nhạc của tôi” lists locally imported music alongside the curated catalogue, with import, preview and reuse in both editors.
- Imports are copied to Application Support/TransTools/StudioMusic, indexed atomically, and deduplicated by SHA-256. Each project still owns a separate copy.
- Both existing editor import flows register files in the shared library. Curated downloads retain their verified provenance.
- Targeted tests: 7 executed, 1 network-only test skipped, 0 failures outside the graphics sandbox. Includes import persistence, deduplication and independence from the original file. The first sandboxed graphics fixture could not allocate its CGImage; rerun outside sandbox passed.
- Follow-up release build succeeded; installed to `/Applications/Trans Tools.app`, codesign verification passed, and installed app launched. Final sheet visual inspection was interrupted by concurrent user interaction; no claim of final screenshot verification for this follow-up.

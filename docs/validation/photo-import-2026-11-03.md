# Photo import investigation — 2026-11-03

Observed installed Reel with six imported JPEG photos: all focus-analysis indicators remained active and thumbnails were absent. Read-only process sample `/tmp/photo-hang-sample.txt` found multiple Swift cooperative workers blocked in `ReelVisionIntelligence.analyze(clip:)`, inside Vision's synchronous `dispatchGroupWait`. Main UI run loop remained responsive. Source inspected with `file` is a valid 4032×3024 JPEG; no source data changed.

Fix: suspend analysis callers with a continuation while a dedicated serial Dispatch queue performs synchronous Vision inference. This bounds inference concurrency and leaves cooperative workers available for thumbnails and preview. Six-source synthetic regression extends the existing real-Vision test.

Also move Finder photo-library import decode/persistence off MainActor, show progress/error, and replace full-resolution PNG encode/decode used for thumbnail resizing with direct bounded CGContext drawing. Full-resolution originals remain persisted. Background-import regression covers original size, thumbnail size, imported metadata and missing file.

7 ScreenshotLibraryTests passed, including background Finder/Photos data imports, corrupt data and missing source. Actual Vision synthetic six-clip regression passed in 0.497 seconds. Final release build passed (145 seconds), strict deep code-sign verification passed using system trust access. Installation and installed-app verification pending. App quit was blocked by automatic approval review because current unsaved state could not be confirmed; awaiting user save/restart confirmation.

User confirmed all work saved and restart authorized. Installed using ditto into `/Applications/Trans Tools.app`; strict deep signature verification passed. Opened installed app through native UI, imported `/tmp/reel-story-fixtures/scene-0.png` via Finder picker; editor displayed `scene-0`, `Đã lưu 360 × 640 px`, image canvas and enabled editing tools. No indefinite import indicator observed for this synthetic PNG. Large real Photos/iCloud batch remains user validation.

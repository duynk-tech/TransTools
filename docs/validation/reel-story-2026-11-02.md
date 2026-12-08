# Reel story drafts — 2026-11-02

## Implementation

- Creative brief adds `allowReordering`, default false with backward-compatible decoding. Director planning and final preference constraints enforce the choice.
- Apple structured shots include a source start and a short reason based on supplied analysis. Invalid timing/coordinates, substituted paths and missing resources are rejected before presentation.
- `storyReview` is optional project metadata: opening/body/closing, actual used/omitted IDs, reasons and warnings. Rules fallback labels are positional explanations, not claims of semantic understanding.
- Draft preview displays the review, supports rebuild, discard, apply and preview retry. Existing revision/generation guards and single-step Undo remain in use.
- Selected music and voice tracks are preserved. With explicit preservation of original audio, the complete selected video range and speed are retained; incompatible music lengths produce an actionable error instead of trimming speech or looping sources.
- Analysis cache keys include source version and selected range/speed. Bounded LRU (64 clips/32 audio analyses) replaces wholesale eviction at 48 clips.
- Build/export reject overlapping foreground operations. Canceling a build clears its processing state so a new build can start.

## Measured long test

Synthetic fixture: 50 distinct small solid-color PNG files, 6 seconds each, 9:16 output,
300 seconds total. This is not representative of 4K camera media or effects-heavy timelines.

- Actual MP4 export: 42.786 seconds.
- Continuous AVPlayer playback: 300.554 seconds; 299 sampled decoded frames.
- Seeks to 240/12/180/60 seconds passed a 100ms tolerance.
- 55 process samples during playback: RSS 61.6–78.1MB, final 61.7MB; mean sampled CPU 2.2%.
- RSS sampling does not measure GPU allocations and is not an editor drag-latency benchmark.
- Log: `/tmp/reel-story-long-qa.log`; samples: `/tmp/reel-story-process.csv`.
- MP4: `/var/folders/lb/zftphb8n43l6xr134lwpvq840000gn/T/reel-story-long-qa/fifty-sources-300s.mp4`.

## Three short synthetic fixtures

Separate data in `/tmp/reel-story-fixtures`, with no edits to user projects:

- `travel-photos.mp4`: three colored reference images, 7.8 seconds. Tests ordering and export, not real travel storytelling quality.
- `spoken-vlog.mp4`: locally synthesized English narration in a video, about 10.17 seconds. Full source range retained; measured audio onset delta 0.0099375 seconds.
- `mixed-audio.mp4`: images with selected audio, 10.1 seconds. Audio selection preserved.
- Corresponding JSON drafts retained for inspection. Fixture exports check duration within 100ms; existing overlay preview/export comparisons remain part of the regression suite.

## Limits

Final regression: 70 tests, 1 long-test skip (run separately above), zero failures.
Real Apple Intelligence opt-in test passed: 3 planned scenes in 9.644 seconds with
nonempty reasons and valid numeric source starts. This checks the structured interface
on synthetic descriptions; it does not certify subjective creative quality.
Log: `/tmp/reel-story-verified-tests.log`.

Release build completed in 148.69 seconds; strict deep signature verification passed.
Installed and opened `/Applications/Trans Tools.app`; executable matches build SHA-256
`e20961e30789a87278ccd84b17c8e13858b6628229e9185931a7460b1331b010`.
The Reel library opened after installation. Interactive import/draft inspection could not
be completed because UI state changed during the file-picker workflow; no user project
was edited. Fixture previews and MP4s were validated through the native test harness.

Real-world narrative quality across camera footage, automatic word-boundary edits,
and interactive 50-source editor dragging still require dedicated validation. Speech safety
currently conservatively retains the whole selected video, rather than asserting word-boundary detection.
No external AI service, generative image-to-video, Windows, website or GitHub release changes.

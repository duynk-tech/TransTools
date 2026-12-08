# Vlog Studio implementation and validation — 2026-10-31

## Behaviour
- Schema v2 adds overlay/collage tracks and independent audio layers (music/voiceover), preserving source files. Legacy implicit music looping is retained only when decoding old files; newly selected music does not loop by default.
- Shared composition/rendering now handles concurrent video/photo layers, viewport crop/placement, anchored collage transitions, selected source audio ranges, timeline offsets, mute, fades and ducking envelopes.
- Smart direction creates a separate, playable draft. Apply is one Undo step; cancellation and revision checks reject late/stale results. Imports do not start AI automatically.
- Apple Intelligence uses structured order/shot suggestions where available (text on macOS 26+, visual attachments on 27+); Vision/audio rules remain a labelled local fallback. No cloud AI calls.
- Draft validation checks media access, identity, source duration, crop/zoom, and available material; selected audio determines duration. Beat/speech boundaries refine scene timing without changing speech speed.
- Related-photo drafts can make a two-image collage; manual tools support two/three-image groups and ungrouping. Sources remain individually editable.
- Timeline includes overlays, text, music and voiceover, with drag/trim, split/duplicate/delete, locks, mute and snapping. Drag operations defer composition rebuild/save until release and form one Undo; Escape restores the baseline.
- Canvas overlay placement/resize updates thread-safe render placement overrides, rather than rebuilding the full composition on each pointer event.
- Source waveform selection supports dragging both endpoints and sliding the selected range; audition uses the selected source range independently of the video length. Music recommendations open a filtered library, never download or replace music automatically.
- Media shelf can collapse; inspector remains 300–440pt and timeline height can be dragged. Shared Studio button sizing remains 32pt.

## Performance safeguards
- Preview uses cached 720p proxies for large videos, generated in background with original-source fallback. Export always uses originals. Proxy cache prunes unused derived files above a 2GB budget, retaining active files.
- Preview construction reads cached speech findings; speech recognition is background work and uses only authorised, installed language assets. A selected PCM snippet avoids transcribing the whole source video.
- Thumbnail/reframe work is limited to three concurrent tasks, source reframe sampling to 120 positions, scene sampling to 12 frames, insight caches to 48 clips/32 audio entries.
- Audio waveform extraction streams PCM and retains only 600 peaks. Draft export uses one shared transformation pipeline with interactive preview.

## Verification
Earlier test runs passed 29 selected tests (one opt-in network check skipped). This covered legacy decode, timing, text orientation, MP4 parity, audio selection/offset/mute, collage geometry/round-trip, transactional Undo/cancel, stale AI results and a 50-source/300-second composition.

A synthetic 50-photo five-minute timeline built its composition in approximately 0.026s; this is a composition-construction measurement, **not** a five-minute playback/CPU/RAM acceptance test.

Final proxy tests, live UI review, release build and installation are pending. Do not treat this document as proof that extended real-media performance or all requested live interaction scenarios have passed.

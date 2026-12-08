# Quay demo — validation in progress

Implementation: native ScreenCaptureKit capture, independent microphone track, cursor event sidecar, AVFoundation/Core Image preview and MP4 export. No FFmpeg dependency in the feature.

Verified so far:
- Nine unit/integration tests passed with GPU/VideoToolbox access, including H.264 export, AAC stereo 48 kHz, trim duration, decoded output frame and canceled export cleanup.
- Mascot action opens recording setup; both audio options default off.
- Edge synthetic-page window capture starts; pointer samples and click are recorded; mascot is hidden.

Issues found during real capture, not yet signed off:
- Initial recording stopped after approximately 48 seconds with a movie header error. Disabled H.264 frame reordering and added per-project diagnostic information. Second live capture passed the initial failure point and pause/resume; long capture still in progress.
- SwiftUI VideoPlayer crashed while opening editor on the validation machine. Replaced with native AVPlayerView; opening recovered source verified in trial build.

Outstanding acceptance gates:
- Edge and native app capture >=5 minutes, pause/resume and window resize.
- System audio, microphone and mixed audio, device removal, A/V drift <=100 ms.
- Preview/export matching, cursor count, overlay exclusion.
- Permission denial, source closure, disk-full behavior, canceled export and recovery.
- CPU/RSS/frame-drop comparison at same source settings.
- Install only after live capture/editor checks. Do not publish release yet.

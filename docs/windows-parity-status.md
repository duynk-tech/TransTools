# Windows parity implementation — 2026-10-05

This is a development build, not a statement that Windows matches the complete macOS application. Do not publish it as a fully verified Windows release yet.

## Implemented in this working tree

- Bounded 60-second microphone input for conversations, local Whisper transcription for review before sending, and exclusion of overlapping meeting capture.
- Real conversation requests through the selected provider and model, topic/custom prompt, persistent sessions, create/save/delete, Vietnamese replies and optional translation.
- Provider model catalogs fetched with the configured key, Gemini/Claude pagination, explicit selection and active-provider persistence.
- Separate recognition and translation queues, bounded audio backlog, final audio drain, frozen per-session language/provider settings, sentence length limits and CJK punctuation handling.
- Persistent managed resampling to 16 kHz mono, rather than creating a Media Foundation resampler for each capture packet.
- Floating captions keep a matched original/translation pair and provide scrolling instead of silently truncating sentences.
- Native ONNX Supertonic 3 inference, verified model downloads, idle model eviction, serialized playback, language-specific voice preferences shared by quick translation, chat, vocabulary and text reading.
- Text reading and incremental WAV export for Supertonic/VieNeu; MP3 export for Edge. Basic voices do not expose audio export. VieNeu currently uses its original speaking rate.
- English alphabet, Japanese Kana groups, Chinese Pinyin guides, Korean basic letters; offline recording import validates every audio checksum. No system TTS substitution for basic pronunciation.
- Mint framed learning board with writing canvas, navigation, scrollable tips and restoration of the main window on close.
- Flashcard deletion, language filtering and actual SRS schedules (Again/Hard/Good/Easy) matching macOS. Review schedules and daily progress save atomically, with migration preserving the old vocabulary file.
- Today overview, 4 curated daily sentences, 20 starter words and 7 communication scenarios mirrored from the macOS source. Content sync fails if the source structure changes.
- Caption presentation keeps original/translation pairs, bounded display backlog and readable hold times; stopping drains without waiting through every display delay.
- Background storage-size scanning and cache recycling.
- Windows packaging fixes include required native runtimes and per-user installation.

## Validation performed on the development host

- WPF cross-compilation for Windows x64: zero warnings/errors for the current implementation. This verifies compilation, not native UI behavior.
- Update manifest tests reject untrusted asset hosts, invalid checksum/size and malformed versions.
- Executed managed audio contract checks for WAV format/duration, voice language routing and packetized resampling.
- Executed actual Supertonic ONNX inference using the existing verified model: Vietnamese, English, Japanese, Korean produce finite nonempty audio. Listening/linguistic accuracy is not established by these checks.

## Remaining parity work and release gates

- VieNeu C# + ONNX inference, optional installation and single-engine memory ownership are implemented. The pinned native phonemizer DLL is built by Windows packaging; its Windows execution still requires validation. Vietnamese inference and tokenizer fixtures passed on the development host using the existing native phonemizer.
- Apple Translation has no Windows native equivalent here; current Windows providers are Google and configured cloud AI. Do not advertise fully local Windows translation.
- Microsoft Edge's local Translator API is being evaluated using a separate WebView2 compatibility probe. Its English–Vietnamese availability and offline behavior are not yet verified; see [investigation and test steps](windows-microsoft-local-translation.md). The probe is not a production provider.
- Global selected-text hotkeys and OCR region selection are implemented but need native Windows verification. Full mascot animation/dock behavior remains parity work. Break reminders, microphone conversation input, update checks and checksum-verified installer downloads are implemented; their native Windows lifecycle requires testing.
- Per-category storage inventory/removal now separates models, recordings, temporary files, credentials and personal data. Credentials and personal data cannot be removed through cache cleanup. Native recycle-bin behavior still needs Windows verification.
- Offline recordings require a verified imported catalog; missing sounds clearly report unavailable. Third-party recordings are not redistributed in the installer.
- Windows 10 and Windows 11 native tests: clean install/uninstall/update, WPF sizing/high DPI/multiple monitors, microphone and WASAPI loopback, missing voices, network interruption, cancellation, model install/remove, audio export/playback, sleep/resume and a multi-hour meeting with CPU/RAM tracking.

These remaining items must not be hidden by changing release wording to “complete.”

## Current completion target

macOS remains the functional baseline. Shipping Windows parity requires a suitable offline translation backend, the remaining learning/review tools and complete mascot interactions, plus native regression testing on Windows 10/11. Existing partial Windows releases do not satisfy this target. No new production release has been published from these changes.

## Verification after learning/caption changes

- Current Windows cross-build succeeds without warnings/errors.
- Real Supertonic inference (4 languages) and VieNeu inference/tokenizer fixtures pass on the development host.
- Learning tests cover review intervals, preserving the original item before saving, daily streak gaps, legacy migration, atomic progress persistence and refusal to silently replace corrupt data.
- Catalog tests verify the mirrored 4 daily sentences, 20 starter words and 7 scenarios cover all 4 learning languages.
- Caption timing tests cover short minimum holds, a maximum hold and extra bilingual reading time. Native pacing/overlay behavior still requires Windows testing.

## Scope update — 2026-10-05

Automatic speaker separation has been removed at the user’s request on both platforms. It is no longer a parity or release requirement. Offline translation and native Windows 10/11 validation remain required.

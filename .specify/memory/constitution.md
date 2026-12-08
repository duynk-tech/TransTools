<!--
Sync Impact Report
- Version change: (unversioned template) → 1.0.0
- Modified principles: all five template placeholders replaced (initial adoption)
  - [PRINCIPLE_1_NAME] → I. Privacy & Local-First
  - [PRINCIPLE_2_NAME] → II. Native, Resource-Bounded macOS Apps
  - [PRINCIPLE_3_NAME] → III. Verified Behavior
  - [PRINCIPLE_4_NAME] → IV. Graceful Degradation & Data Safety
  - [PRINCIPLE_5_NAME] → V. Shared Core & Platform Parity
- Added sections: Technology & Platform Constraints; Development Workflow & Quality Gates
- Removed sections: none
- Deferred TODOs: none
- Note: this report is review scratch; remove it before committing the constitution.
-->

# TransTools Constitution

This constitution governs every product built from this repository's Swift package
(TransTools, MacTools, ShopeeHunt, and their shared targets) and the Windows port under
`windows/`.

## Core Principles

### I. Privacy & Local-First

- Features MUST offer a Local (on-device) path wherever a capable local engine exists
  (Apple Speech, Apple Translate, Apple Vision, local TTS models), and the Local path
  MUST work offline once its models are installed.
- User content (audio, transcripts, notes, images, text) MUST be sent to an online
  service only when the user has selected that provider; the UI MUST make clear when a
  feature is online.
- API keys MUST be stored encrypted on the device (CryptoKit AES-GCM) and MUST NOT appear
  in logs, crash output, exported files, the website, or the git repository.
- New network destinations, telemetry, or data collection MUST be documented in the
  README privacy section before release.

Rationale: users record meetings and private study material; trust depends on knowing
exactly what leaves the Mac.

### II. Native, Resource-Bounded macOS Apps

- The minimum supported OS is macOS 14. APIs that need a newer OS (for example Apple
  Translate on macOS 15) MUST be behind availability checks with a working fallback or a
  clear "not available" state.
- Apple Silicon is the primary target; Local TTS and model inference MUST be validated
  there before release.
- Long-running features (live subtitles, mascot, meeting capture) MUST bound memory and
  CPU: caches have size limits, models unload when unused, and windows release their
  resources when closed.
- A change that touches audio capture, rendering loops, or model loading MUST include a
  before/after measurement (for example `scripts/measure-macos-cpu.py`) in its validation
  notes.

Rationale: the apps run beside video calls and other work for hours; they must not slow
the user's Mac down.

### III. Verified Behavior

- Non-UI logic (pacing, text reconciliation, audio policy, update manifests, model
  routing, storage) MUST live in testable code and be covered by tests in `Tests/` or the
  `scripts/test-*` suites.
- Every bug fix MUST add or update a test that fails without the fix, unless the defect
  is purely visual; visual fixes MUST be checked with a screenshot or a running build.
- A change is done only when `swift build` and the relevant tests pass and the affected
  app has been launched via `scripts/build-app.sh` (or the matching build script).
- Validation reports MUST state what was verified and what was not; unverified behavior
  MUST NOT be described as working.

Rationale: speech, translation and TTS pipelines fail in subtle ways that only tests and
real runs catch.

### IV. Graceful Degradation & Data Safety

- Missing network, invalid keys, exhausted quotas, or missing models MUST NOT crash the
  app or block unrelated features; each MUST surface a clear, actionable message.
- Voice and translation features MUST keep a fallback (for example basic or Edge voices)
  when the preferred engine is unavailable.
- User data (Notebook, vocabulary, conversations, saved settings, API keys) MUST survive
  updates, cache cleanup, and model removal. Cleanup MUST move files to the Trash rather
  than delete them permanently, and MUST never touch user data unless the user chose it.
- Persisted formats MUST stay backward compatible, or ship a migration that preserves
  existing data.

Rationale: losing a user's notes or saved study progress is worse than any missing
feature.

### V. Shared Core & Platform Parity

- Logic used by more than one app MUST live in a shared target (`SharedCore`,
  `LocalSpeechBackend`, `ShopeeCore`) rather than be copied between targets.
- Formats shared with the Windows port and the website (update manifest, release feed,
  model catalog) MUST be changed in all consumers in the same change, or versioned so
  older clients keep working.
- Each feature spec MUST state which platforms it covers; gaps in Windows parity MUST be
  recorded in `docs/` rather than left implicit.
- Prefer the simplest design that meets the spec; new dependencies, targets, or
  abstractions MUST be justified in the plan.

Rationale: three apps and two platforms share one codebase; duplication and silent drift
are the main sources of regressions.

## Technology & Platform Constraints

- Language and build: Swift 5.9+ Swift Package Manager (`Package.swift`), SwiftUI/AppKit
  for macOS UI; ONNX Runtime (pinned exact version) for local models. The Windows port is
  a separate .NET solution under `windows/`.
- Dependency versions MUST be pinned; upgrading one is its own reviewed change.
- User-facing copy is Vietnamese-first; new strings MUST be reviewed for Vietnamese
  wording, and learning features MUST respect the target language's script and
  pronunciation references (see `docs/letter-pronunciation.md`).
- Downloaded models and caches MUST be stored in the app's managed storage locations so
  the Storage & Data screen can show, open, and remove them.
- Builds are currently ad hoc signed; any feature that needs entitlements or notarization
  MUST call this out in its plan.

## Development Workflow & Quality Gates

- Feature work follows Spec Kit: `/speckit-specify` → `/speckit-plan` → `/speckit-tasks`
  → `/speckit-implement`. Each plan MUST include a Constitution Check against the five
  principles above.
- Design notes and validation reports belong in `docs/`, dated (`YYYY-MM-DD`) when they
  record a point-in-time review.
- Releases are cut only by pushing a version tag, which runs `.github/workflows/release.yml`
  to build ZIP/DMG/SHA256 and update the release feed. Pushing website content MUST NOT be
  treated as a release.
- Before tagging: version numbers in `Info.plist` and release notes MUST match, the
  release build MUST be launched once, and the update manifest tests MUST pass.
- Secrets (`.env.local`, provider keys, Vercel tokens) MUST NOT be committed; CI reads
  them from repository secrets only.

## Governance

- This constitution supersedes other practice documents in the repository when they
  conflict. Runtime guidance for agents lives in the Spec Kit skills under
  `.claude/skills/` and in `docs/`.
- Amendments are made with `/speckit-constitution`, recorded in the Sync Impact Report,
  and committed as their own change with a message describing the bump.
- Versioning follows semantic versioning: MAJOR for removing or redefining a principle,
  MINOR for adding a principle or section or materially expanding guidance, PATCH for
  clarifications and wording.
- Every plan and code review MUST check compliance with these principles. A deliberate
  exception MUST be written into the plan's Complexity Tracking with its reason and the
  simpler alternative that was rejected.
- Compliance is reviewed at each release; recurring exceptions are a signal to amend the
  constitution rather than ignore it.

**Version**: 1.0.0 | **Ratified**: 2026-12-07 | **Last Amended**: 2026-12-07

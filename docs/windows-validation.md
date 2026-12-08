# Windows 10/11 validation

Status: prepared, not yet executed on a Windows machine. Cross-builds and tests on the development host do not certify Windows audio or UI behavior.

## Automated contracts

The Windows build workflow runs the contract suite before packaging and uploads its text and JSON evidence. Default CI does not download optional voice models; skipped inference checks are recorded explicitly.

For full voice validation, use PowerShell 7 from the repository root:

```powershell
./windows/scripts/build-native-phonemizer.ps1
./windows/scripts/test-windows-contracts.ps1 -RequireModels `
  -SupertonicModel 'C:\models\supertonic' -VieNeuModel 'C:\models\vieneu'
```

Use model directories installed by the application, retaining their verified manifest and original directory structure. The strict command fails if either inference test is skipped. It checks actual output for duration, silence and non-finite samples; it does not prove pronunciation quality. Listen to exported audio separately.

## Interactive acceptance matrix

Run each row on Windows 10 and Windows 11. Record OS build, application version, steps, expected/actual results and evidence. Mark unavailable features as blocked, never passed.

| Area | Required checks |
| --- | --- |
| Installation | Clean per-user install, portable start, update, uninstall; preserve personal data and leave one application entry. |
| Display | 100%, 150%, 200% scaling; two monitors; move overlays across monitors; keyboard focus and right-aligned toggles. |
| Meeting | Microphone and loopback separately; source/target languages; long speech, silence, punctuation and rapid turns; retained full transcript after stopping. |
| Subtitles | Matched source/translation, readable holds, bounded queue, long sentence splitting, overlay while main window is hidden. |
| Offline translation | Disconnect network and translate using installed local models. Pending integration; cloud providers do not satisfy this check. |
| Voices | Supertonic in all supported languages; optional VieNeu Vietnamese; cancellation, repeated language switches, export and playback. |
| Model lifecycle | Interrupted download, invalid checksum, insufficient disk space, install/remove/reinstall, engine unload and no Python dependency for native voices. |
| Conversation | Create/save/reopen/delete, topic and custom prompt, microphone preview, Vietnamese translation visibility. |
| Learning | Language selection, trusted recordings available/missing, review intervals and persistence, board drag, full guidance text. |
| OCR/hotkeys | Selected text from several apps, empty selection, capture rectangle on both monitors, copy/translate. |
| Failure recovery | Network loss, audio device removal, sleep/resume, close during inference/download, corrupt saved data. |
| Storage | Inventory sizes, empty legacy groups hidden, safe cache cleanup, personal data and credentials preserved. |

## Long-running evidence

```powershell
./windows/scripts/test-windows-smoke.ps1 `
  -AppPath 'C:\path\TransTools.exe' -Minutes 180
```

The script leaves the app open and writes environment metadata, five-second CPU/RAM/handle/thread samples and a summary. Perform the meeting and voice-switching checks while recording. CPU is expressed as a percentage of total machine capacity. Compare idle, meeting, inference and post-stop periods on the same hardware. Inspect memory and handle growth rather than relying on a single sample. This recorder does not automatically pass functional acceptance.


## Process performance measurement

Start the app and choose the scenario manually. Use `windows/scripts/measure-process.ps1 -TargetProcessId <PID> -DurationSeconds 120 -OutputPath <CSV>` separately for idle hidden mascot, visible automatic mascot, idle strolling, active microphone meeting, loopback meeting and text reading. The observer does not start or stop audio or change app settings. CSV includes one-core CPU percent (comparable to macOS Activity Monitor convention), whole-machine CPU percent, working/private memory, handles and thread count. Record Windows version, CPU, monitor/DPI setup, app commit and scenario alongside samples. Extend meeting runs to hours; stable screenshots and short CPU samples do not establish long-run stream accuracy or memory stability.

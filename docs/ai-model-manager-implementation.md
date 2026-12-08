# AI Model Manager — implementation status, 2026-10-06

This is an incremental integration, not a claim that all phases in the requested specification are complete. Existing TTS engines, voice recordings and model locations remain compatible.

## Implemented

- `ModelRegistry.swift`: trusted descriptors separate model, engine, runtime, source, artifact and capability. Uses exact existing Supertonic/VieNeu manifests; no fabricated sizes, URLs or cloning capabilities. Sources include pinned Hugging Face files, HTTPS and bundled resources. Hardware reports CPU, architecture, RAM, OS and Metal; Neural Engine remains unknown.
- `ModelManager.swift`: adapter composition for Supertonic and VieNeu, filesystem-derived inventory, operation state, per-language defaults, installed-model routing API, dependency-ordered pack installation, cancellation, Trash removal and sequential TTS comparison. Test output reports actual generation seconds, audio duration and RTF, not invented CPU/RAM readings.
- `ModelDownloadManager.swift`: actor, duplicate file-operation protection, throttled progress, HTTPS-only redirects, manifest size/SHA-256, symlink/path rejection, disk capacity preflight and atomic replacement. Resume data is retained when URLSession supplies it; valid completed files are reused. If a server cannot resume, that file starts again. Application restart recovery relies on saved resume data and verified files, not a saved “installed” flag.
- `ModelStoreView.swift`: Cài đặt → Mô hình AI, model/voice tabs, recommendation/category/installed filters, source-derived download/installed sizes, details, install/pause/resume/cancel/remove/default actions and test interface. Supertonic license is shown before a new installation or a pack needing it.
- `PronunciationAnalysis.swift`: Shadow Me analysis contract only. No analyzer, score or enabled Shadow Me UI is fabricated.
- Existing `ProsodyProcessing` and structured `ProsodyResult` remain the independent context layer; no extra emotion capability is promised for VieNeu.
- Existing personal-voice library is reused inside Mô hình AI → Giọng của tôi. Original recordings remain separate from derived VieNeu profiles.

## Storage

All data remains in Application Support/TransTools:

```
Models/TTS/                     existing Supertonic version directories + atomic current.json
Models/Downloads/               resumable network data and verification staging
ExternalTTS/Models/vieneu/      existing native VieNeu files + native-installed.json
PersonalVoices/<UUID>/          original recording + metadata
PersonalVoices/<UUID>/Models/   derived voice profiles
PersonalVoices/Runtime/         shared speaker encoder
```

The legacy `ExternalTTS` path is intentionally retained; migrating it while an installed engine or voice profile still references it would break existing users. A future versioned migration should move all engines under Models before removing compatibility readers. No Python environment is introduced by this work. Qwen remains in the old advanced settings, outside the native catalog.

## Supported and remaining work

| Component | Current status |
| --- | --- |
| Supertonic 3 | Real native ONNX adapter and trusted artifacts; Vietnamese/English/Japanese/Korean |
| VieNeu v3 Turbo | Real native ONNX adapter; Vietnamese; 192-dimensional reference voice profile |
| Kokoro Vietnamese | Not enabled: verified upstream ONNX contract, but native `vig2p` integration and safe converted voicepacks are not implemented or validated |
| STT / translation / LLM catalog | Categories exist; no downloadable adapters are registered yet |
| Language packs | A speech-only Vietnamese pack; not presented as complete STT/translation resources |
| Smart routing | `bestModel` API filters installed files, language, default, offline and cloning. Existing feature routing is not yet migrated to this API. Quality/speed ranking and configurable fallback are unfinished |
| Remote updates | Catalog stays pinned to app-tested manifests. Remote version discovery/update UI are unfinished |
| Training data / CUDA training | Not implemented by this change. Upstream VieNeu trainer requires CUDA; merged PyTorch output cannot be consumed by the currently bundled ONNX graphs |
| Vietnamese normalization | Existing speech normalization retained; dedicated reusable dates/numbers/G2P pipeline is unfinished |
| Playground | Sequential generation + RTF; CPU/memory sampling, per-voice picker and inference cancellation are unfinished |
| Lifecycle | Existing ONNX sessions release before changing engines; unified runtime leases across all old feature entry points remain unfinished |

Kokoro source verified at `iamdinhthuan/Kokoro-Vietnamese`, commit `a249afe5555aec6c435165c2f61ec0f71284812f`: `onnx_cli.py` expects `input_ids:int64[1,N]`, `ref_s:float32[1,256]`, scalar speed, outputs waveform/duration at 24kHz. It loads `.pt` voicepacks with PyTorch and calls `vig2p.phonemize_text`. Do not substitute VieNeu phonemes or claim native Kokoro works from the acoustic ONNX alone. Source: https://github.com/iamdinhthuan/Kokoro-Vietnamese

## Tests and manual verification

- `swift test --filter 'ModelDownloadManagerTests|ModelRegistryTests'`: manifest parity, actual checksums, traversal and insecure URL rejection, compatibility, bundled download, corrupt replacement preserving installed bytes and symlink rejection.
- `swift test --filter PersonalVoiceTests`: original/profile isolation and fbank; real synthesis requires `TRANSTOOLS_TEST_PERSONAL_VOICE=1` and the temporary official reference fixture described in personal-voice.md.
- In the installed app, open Cài đặt → Mô hình AI. Verify installed sizes/status; use the test text to listen sequentially. Test pause/resume while downloading a missing model; restart and resume; interrupt the network and retry. These network scenarios still need direct end-to-end validation.
- Giọng của tôi: record 3–8 seconds, listen, save, create a compatible VieNeu profile, test a different sentence. Removing a derived profile must retain the original WAV. Removing a model must not delete recordings.
- Kokoro has no usable test button yet. Completion requires pinned converted voicepack artifacts, a verified native G2P port, SDK-reference phoneme fixtures and real audio regression tests before catalog activation.

## Changed files in this increment

Created:
- Sources/TransTools/Models/ModelRegistry.swift
- Sources/TransTools/Models/ModelDownloadManager.swift
- Sources/TransTools/Models/ModelManager.swift
- Sources/TransTools/Models/ModelStoreView.swift
- Sources/TransTools/Models/PronunciationAnalysis.swift
- Tests/LocalTTSTests/ModelRegistryTests.swift
- Tests/LocalTTSTests/ModelDownloadManagerTests.swift
- docs/ai-model-manager-implementation.md

Modified:
- Sources/TransTools/SettingsDashboardView.swift
- Sources/TransTools/StorageSettingsView.swift
- Sources/TransTools/Speech/Local/LocalTTSModelManager.swift
- Sources/TransTools/Speech/Local/NativeVieNeuInstaller.swift
- Sources/TransTools/Speech/Local/ExternalTTSModels.swift
- docs/personal-voice.md

The targeted integration run executed 11 tests, zero failures and zero skips, including actual Supertonic atomic installation from an existing official fixture and VieNeu synthesis using a temporary official reference voice. Network pause/restart tests are not covered by those fixtures. Desktop verification confirmed filesystem inventory, voice tab placement and real VieNeu audio generation. No user voice was recorded/uploaded, no installed model was removed and no defaults were changed by verification.

The final desktop build also verified both adapters through the Playground: VieNeu generated in 2.27s for 2.11s audio (RTF 1.07); Supertonic generated in 1.83s for 4.65s audio (RTF 0.39). These are single runs, not quality ratings or reliable comparative benchmarks. Audio-finish callbacks restored the buttons; the personal voice tab showed the existing empty library correctly. Generation cancellation is now wired to the Stop action; completion/cancellation UI state is published on MainActor.

## Cập nhật GitHub và routing (06/10/2026)
- Nguồn: `https://raw.githubusercontent.com/duynk-tech/TransTools/main/catalog/models-v1.json`. Nút **Cập nhật danh mục** tải theo yêu cầu, timeout 20 giây, giới hạn payload 256 KB, chỉ HTTPS đúng host. Lỗi mạng/schema giữ nguyên catalog hiện có; cache ghi atomic và dùng lại offline; từ chối rollback revision.
- Schema 1 cập nhật tên, mô tả và đề xuất cho ID/engine/version đã tích hợp. Không nhận trọng số khác phiên bản, runtime mới, mã từ Hub hoặc giả định ONNX tương thích. Cập nhật trọng số/bộ xử lý vẫn cần bản app được kiểm thử; chưa triển khai đổi trọng số động.
- Phát, nghe thử theo cấu hình và xuất audio cùng chọn giọng qua ModelManager. Ưu tiên lựa chọn người dùng; nếu thiếu mô hình/ngôn ngữ, dùng mô hình native còn phù hợp rồi giọng cơ bản. Không tự tải hoặc tự chuyển từ Local sang dịch vụ mạng. Edge/system được chọn rõ vẫn giữ nguyên.
- Trò chuyện, Sổ tay, đọc câu ngoại ngữ dùng TTSService; bài học chữ/âm riêng giữ bản ghi chuẩn. Playground và thử hồ sơ cá nhân cố ý dùng mô hình đang kiểm tra, không fallback làm sai kết quả thử.
- Tiến độ Supertonic không quét lại toàn bộ thư mục; nút làm mới dung lượng mới quét. Không thay đổi dữ liệu bản thu.
- Theo quyết định người dùng, bỏ huấn luyện CUDA/remote và luồng thu 10–30 phút; giọng cá nhân tiếp tục dùng speaker embedding VieNeu native.

import Foundation
import SharedCore

extension ModelRegistry {
    static func current() throws -> Self {
        let supertonic = LocalTTSModelManifest.default
        let vie = try NativeVieNeuManifest.load()
        let runtime = ModelRuntimeRequirement(
            id: "onnx-native",
            name: "ONNX · Native",
            minimumOSMajor: 14,
            appleSiliconOnly: false,
            recommendedRAMBytes: nil
        )
        let models = [
            AIModelDescriptor(
                id: supertonic.id,
                name: "Supertonic 3",
                summary: "Giọng đọc đa ngôn ngữ, chạy trên thiết bị.",
                category: .tts,
                engineID: "supertonic",
                version: supertonic.version,
                languages: supertonic.supportedLanguages,
                requiredFiles: supertonic.files.map {
                    ModelArtifact(
                        path: $0.path,
                        source: .huggingFace(repository: "supertone-oss-archive/supertonic-3", revision: supertonic.revision, path: $0.path),
                        bytes: $0.size,
                        sha256: $0.sha256
                    )
                },
                optionalFiles: [],
                runtime: runtime,
                capabilities: ModelCapabilities(offline: true, voiceCloning: false, streaming: false),
                license: "Open RAIL-M",
                recommended: true,
                dependencies: []
            ),
            AIModelDescriptor(
                id: "vieneu-v3-turbo",
                name: "VieNeu-TTS v3 Turbo",
                summary: "Tiếng Việt tự nhiên, hỗ trợ hồ sơ giọng từ mẫu.",
                category: .tts,
                engineID: "vieneu",
                version: vie.version,
                languages: ["vi"],
                requiredFiles: vie.files.map {
                    ModelArtifact(
                        path: $0.path,
                        source: .direct($0.url),
                        bytes: $0.size,
                        sha256: $0.sha256
                    )
                },
                optionalFiles: [],
                runtime: runtime,
                capabilities: ModelCapabilities(offline: true, voiceCloning: true, streaming: true),
                license: "Apache-2.0",
                recommended: true,
                dependencies: []
            )
        ]
        return Self(
            models: models,
            packs: [LanguagePack(id: "vi-speech", name: "Giọng đọc tiếng Việt", language: "vi", modelIDs: models.map(\.id))]
        )
    }
}

import Foundation
import Metal

/// Catalog data is trusted application data, never executable remote repository metadata.
public enum AIModelCategory: String, Codable, CaseIterable, Sendable { case tts, stt, translation, languageModel }
public enum AIModelFeature: String, Codable, Sendable { case textToSpeech, speechRecognition, translation, languageGeneration }
public enum AIModelInstallationState: Equatable, Sendable {
    case notInstalled, queued, downloading(Double), paused, verifying, installing
    case installed, updateAvailable, loading, ready, failed(String), incompatible(String)
    public var title: String {
        switch self {
        case .notInstalled: return "Chưa cài"
        case .queued: return "Đang chờ"
        case .downloading: return "Đang tải"
        case .paused: return "Đã tạm dừng"
        case .verifying: return "Đang xác minh"
        case .installing: return "Đang cài"
        case .installed: return "Đã cài"
        case .updateAvailable: return "Có bản mới"
        case .loading: return "Đang nạp"
        case .ready: return "Sẵn sàng"
        case .failed: return "Chưa hoàn tất"
        case .incompatible: return "Không tương thích"
        }
    }
}
public enum ModelSource: Sendable {
    case huggingFace(repository: String, revision: String, path: String)
    case direct(URL)
    case bundled(path: String)
    public func url(bundle: Bundle = .main) throws -> URL {
        switch self {
        case let .huggingFace(repository, revision, path):
            guard repository.split(separator: "/").count == 2, ModelArtifact.safePath(repository), ModelArtifact.safePath(revision), ModelArtifact.safePath(path),
                  let url = URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(path)") else { throw ModelManagerError.invalidArtifact }
            return url
        case let .direct(url):
            guard url.scheme == "https", url.user == nil, url.password == nil else { throw ModelManagerError.invalidArtifact }; return url
        case let .bundled(path):
            guard ModelArtifact.safePath(path), let root = bundle.resourceURL else { throw ModelManagerError.invalidArtifact }
            return root.appendingPathComponent(path)
        }
    }
}
public struct ModelArtifact: Sendable {
    public let path: String
    public let source: ModelSource
    public let bytes: Int64
    public let sha256: String
    public init(path: String, source: ModelSource, bytes: Int64, sha256: String) {
        self.path = path
        self.source = source
        self.bytes = bytes
        self.sha256 = sha256
    }
    public static func safePath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\\") && !path.contains("%") && !path.contains(":" ) && !path.unicodeScalars.contains(where: { $0.value < 32 }) && !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
    }
}
public struct ModelCapabilities: Sendable {
    public let offline: Bool
    public let voiceCloning: Bool
    public let streaming: Bool
    public init(offline: Bool, voiceCloning: Bool, streaming: Bool) {
        self.offline = offline
        self.voiceCloning = voiceCloning
        self.streaming = streaming
    }
}
public struct ModelRuntimeRequirement: Sendable {
    public let id: String
    public let name: String
    public let minimumOSMajor: Int
    public let appleSiliconOnly: Bool
    /// Advisory, never a fabricated benchmark or hard incompatibility rule.
    public let recommendedRAMBytes: UInt64?
    public init(id: String, name: String, minimumOSMajor: Int, appleSiliconOnly: Bool, recommendedRAMBytes: UInt64?) {
        self.id = id
        self.name = name
        self.minimumOSMajor = minimumOSMajor
        self.appleSiliconOnly = appleSiliconOnly
        self.recommendedRAMBytes = recommendedRAMBytes
    }
}
public protocol AIModel: Identifiable, Sendable {
    var id: String { get }
    var engineID: String { get }
    var languages: [String] { get }
}
public struct AIModelDescriptor: AIModel {
    public let id: String
    public let name: String
    public let summary: String
    public let category: AIModelCategory
    public let engineID: String
    public let version: String
    public let languages: [String]
    public let requiredFiles: [ModelArtifact]
    public let optionalFiles: [ModelArtifact]
    public let runtime: ModelRuntimeRequirement
    public let capabilities: ModelCapabilities
    public let license: String
    public let recommended: Bool
    public let dependencies: [String]
    public var downloadBytes: Int64 { requiredFiles.reduce(0) { $0 + $1.bytes } }
    public init(id: String, name: String, summary: String, category: AIModelCategory, engineID: String, version: String, languages: [String], requiredFiles: [ModelArtifact], optionalFiles: [ModelArtifact], runtime: ModelRuntimeRequirement, capabilities: ModelCapabilities, license: String, recommended: Bool, dependencies: [String]) {
        self.id = id; self.name = name; self.summary = summary; self.category = category
        self.engineID = engineID; self.version = version; self.languages = languages
        self.requiredFiles = requiredFiles; self.optionalFiles = optionalFiles; self.runtime = runtime
        self.capabilities = capabilities; self.license = license; self.recommended = recommended
        self.dependencies = dependencies
    }
}
public enum ModelCompatibility: Equatable, Sendable { case recommended, compatible, notRecommended(String), incompatible(String) }
public struct HardwareCapabilities: Sendable {
    public let appleSilicon: Bool
    public let logicalCPUs: Int
    public let ramBytes: UInt64
    public let osMajor: Int
    public let metalAvailable: Bool
    /// Public APIs do not reliably enumerate Neural Engine availability.
    public let neuralEngineAvailable: Bool? = nil
    public static func detect() -> Self {
        #if arch(arm64)
        let silicon = true
        #else
        let silicon = false
        #endif
        let process = ProcessInfo.processInfo
        return Self(appleSilicon: silicon, logicalCPUs: process.activeProcessorCount, ramBytes: process.physicalMemory,
                    osMajor: process.operatingSystemVersion.majorVersion, metalAvailable: MTLCreateSystemDefaultDevice() != nil)
    }
    public func compatibility(_ model: AIModelDescriptor) -> ModelCompatibility {
        if osMajor < model.runtime.minimumOSMajor { return .incompatible("Cần hệ điều hành phiên bản \(model.runtime.minimumOSMajor) trở lên.") }
        if model.runtime.appleSiliconOnly && !appleSilicon { return .incompatible("Bộ xử lý này chỉ hỗ trợ Apple Silicon.") }
        if let ram = model.runtime.recommendedRAMBytes, ramBytes < ram { return .notRecommended("RAM thấp hơn mức khuyến nghị; vẫn có thể cài.") }
        return model.recommended ? .recommended : .compatible
    }
}
public enum ModelManagerError: LocalizedError {
    case invalidArtifact, unsupportedModel, inUse, missingFiles, insufficientSpace, invalidAudio
    public var errorDescription: String? {
        switch self {
        case .invalidArtifact: return "Manifest hoặc đường dẫn mô hình không hợp lệ."
        case .unsupportedModel: return "Chưa tích hợp bộ xử lý cho mô hình này."
        case .inUse: return "Dừng phần đọc, thu âm và cuộc trò chuyện trước khi thay đổi mô hình."
        case .missingFiles: return "Mô hình thiếu tệp hoặc dữ liệu bị hỏng."
        case .insufficientSpace: return "Không đủ dung lượng để tải và cài an toàn."
        case .invalidAudio: return "Mô hình không tạo được audio hợp lệ."
        }
    }
}
public struct LanguagePack: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let language: String
    public let modelIDs: [String]
    public init(id: String, name: String, language: String, modelIDs: [String]) {
        self.id = id; self.name = name; self.language = language; self.modelIDs = modelIDs
    }
}
public struct ModelRegistry: Sendable {
    public let models: [AIModelDescriptor]
    public let packs: [LanguagePack]
    public init(models: [AIModelDescriptor], packs: [LanguagePack]) {
        self.models = models; self.packs = packs
    }
    public func model(_ id: String) -> AIModelDescriptor? { models.first { $0.id == id } }
    public func installationOrder(for packID: String) throws -> [String] {
        guard let pack = packs.first(where: { $0.id == packID }) else { throw ModelManagerError.unsupportedModel }
        var ordered: [String] = [], visiting = Set<String>(), visited = Set<String>()
        func visit(_ id: String) throws {
            guard !visiting.contains(id), let descriptor = model(id) else { throw ModelManagerError.invalidArtifact }
            guard !visited.contains(id) else { return }
            visiting.insert(id)
            for dependency in descriptor.dependencies { try visit(dependency) }
            visiting.remove(id); visited.insert(id); ordered.append(id)
        }
        for id in pack.modelIDs { try visit(id) }
        return ordered
    }
}

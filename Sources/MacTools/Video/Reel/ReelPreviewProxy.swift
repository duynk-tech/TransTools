import AVFoundation
import CryptoKit

/// Preview-only media. Originals and the persisted project are never rewritten.
actor ReelPreviewProxy {
    static let shared = ReelPreviewProxy()
    private let root: URL
    private var active: Set<URL> = []
    init(root: URL? = nil) { self.root = root ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TransTools/ReelProxies", isDirectory: true) }
    static func key(_ clip: ReelClip) -> String {
        let signature = ReelInsightCache.key(clip.url) + "|\(clip.inPoint)|\(clip.outPoint)|720-v1"
        return SHA256.hash(data: Data(signature.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private func destination(_ clip: ReelClip) -> URL { root.appendingPathComponent(Self.key(clip)+".mp4") }
    func readyProject(_ project: ReelProject) -> ReelProject {
        var project = project
        for i in project.clips.indices { project.clips[i] = ready(project.clips[i]) }
        for i in project.overlays.indices { project.overlays[i].clip = ready(project.overlays[i].clip) }
        active = Set(project.compositionClips.filter { $0.previewSource != nil }.map(\.url))
        return project
    }
    private func ready(_ source: ReelClip) -> ReelClip {
        guard source.kind == .video else { return source }
        let url = destination(source)
        guard FileManager.default.fileExists(atPath: url.path) else { return source }
        var clip = source
        clip.previewSource = ReelPreviewSource(path: source.path, bookmark: source.bookmark, input: source.inPoint, output: source.outPoint)
        clip.path = url.path; clip.bookmark = nil
        clip.outPoint = source.outPoint-source.inPoint; clip.inPoint = 0
        clip.focusPath = source.focusPath.map { value in var value = value; value.time -= source.inPoint; return value }
        return clip
    }
    func build(_ clip: ReelClip) async throws {
        guard clip.kind == .video else { return }
        let destination = destination(clip)
        guard !FileManager.default.fileExists(atPath: destination.path) else { return }
        try Task.checkCancellation()
        let asset = AVURLAsset(url: clip.url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return }
        let dimensions = try await track.load(.naturalSize)
        // Small sources already decode cheaply; leave them on the original path.
        guard max(dimensions.width, dimensions.height) > 1280 else { return }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let temporary = root.appendingPathComponent(UUID().uuidString+".mp4")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else { return }
        session.outputURL = temporary; session.outputFileType = .mp4; session.shouldOptimizeForNetworkUse = false
        session.timeRange = CMTimeRange(start: CMTime(seconds: clip.inPoint, preferredTimescale: 600), duration: CMTime(seconds: clip.outPoint-clip.inPoint, preferredTimescale: 600))
        try await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void,Never>) in session.exportAsynchronously { continuation.resume() } }
            try Task.checkCancellation()
            guard session.status == .completed else { throw session.error ?? NSError(domain: "ReelProxy",code: 1) }
        } onCancel: { session.cancelExport() }
        if !FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.moveItem(at: temporary,to: destination) }
        prune(keeping: active.union([destination]))
    }
    private func prune(keeping: Set<URL>) {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey,.contentModificationDateKey]) else { return }
        let entries = urls.filter { $0.deletingPathExtension().lastPathComponent.count == 64 && $0.pathExtension == "mp4" }.compactMap { url -> (URL, Int, Date)? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey,.contentModificationDateKey]) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var bytes = entries.reduce(0) { $0+$1.1 }
        for entry in entries.sorted(by: { $0.2 < $1.2 }) where bytes > 2_000_000_000 && !keeping.contains(entry.0) {
            if (try? FileManager.default.removeItem(at: entry.0)) != nil { bytes -= entry.1 }
        }
    }

}

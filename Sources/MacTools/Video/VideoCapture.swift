import SharedCore
import AppKit
import AVFoundation
import ScreenCaptureKit

struct DemoSource: Identifiable {
    var id: String
    var title: String
    var window: SCWindow?
    var display: SCDisplay?
    /// Part of `display` to record, in global top-left points. Nil records the whole display.
    var region: CGRect?
    var frame: CGRect { region ?? window?.frame ?? display?.frame ?? .zero }
}
struct DemoCaptureResult {
    let duration: Double
    let droppedFrames: Int
    let microphoneWritten: Bool
}
/// All timing, writer and pointer mutations are confined to this serial queue.
final class DemoCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private enum Kind { case screen, audio, microphone }
    private let queue = DispatchQueue(label: "TransTools.demo.capture", qos: .userInitiated)
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var microphoneWriter: AVAssetWriter?
    private var microphoneInput: AVAssetWriterInput?
    private var engine: AVAudioEngine?
    private let microphoneSlots = DispatchSemaphore(value: 8)
    private var timeline = DemoTimeline()
    private var cursorFile: FileHandle?
    private var pointerTimer: DispatchSourceTimer?
    private var eventTap: CFMachPort?
    private var eventSource: CFRunLoopSource?
    private var sourceFrame = CGRect.zero
    private var lastDuration: Double = 0
    private var dropped = 0
    private var micWritten = false
    private var ending = false
    private var lastPointer: DemoPointerSample?
    private var errorReported = false
    private var lastPTS: [String: Double] = [:]
    private var lastProgress: Double = 0
    private var diagnosticURL: URL?
    private(set) var pointerCaptured = false
    var onError: ((String) -> Void)?
    var onProgress: ((Double, Int) -> Void)?
    var onPreviewImage: ((CGImage) -> Void)?
    private var lastPreviewTime: Double = 0
    private let previewCIContext = CIContext(options: [.useSoftwareRenderer: false])

    static func sources() async throws -> [DemoSource] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let pid = ProcessInfo.processInfo.processIdentifier
        let windows = content.windows.filter { $0.owningApplication?.processID != pid && $0.frame.width > 120 && $0.frame.height > 80 && $0.windowLayer == 0 }
            .map { DemoSource(id: "window:\($0.windowID)", title: "\($0.owningApplication?.applicationName ?? "Ứng dụng") · \($0.title ?? "Cửa sổ")", window: $0) }
        return windows + content.displays.enumerated().map { DemoSource(id: "display:\($0.element.displayID)", title: "Màn hình \($0.offset + 1)", display: $0.element) }
    }
    @MainActor
    func start(source: DemoSource, size: CGSize, folder: URL, systemAudio: Bool, microphoneID: String?, pointer: Bool) async throws {
        sourceFrame = source.frame
        diagnosticURL = folder.appendingPathComponent("diagnostic.txt")
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let filter: SCContentFilter
        if let window = source.window { filter = SCContentFilter(desktopIndependentWindow: window) }
        else if let display = source.display {
            filter = SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }, exceptingWindows: [])
        } else { throw failure("Nguồn quay không còn khả dụng.") }
        writer = try AVAssetWriter(outputURL: folder.appendingPathComponent("source.mp4"), fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height), AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 18_000_000, AVVideoExpectedSourceFrameRateKey: 30, AVVideoMaxKeyFrameIntervalKey: 30, AVVideoAllowFrameReorderingKey: false]])
        video.expectsMediaDataInRealTime = true
        guard let writer, writer.canAdd(video) else { throw failure("Không tạo được bộ ghi video.") }
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        writer.add(video); videoInput = video
        if systemAudio {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            audio.expectsMediaDataInRealTime = true
            guard writer.canAdd(audio) else { throw failure("Không tạo được track âm thanh máy.") }
            writer.add(audio); audioInput = audio
        }
        guard writer.startWriting() else { throw writer.error ?? failure("Không mở được tệp quay.") }
        writer.startSession(atSourceTime: .zero)
        if let microphoneID { try configureMicrophone(id: microphoneID, folder: folder) }
        if pointer {
            let url = folder.appendingPathComponent("pointer.jsonl")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            cursorFile = try FileHandle(forWritingTo: url)
            installMouseTap()
            pointerCaptured = eventTap != nil
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: 1.0 / 30)
            timer.setEventHandler { [weak self] in self?.recordPointer(click: false) }
            pointerTimer = timer; timer.resume()
        }
        let config = SCStreamConfiguration()
        config.width = Int(size.width); config.height = Int(size.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 4
        config.showsCursor = !pointerCaptured
        config.capturesAudio = systemAudio
        config.sampleRate = 48_000; config.channelCount = 2
        config.excludesCurrentProcessAudio = true
        config.scalesToFit = true
        config.preservesAspectRatio = true
        if let region = source.region, let display = source.display {
            config.sourceRect = ScreenRegionGeometry.sourceRect(for: region, displayFrame: display.frame)
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if systemAudio { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        self.stream = stream
        do { try await stream.startCapture(); try engine?.start() }
        catch { await discard(); throw error }
    }
    private var audioSettings: [String: Any] { [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000] }
    private func failure(_ text: String) -> NSError { NSError(domain: "DemoRecording", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
    private func configureMicrophone(id: String, folder: URL) throws {
        let engine = AVAudioEngine()
        let node = engine.inputNode
        // Select the requested Core Audio input device before installing the tap.
        if let unit = node.audioUnit, let device = DemoMicrophones.deviceID(for: id) {
            var deviceID = device
            let result = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &deviceID, UInt32(MemoryLayout.size(ofValue: deviceID)))
            guard result == noErr else { throw failure("Không chọn được microphone. Hãy chọn lại thiết bị.") }
        }
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw failure("Microphone không sẵn sàng.") }
        let writer = try AVAssetWriter(outputURL: folder.appendingPathComponent("microphone.m4a"), fileType: .m4a)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw failure("Không tạo được track microphone.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? failure("Không mở được track microphone.") }
        writer.startSession(atSourceTime: .zero)
        microphoneWriter = writer; microphoneInput = input
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, time in
            guard time.isHostTimeValid else { return }
            var description: CMAudioFormatDescription?
            guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: buffer.format.streamDescription, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description) == noErr, let description else { return }
            var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: Int32(buffer.format.sampleRate)), presentationTimeStamp: CMTime(seconds: AVAudioTime.seconds(forHostTime: time.hostTime), preferredTimescale: 1_000_000_000), decodeTimeStamp: .invalid)
            var sample: CMSampleBuffer?
            guard CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: description, sampleCount: Int(buffer.frameLength), sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample) == noErr, let sample else { return }
            guard CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: buffer.audioBufferList) == noErr else { return }
            CMSampleBufferSetDataReady(sample)
            guard let self else { return }
            guard self.microphoneSlots.wait(timeout: .now()) == .success else {
                self.queue.async { self.report("Microphone không theo kịp. Đã kết thúc để giữ đồng bộ.") }; return
            }
            self.queue.async { defer { self.microphoneSlots.signal() }; self.append(sample, kind: .microphone) }
        }
        self.engine = engine
    }
    func currentElapsed() async -> Double { await withCheckedContinuation { continuation in queue.async { continuation.resume(returning: self.timeline.elapsed(CACurrentMediaTime())) } } }
    func pause() async { await withCheckedContinuation { continuation in queue.async { self.timeline.pause(CACurrentMediaTime()); continuation.resume() } } }
    func resume() async { await withCheckedContinuation { continuation in queue.async { self.timeline.resume(CACurrentMediaTime()); continuation.resume() } } }
    func updateSourceFrame(_ frame: CGRect) { queue.async { self.sourceFrame = frame } }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid else { return }
        if type == .screen {
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]], let rawStatus = attachments.first?[.status] as? Int,
                  SCFrameStatus(rawValue: rawStatus) == .complete else { return }

            let now = CACurrentMediaTime()
            if now - lastPreviewTime >= 0.1, let onPreviewImage, let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                lastPreviewTime = now
                let ciImage = CIImage(cvPixelBuffer: imageBuffer)
                if let cgImage = previewCIContext.createCGImage(ciImage, from: ciImage.extent) {
                    onPreviewImage(cgImage)
                }
            }
        }
        append(sampleBuffer, kind: type == .screen ? .screen : .audio)
    }
    private func append(_ sample: CMSampleBuffer, kind: Kind) {
        guard !ending else { return }
        let host = sample.presentationTimeStamp.seconds
        if timeline.start == nil, kind == .screen { timeline.begin(host) }
        guard let time = timeline.time(host), host >= (timeline.start ?? .infinity) else { return }
        let key = kind == .screen ? "video" : (kind == .audio ? "audio" : "microphone")
        guard time > (lastPTS[key] ?? -.infinity) else { return }
        let input: AVAssetWriterInput?
        switch kind { case .screen: input = videoInput; case .audio: input = audioInput; default: input = microphoneInput }
        guard let input else { return }
        guard input.isReadyForMoreMediaData else {
            if kind == .screen { dropped += 1 } else { report("Ghi âm không theo kịp. Đã kết thúc để giữ đồng bộ.") }
            return
        }
        var count = 0
        CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        var timings = Array(repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count)
        let offset = CMTime(seconds: host - time, preferredTimescale: 1_000_000_000)
        for index in timings.indices {
            timings[index].presentationTimeStamp = timings[index].presentationTimeStamp - offset
            if timings[index].decodeTimeStamp.isValid { timings[index].decodeTimeStamp = timings[index].decodeTimeStamp - offset }
        }
        var adjusted: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample, sampleTimingEntryCount: count, sampleTimingArray: &timings, sampleBufferOut: &adjusted) == noErr, let adjusted else { report("Không đồng bộ được dữ liệu quay."); return }
        if !input.append(adjusted) { report(writer?.error?.localizedDescription ?? "Không ghi được dữ liệu. Kiểm tra dung lượng ổ đĩa."); return }
        lastPTS[key] = time
        if kind == .microphone { micWritten = true }
        if kind == .screen { lastDuration = time + 1.0 / 30; if time - lastProgress > 0.2 { lastProgress = time; onProgress?(lastDuration, dropped) } }
    }
    private func report(_ message: String) {
        guard !errorReported else { return }; errorReported = true
        let detail = "\(message)\nwriter: \(String(describing: writer?.error))\nmicrophone: \(String(describing: microphoneWriter?.error))\ntime: \(lastDuration)\ndropped: \(dropped)"
        if let diagnosticURL { try? detail.write(to: diagnosticURL, atomically: true, encoding: .utf8) }
        onError?(message)
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { queue.async { self.report(error.localizedDescription) } }
    private func installMouseTap() {
        let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue) | (1 << CGEventType.otherMouseDown.rawValue)
        eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: CGEventMask(mask), callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let capture = Unmanaged<DemoCapture>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let tap = capture.eventTap { CGEvent.tapEnable(tap: tap, enable: true) } }
            else { let point = event.location; let time = CACurrentMediaTime(); capture.queue.async { capture.recordPointer(click: true, point: point, host: time) } }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let eventTap {
            eventSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), eventSource, .commonModes)
        }
    }
    private func recordPointer(click: Bool, point: CGPoint? = nil, host: Double = CACurrentMediaTime()) {
        guard let time = timeline.time(host), !ending else { return }
        let point = point ?? CGEvent(source: nil)?.location ?? .zero
        let normalized = DemoGeometry.normalize(point, in: sourceFrame)
        let sample = DemoPointerSample(time: time, x: Double(normalized?.x ?? 0), y: Double(normalized?.y ?? 0), click: click, inside: normalized != nil)
        if !click, let lastPointer, sample.inside == lastPointer.inside, abs(sample.x - lastPointer.x) < 0.0001, abs(sample.y - lastPointer.y) < 0.0001, time - lastPointer.time < 0.1 { return }
        do { var data = try JSONEncoder().encode(sample); data.append(10); try cursorFile?.write(contentsOf: data); lastPointer = sample }
        catch { report("Không lưu được chuyển động chuột: \(error.localizedDescription)") }
    }
    @MainActor func finish() async throws -> DemoCaptureResult {
        pointerTimer?.cancel(); pointerTimer = nil
        if let eventSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), eventSource, .commonModes) }; eventSource = nil
        if let eventTap { CFMachPortInvalidate(eventTap) }; eventTap = nil
        engine?.inputNode.removeTap(onBus: 0); engine?.stop(); engine = nil
        try? await stream?.stopCapture(); stream = nil
        await withCheckedContinuation { continuation in queue.async { self.lastDuration = max(self.lastDuration, self.timeline.elapsed(CACurrentMediaTime())); self.ending = true; if self.writer?.status == .writing { self.writer?.endSession(atSourceTime: CMTime(seconds: self.lastDuration, preferredTimescale: 600)); self.videoInput?.markAsFinished(); self.audioInput?.markAsFinished() }; if self.microphoneWriter?.status == .writing { self.microphoneInput?.markAsFinished() }; try? self.cursorFile?.close(); self.cursorFile = nil; continuation.resume() } }
        if let writer, writer.status == .writing { await writer.finishWriting() }
        if let microphoneWriter, microphoneWriter.status == .writing { await microphoneWriter.finishWriting() }
        guard writer?.status == .completed, lastDuration > 0 else {
            if let url = writer?.outputURL {
                let asset = AVURLAsset(url: url)
                if let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0,
                   let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty {
                    return DemoCaptureResult(duration: duration, droppedFrames: dropped, microphoneWritten: micWritten && microphoneWriter?.status == .completed)
                }
            }
            throw writer?.error ?? failure("Chưa có hình để lưu. Dự án vẫn được giữ để phục hồi.")
        }
        return DemoCaptureResult(duration: lastDuration, droppedFrames: dropped, microphoneWritten: micWritten)
    }
    @MainActor private func discard() async { _ = try? await finish() }
}

import CoreAudio
struct DemoMicrophone: Identifiable { let id: String; let name: String }
enum DemoMicrophones {
    static func all() -> [DemoMicrophone] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = Array(repeating: AudioDeviceID(0), count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0 else { return nil }
            return DemoMicrophone(id: String(id), name: string(id, kAudioObjectPropertyName) ?? "Microphone")
        }
    }
    static func deviceID(for id: String) -> AudioDeviceID? { UInt32(id) }
    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { ptr in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, ptr)
        }
        guard status == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

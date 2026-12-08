import Foundation
import AVFoundation
import CoreMedia
func check(_ condition: Bool, _ name: String) {
    guard condition else { fatalError(name) }
    print("PASS: \(name)")
}
let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
pcm.frameLength = 1600
for i in 0..<1600 { pcm.floatChannelData![0][i] = 0.25 }
check(abs(AudioLevelMeter.rms(pcm)! - 0.25) < 0.00001, "PCM RMS")
var description: CMAudioFormatDescription?
check(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: format.streamDescription,
    layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
    formatDescriptionOut: &description) == noErr, "CMS audio format")
var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 16000), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
var sample: CMSampleBuffer?
check(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
    makeDataReadyCallback: nil, refcon: nil, formatDescription: description, sampleCount: 1600,
    sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0,
    sampleSizeArray: nil, sampleBufferOut: &sample) == noErr, "CMS buffer creation")
check(CMSampleBufferSetDataBufferFromAudioBufferList(sample!, blockBufferAllocator: kCFAllocatorDefault,
    blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: pcm.audioBufferList) == noErr, "CMS data population")
check(AudioLevelMeter.rms(sample!).map { abs($0 - 0.25) < 0.00001 } ?? false, "CMS RMS matches PCM")
for i in 0..<1600 { pcm.floatChannelData![0][i] = 0 }
check(AudioLevelMeter.rms(pcm) == 0, "digital silence RMS")

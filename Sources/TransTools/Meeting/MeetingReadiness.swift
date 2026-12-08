import Foundation
import AVFoundation
import CoreAudio
import CoreGraphics
import Speech

/// One line of the pre-start check (contracts/meeting-ui.md §1): what is missing for a stream
/// and the action that fixes it.
struct MeetingReadinessItem: Identifiable, Equatable {
    enum Severity: Equatable {
        /// The stream cannot start until this is fixed.
        case blocking
        /// The stream runs, with a limit the user should know about.
        case notice
    }

    var id: String { "\(role.rawValue).\(reason.rawValue)" }
    let role: MeetingStreamRole
    let reason: MeetingStreamIssue.Reason
    let severity: Severity
    let text: String
    let action: MeetingStreamIssue.Action?
}

/// Live facts the readiness check needs, gathered from the system. Kept separate so the
/// rules in `MeetingReadiness.items` are testable.
struct MeetingReadinessFacts: Equatable {
    var screenCaptureAllowed: Bool
    var microphoneAllowed: Bool
    var speechAllowed: Bool
    /// Locale identifiers whose recognizer runs on this Mac.
    var onDeviceLocales: Set<String>
    /// Apple translation packs known to be missing, as "source→target" language raw values.
    var missingPacks: Set<String>

    static func current(locales: [String]) -> MeetingReadinessFacts {
        MeetingReadinessFacts(
            screenCaptureAllowed: CGPreflightScreenCaptureAccess(),
            microphoneAllowed: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
            speechAllowed: SFSpeechRecognizer.authorizationStatus() == .authorized,
            onDeviceLocales: Set(locales.filter { SFSpeechRecognizer(locale: Locale(identifier: $0))?.supportsOnDeviceRecognition == true }),
            missingPacks: [])
    }

    static func packKey(_ source: AppLanguage, _ target: AppLanguage) -> String { "\(source.rawValue)→\(target.rawValue)" }
}

enum MeetingReadiness {
    /// Items for the streams a meeting would start with. `partnerSource` is the chosen source.
    static func items(partnerSource: String, meEnabled: Bool, source: AppLanguage, target: AppLanguage,
                      usesAppleTranslation: Bool, facts: MeetingReadinessFacts) -> [MeetingReadinessItem] {
        var items: [MeetingReadinessItem] = []
        let roles = MeetingStreamCoordinator.roles(source: partnerSource, meEnabled: meEnabled)
        for role in roles {
            let usesMicrophone = role == .me
            let pair = (role == .me && roles.count > 1) ? (target, source) : (source, target)
            if usesMicrophone && !facts.microphoneAllowed {
                items.append(.init(role: role, reason: .microphonePermission, severity: .blocking,
                                   text: "Chưa có quyền micro.", action: .openPrivacySettings))
            }
            if !usesMicrophone && !facts.screenCaptureAllowed {
                items.append(.init(role: role, reason: .screenCapturePermission, severity: .blocking,
                                   text: "Chưa có quyền ghi âm thanh hệ thống.", action: .openPrivacySettings))
            }
            if !facts.speechAllowed {
                items.append(.init(role: role, reason: .speechPermission, severity: .blocking,
                                   text: "Chưa có quyền nhận diện giọng nói.", action: .openPrivacySettings))
            }
            if !facts.onDeviceLocales.contains(pair.0.speechLocale) {
                items.append(.init(role: role, reason: .serverRecognitionNeedsConsent, severity: .notice,
                                   text: "\(pair.0.displayName) nhận diện qua máy chủ Apple (Trực tuyến); app sẽ hỏi trước khi gửi.",
                                   action: nil))
            }
            if usesAppleTranslation, facts.missingPacks.contains(MeetingReadinessFacts.packKey(pair.0, pair.1)) {
                items.append(.init(role: role, reason: .languagePackMissing, severity: .notice,
                                   text: "Chưa có gói dịch \(pair.0.displayName) → \(pair.1.displayName); lời gốc vẫn hiện.",
                                   action: .installLanguagePack))
            }
        }
        return items
    }
}

/// Whether the default output plays through speakers, for the headphone hint (research.md R2).
enum AudioOutputRoute {
    /// nil when the route cannot be read.
    static func isSpeaker() -> Bool? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != 0 else { return nil }
        var transport = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyTransportType
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr else { return nil }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn:
            // The built-in output is speakers unless the headphone jack is in use.
            var source = UInt32(0)
            size = UInt32(MemoryLayout<UInt32>.size)
            address.mSelector = kAudioDevicePropertyDataSource
            address.mScope = kAudioDevicePropertyScopeOutput
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &source) == noErr else { return true }
            return source != fourCharCode("hdpn")
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB:
            return false // usually a headset
        default:
            return true // HDMI, DisplayPort, AirPlay and other external speakers
        }
    }

    private static func fourCharCode(_ code: String) -> UInt32 {
        code.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

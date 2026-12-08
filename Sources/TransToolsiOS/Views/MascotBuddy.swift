import SwiftUI
import UIKit

/// What the mascot is doing, derived from the conversation's state.
enum MascotMood: Equatable {
    /// Waiting for the mic to be tapped.
    case idle
    /// Mic on, nobody speaking.
    case listening
    /// Someone is speaking (a live line is on screen).
    case hearing
    /// Mic off, last lines still being translated.
    case translating
    /// Reading a translation aloud.
    case speaking
    /// A line was just translated (short, set by the view).
    case cheering
    /// Listening stopped by itself after a long silence.
    case sleeping

    /// Chip Chip's illustration for this mood (asset catalog names).
    var chipChipImage: String {
        switch self {
        case .idle: "MascotCoffee"
        case .listening: "MascotThinking"
        case .hearing, .translating: "MascotWriting"
        case .speaking: "MascotStrolling"
        case .cheering: "MascotFlowers"
        case .sleeping: "MascotSleeping"
        }
    }

    /// The pose of a drawn character (same flags the Mac's floating mascot uses).
    var critterPose: CritterPose {
        var pose = CritterPose()
        switch self {
        case .idle: pose.activity = .sippingTea
        case .listening, .hearing, .speaking: pose.working = true
        case .translating: pose.activity = .writing
        case .cheering: pose.walking = true; pose.activity = .pickingFlowers
        case .sleeping: pose.sleeping = true
        }
        return pose
    }

    var accessibilityText: String {
        switch self {
        case .idle: "đang chờ"
        case .listening: "đang lắng nghe"
        case .hearing: "đang nghe có người nói"
        case .translating: "đang dịch"
        case .speaking: "đang đọc bản dịch"
        case .cheering: "vừa dịch xong một câu"
        case .sleeping: "đang ngủ"
        }
    }
}

/// The chosen mascot in a `size` × `size` box, ground at the bottom edge.
struct MascotBuddy: View {
    let species: MascotSpecies
    let mood: MascotMood
    let size: CGFloat
    /// Animation clock from the caller (for rendering single frames); nil animates by itself.
    var time: Double? = nil

    var body: some View {
        Group {
            if species == .chipChip {
                ChipChipFigure(mood: mood, size: size, time: time)
            } else {
                CritterMascotView(species: species, size: size, pose: mood.critterPose, time: time)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("\(species.title), \(mood.accessibilityText)")
    }
}

/// Chip Chip uses the Mac app's pose illustrations; a gentle bob keeps it alive.
private struct ChipChipFigure: View {
    let mood: MascotMood
    let size: CGFloat
    var time: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let time {
            figure(reduceMotion ? 0 : time)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
                figure(reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: mood.chipChipImage)
        }
    }

    private func figure(_ t: Double) -> some View {
        let motion = Self.motion(mood, t)
        return Image(mood.chipChipImage)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .scaleEffect(x: 1 / motion.squash, y: motion.squash, anchor: .bottom)
            .rotationEffect(.degrees(motion.tilt), anchor: .bottom)
            .offset(y: -motion.lift * size)
            .id(mood.chipChipImage)
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
    }

    /// Breathing squash, sway and hop for each mood.
    private static func motion(_ mood: MascotMood, _ t: Double) -> (squash: CGFloat, tilt: Double, lift: CGFloat) {
        switch mood {
        case .idle: (1 + 0.018 * sin(t * 2.2), sin(t * 0.7) * 1.5, 0)
        case .listening: (1 + 0.022 * sin(t * 3), sin(t * 1.1) * 3, 0)
        case .hearing, .translating: (1 + 0.03 * sin(t * 6), sin(t * 2.4) * 2, 0)
        case .speaking: (1 + 0.025 * sin(t * 5), sin(t * 3) * 5, CGFloat(abs(sin(t * 3))) * 0.03)
        case .cheering: (1, sin(t * 4) * 4, CGFloat(abs(sin(t * 7))) * 0.07)
        case .sleeping: (1 + 0.025 * sin(t * 1.3), 0, 0)
        }
    }
}

/// The mascot as it sits on the conversation screen: follows the store's mood, cheers for a
/// moment when a new line is translated and hops when tapped. Long-press to change character.
struct ConversationMascot: View {
    @Environment(ConversationStore.self) private var store
    let species: MascotSpecies
    let size: CGFloat
    @State private var cheering = false
    @State private var hop = false
    @State private var cheerTask: Task<Void, Never>?

    var body: some View {
        let base = store.mascotMood
        // Never cheer over someone speaking or a read-aloud.
        let mood: MascotMood = cheering && (base == .listening || base == .idle || base == .translating) ? .cheering : base
        MascotBuddy(species: species, mood: mood, size: size)
            .scaleEffect(hop ? 1.12 : 1, anchor: .bottom)
            .animation(.spring(response: 0.25, dampingFraction: 0.45), value: hop)
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                hop = true
                cheer()
                Task {
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    hop = false
                }
            }
            .contextMenu { MascotPicker() }
            .onChange(of: store.liveLineCount) { old, new in
                if new > old { cheer() }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Giữ để đổi nhân vật")
    }

    private func cheer() {
        cheerTask?.cancel()
        cheering = true
        cheerTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            cheering = false
        }
    }
}

/// Character choice (same characters as the Mac app), or no mascot.
struct MascotPicker: View {
    @Environment(ConversationStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Picker(selection: $store.mascot) {
            ForEach(MascotSpecies.allCases) { species in
                Text(species.title).tag(Optional(species))
            }
            Text("Ẩn linh vật").tag(MascotSpecies?.none)
        } label: {
            Label("Linh vật", systemImage: "face.smiling")
        }
    }
}

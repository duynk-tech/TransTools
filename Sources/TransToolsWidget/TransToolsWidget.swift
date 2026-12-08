import SwiftUI
import WidgetKit

@main
struct TransToolsWidgets: WidgetBundle {
    var body: some Widget {
        LastLineWidget()
    }
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

/// The app reloads the widget whenever the newest line or the mascot changes.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let saved = WidgetSnapshotStore.load()
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? (saved ?? .preview) : (saved ?? .empty)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: .now, snapshot: WidgetSnapshotStore.load() ?? .empty)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct LastLineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TransToolsLastLine", provider: SnapshotProvider()) { entry in
            LastLineView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [WidgetTheme.mintLight, WidgetTheme.mint],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        }
        .configurationDisplayName("Trans Tools")
        .description("Linh vật và câu dịch gần nhất. Chạm để mở app.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

enum WidgetTheme {
    static let accent = Color(red: 34 / 255, green: 118 / 255, blue: 104 / 255)
    static let ink = Color(red: 24 / 255, green: 36 / 255, blue: 44 / 255)
    static let secondaryInk = Color(red: 94 / 255, green: 108 / 255, blue: 116 / 255)
    static let mint = Color(red: 208 / 255, green: 232 / 255, blue: 222 / 255)
    static let mintLight = Color(red: 240 / 255, green: 248 / 255, blue: 244 / 255)
}

struct LastLineView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(snapshot.text)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.caption)
                    .font(.caption2.weight(.semibold))
                    .widgetAccentable()
                    .lineLimit(1)
                Text(snapshot.text)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(alignment: .bottom, spacing: 10) {
                WidgetMascot(snapshot: snapshot, size: 112)
                lines(textLines: 4)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        default:
            ZStack(alignment: .bottomTrailing) {
                lines(textLines: 3, showOriginal: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                WidgetMascot(snapshot: snapshot, size: 62)
                    .offset(x: 6, y: 6)
            }
        }
    }

    private func lines(textLines: Int, showOriginal: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(snapshot.caption)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(WidgetTheme.accent)
                .lineLimit(1)
            Text(snapshot.text)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(WidgetTheme.ink)
                .lineLimit(textLines)
                .minimumScaleFactor(0.75)
            if showOriginal, !snapshot.original.isEmpty {
                Text(snapshot.original)
                    .font(.caption)
                    .foregroundStyle(WidgetTheme.secondaryInk)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A still frame of the mascot: Chip Chip's illustration, or a drawn character.
struct WidgetMascot: View {
    let snapshot: WidgetSnapshot
    let size: CGFloat

    private var pose: CritterPose {
        var pose = CritterPose()
        if snapshot.listening { pose.working = true } else { pose.activity = .sippingTea }
        return pose
    }

    var body: some View {
        let species = MascotSpecies(rawValue: snapshot.mascot) ?? .chipChip
        Group {
            if species == .chipChip {
                Image(snapshot.listening ? "MascotThinking" : "MascotCoffee")
                    .resizable()
                    .scaledToFit()
            } else {
                CritterMascotView(species: species, size: size, pose: pose, time: 0)
            }
        }
        .frame(width: size, height: size, alignment: .bottom)
    }
}

extension WidgetSnapshot {
    static let preview = WidgetSnapshot(mascot: "sprite", caption: "👤 Khách · 🇯🇵 Nhật → Việt",
                                        text: "Xin lỗi, ga tàu gần nhất ở đâu?", original: "すみません、駅はどこですか。",
                                        listening: false, date: .now)
}
